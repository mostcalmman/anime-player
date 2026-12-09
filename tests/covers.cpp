#include "covercache.h"

#include <QBuffer>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QGuiApplication>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QTemporaryDir>
#include <QTimer>
#include <cstring>
#include <memory>

namespace {
const QUrl thumbnail(QStringLiteral("https://lain.bgm.tv/r/400/pic/cover/l/c2/0a/12_24O6L.jpg"));

class StubReply final : public QNetworkReply {
public:
    StubReply(const QNetworkRequest &request, QByteArray payload, int status, QObject *parent)
        : QNetworkReply(parent), payload_(std::move(payload)) {
        setRequest(request);
        setUrl(request.url());
        open(QIODevice::ReadOnly | QIODevice::Unbuffered);
        QTimer::singleShot(10, this, [this, status] {
            if (isFinished()) return;
            setAttribute(QNetworkRequest::HttpStatusCodeAttribute, status);
            if (status == 503) setError(ServiceUnavailableError, QStringLiteral("temporary test failure"));
            emit readyRead();
            setFinished(true);
            emit finished();
        });
    }

    void abort() override {
        if (isFinished()) return;
        setError(OperationCanceledError, QStringLiteral("cancelled"));
        setFinished(true);
        emit finished();
    }

    qint64 bytesAvailable() const override {
        return payload_.size() - position_ + QNetworkReply::bytesAvailable();
    }

protected:
    qint64 readData(char *data, qint64 length) override {
        const auto available = qMin(length, qint64(payload_.size()) - position_);
        if (available <= 0) return isFinished() ? -1 : 0;
        std::memcpy(data, payload_.constData() + position_, size_t(available));
        position_ += available;
        return available;
    }

private:
    QByteArray payload_;
    qint64 position_ = 0;
};

class StubNetwork final : public QNetworkAccessManager {
public:
    explicit StubNetwork(QByteArray image) : image_(std::move(image)) {}
    QList<QUrl> requested;

protected:
    QNetworkReply *createRequest(Operation, const QNetworkRequest &request, QIODevice *) override {
        requested.append(request.url());
        const bool fail = requested.size() == 1;
        return new StubReply(request, fail ? QByteArray() : image_, fail ? 503 : 200, this);
    }

private:
    QByteArray image_;
};

int load(CoverCache &cache, const QStringList &ids) {
    QEventLoop loop;
    int completed = 0;
    int loaded = 0;
    QList<QQuickImageResponse *> requests;
    for (const auto &id : ids) {
        auto *response = cache.requestImageResponse(id, {});
        requests.append(response);
        QObject::connect(response, &QQuickImageResponse::finished, &loop, [&, response] {
            const std::unique_ptr<QQuickTextureFactory> texture(response->textureFactory());
            if (texture && !texture->textureSize().isEmpty() && response->errorString().isEmpty()) ++loaded;
            if (++completed == ids.size()) loop.quit();
        });
    }
    QTimer::singleShot(5000, &loop, &QEventLoop::quit);
    loop.exec();
    qDeleteAll(requests);
    return completed == ids.size() ? loaded : -1;
}

QString encoded(const QByteArray &url) {
    return QString::fromLatin1(QUrl::toPercentEncoding(QString::fromLatin1(url)));
}
}

int main(int argc, char **argv) {
    qputenv("QT_QPA_PLATFORM", "offscreen");
    QGuiApplication app(argc, argv);
    const QTemporaryDir disk;
    if (!disk.isValid()) return 1;

    QImage fixture(500, 600, QImage::Format_RGB32);
    fixture.fill(Qt::red);
    QByteArray payload;
    QBuffer buf(&payload);
    if (!buf.open(QIODevice::WriteOnly) || !fixture.save(&buf, "PNG")) return 2;

    StubNetwork network(payload);
    const auto large = encoded("http://lain.bgm.tv/pic/cover/l/c2/0a/12_24O6L.jpg");
    const auto small = encoded("https://lain.bgm.tv/r/100/pic/cover/l/c2/0a/12_24O6L.jpg");
    const auto unsafe = encoded("https://example.net/pic/cover/l/c2/0a/12_24O6L.jpg");
    {
        CoverCache cache(disk.path(), &network);
        if (load(cache, {large, QStringLiteral("near/") + small}) != 2 ||
            network.requested != QList<QUrl>{thumbnail, thumbnail}) {
            qCritical("Normalized covers should share one request and one retry");
            return 3;
        }
    }
    {
        CoverCache cache(disk.path(), &network);
        if (load(cache, {small, unsafe}) != 1 || network.requested.size() != 2) {
            qCritical("A new provider should read the disk cache and block unapproved hosts");
            return 4;
        }
    }
    {
        const QDir files(disk.path());
        const auto entries = files.entryList({QStringLiteral("*.jpg")}, QDir::Files);
        if (entries.size() != 1) {
            qCritical("The provider should persist one normalized thumbnail");
            return 5;
        }
        QFile corrupt(files.filePath(entries.first()));
        if (!corrupt.open(QIODevice::WriteOnly | QIODevice::Truncate) || corrupt.write("invalid thumbnail") < 0) return 6;
        corrupt.close();
        CoverCache cache(disk.path(), &network);
        if (load(cache, {large}) != 1 || network.requested.size() != 3 || network.requested.last() != thumbnail) {
            qCritical("A corrupt cache entry should trigger a replacement request");
            return 7;
        }
    }
    return 0;
}
