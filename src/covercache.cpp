#include "covercache.h"

#include <QBuffer>
#include <QCache>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <QMutex>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPointer>
#include <QQueue>
#include <QRegularExpression>
#include <QSaveFile>
#include <QThreadPool>
#include <QTimer>
#include <QUrl>
#include <algorithm>
#include <atomic>

namespace {
constexpr int parallelRequests = 4;
constexpr int maximumJobs = 128;
constexpr int maximumCacheFiles = 1200;
constexpr qint64 maximumCacheBytes = 64 * 1024 * 1024;
constexpr qint64 maximumBody = 2 * 1024 * 1024;
constexpr qint64 retryCooldownMs = 30000;
const QSize thumbnailSize(420, 540);

struct Ticket {
    quint64 id;
    std::atomic<bool> cancelled{false};
};

QUrl normalizedCover(const QString &id) {
    const auto text = id.startsWith(QStringLiteral("https://")) || id.startsWith(QStringLiteral("http://"))
        ? id : QUrl::fromPercentEncoding(id.toUtf8());
    const QUrl supplied(text, QUrl::StrictMode);
    if (!supplied.isValid() || supplied.host() != QStringLiteral("lain.bgm.tv") ||
        (supplied.scheme() != QStringLiteral("https") && supplied.scheme() != QStringLiteral("http")) ||
        supplied.port() != -1 || !supplied.userInfo().isEmpty()) {
        return {};
    }
    static const QRegularExpression pattern(
        QStringLiteral(R"(^/(?:r/[0-9]{1,5}/)?pic/cover/[lcmsg]/((?:[0-9a-f]{2}/){2}[A-Za-z0-9_-][A-Za-z0-9_.-]{0,128}\.(?:jpe?g|png|webp))$)"),
        QRegularExpression::CaseInsensitiveOption);
    const auto match = pattern.match(supplied.path());
    if (!match.hasMatch()) return {};
    QUrl result;
    result.setScheme(QStringLiteral("https"));
    result.setHost(QStringLiteral("lain.bgm.tv"));
    result.setPath(QStringLiteral("/r/400/pic/cover/l/") + match.captured(1));
    return result;
}

QImage readThumbnail(QIODevice &device) {
    QImageReader reader(&device);
    reader.setDecideFormatFromContent(true);
    reader.setAutoTransform(true);
    const auto size = reader.size();
    const auto format = reader.format().toLower();
    if (!size.isValid() || size.isEmpty() || size.width() > 5000 || size.height() > 5000 ||
        qint64(size.width()) * size.height() > 12000000 ||
        (format != "jpeg" && format != "png" && format != "webp")) {
        return {};
    }
    if (size.width() > thumbnailSize.width() || size.height() > thumbnailSize.height())
        reader.setScaledSize(size.scaled(thumbnailSize, Qt::KeepAspectRatio));
    return reader.read();
}

bool transientError(QNetworkReply::NetworkError error, int status) {
    return status == 408 || status == 429 || status >= 500 ||
           error == QNetworkReply::TimeoutError || error == QNetworkReply::ProxyTimeoutError ||
           error == QNetworkReply::TemporaryNetworkFailureError ||
           error == QNetworkReply::RemoteHostClosedError ||
           error == QNetworkReply::NetworkSessionFailedError;
}
}

class CoverStore final : public QObject {
    Q_OBJECT
public:
    explicit CoverStore(const QString &directory, QNetworkAccessManager *network)
        : network_(network ? network : new QNetworkAccessManager(this)) {
        workers_.setMaxThreadCount(2);
        workers_.setExpiryTimeout(30000);
        if (!directory.isEmpty() && QDir().mkpath(directory) && !QFileInfo(directory).isSymLink()) {
            directory_ = QDir(directory).absolutePath();
            trimDisk();
        }
    }

    ~CoverStore() override {
        workers_.waitForDone();
        // Stop only requests made by this provider when sharing a manager.
        for (const auto &reply : replies_) {
            if (!reply) continue;
            disconnect(reply, nullptr, this, nullptr);
            reply->abort();
            reply->deleteLater();
        }
    }

    void prune(int days) {
        if (directory_.isEmpty()) return;
        workers_.waitForDone();
        ++diskRevision_;
        const auto cutoff = QDateTime::currentDateTimeUtc().addDays(-days);
        const auto entries = QDir(directory_).entryInfoList({QStringLiteral("*.jpg")}, QDir::Files | QDir::NoSymLinks);
        for (const auto &entry : entries) {
            if (days == 0 || entry.lastModified() <= cutoff) QFile::remove(entry.absoluteFilePath());
        }
        if (days == 0) decoded_.clear();
        trimDisk();
    }

    void request(const QString &itemId, const std::shared_ptr<Ticket> &ticket) {
        if (ticket->cancelled) return;
        const bool low = itemId.startsWith(QStringLiteral("near/"));
        const auto url = normalizedCover(low ? itemId.mid(5) : itemId);
        if (url.isEmpty()) {
            emit result(ticket->id, {}, QStringLiteral("无可用的 Bangumi 封面地址"));
            return;
        }
        const auto key = url.toString(QUrl::FullyEncoded);
        if (const auto *saved = decoded_.object(key)) {
            emit result(ticket->id, *saved, {});
            return;
        }
        auto found = jobs_.find(key);
        if (found != jobs_.end()) {
            found->tickets.append(ticket);
            if (found->low && !low) {
                found->low = false;
                if (found->phase == Phase::Waiting) {
                    low_.removeAll(key);
                    high_.enqueue(key);
                    pump();
                }
            }
            return;
        }
        const auto now = QDateTime::currentMSecsSinceEpoch();
        if (!network_ || blockedUntil_.value(key) > now || jobs_.size() >= maximumJobs) {
            emit result(ticket->id, {}, QStringLiteral("封面暂时不可用"));
            return;
        }
        jobs_.insert(key, Job{url, {ticket}, low, Phase::Disk, 0});
        const auto path = diskFile(key);
        if (path.isEmpty() || !QFileInfo::exists(path)) {
            queue(key);
            return;
        }

        workers_.start([this, key, path, revision = diskRevision_] {
            QFile entry(path);
            QImage image;
            const QFileInfo file(path);
            const auto oldSize = file.size();
            if (!file.isSymLink() && oldSize > 0 && oldSize <= maximumBody &&
                entry.open(QIODevice::ReadWrite)) {
                image = readThumbnail(entry);
                if (!image.isNull()) entry.setFileTime(QDateTime::currentDateTimeUtc(), QFileDevice::FileModificationTime);
            }
            entry.close();
            const bool removed = image.isNull() && !file.isSymLink() && entry.remove();
            QMetaObject::invokeMethod(this, [this, key, image, removed, oldSize, revision] {
                if (removed && revision == diskRevision_) {
                    diskBytes_ = qMax<qint64>(0, diskBytes_ - oldSize);
                    diskFiles_ = qMax(0, diskFiles_ - 1);
                }
                if (image.isNull()) queue(key);
                else done(key, image, {});
            }, Qt::QueuedConnection);
        });
    }

signals:
    void result(quint64 id, const QImage &image, const QString &error);

private:
    enum class Phase { Disk, Waiting, Network, Decode, Retry };
    struct Job {
        QUrl url;
        QList<std::weak_ptr<Ticket>> tickets;
        bool low;
        Phase phase;
        int attempts;
    };
    struct Body {
        QByteArray bytes;
        bool overflow = false;
    };

    static bool hasListener(const Job &job) {
        return std::any_of(job.tickets.cbegin(), job.tickets.cend(), [](const auto &weak) {
            const auto listener = weak.lock();
            return listener && !listener->cancelled;
        });
    }

    QString diskFile(const QString &key) const {
        if (directory_.isEmpty()) return {};
        const auto name = QCryptographicHash::hash(key.toUtf8(), QCryptographicHash::Sha256).toHex();
        return QDir(directory_).filePath(QString::fromLatin1(name) + QStringLiteral(".jpg"));
    }

    void trimDisk() {
        const auto files = QDir(directory_).entryInfoList(
            {QStringLiteral("*.jpg")}, QDir::Files | QDir::NoSymLinks, QDir::Time | QDir::Reversed);
        diskFiles_ = int(files.size());
        diskBytes_ = 0;
        for (const auto &entry : files) diskBytes_ += entry.size();
        for (const auto &entry : files) {
            if (diskBytes_ <= maximumCacheBytes && diskFiles_ <= maximumCacheFiles) break;
            if (QFile::remove(entry.absoluteFilePath())) {
                diskBytes_ -= entry.size();
                --diskFiles_;
            }
        }
    }

    void queue(const QString &key) {
        auto found = jobs_.find(key);
        if (found == jobs_.end()) return;
        found->phase = Phase::Waiting;
        (found->low ? low_ : high_).enqueue(key);
        pump();
    }

    void pump() {
        while (active_ < parallelRequests && (!high_.isEmpty() || (!activeLow_ && !low_.isEmpty()))) {
            const auto key = high_.isEmpty() ? low_.dequeue() : high_.dequeue();
            auto found = jobs_.find(key);
            if (found == jobs_.end() || found->phase != Phase::Waiting) continue;
            if (!hasListener(*found)) {
                jobs_.erase(found);
                continue;
            }
            if (!network_) {
                done(key, {}, QStringLiteral("封面网络服务不可用"));
                continue;
            }
            start(key, *found);
        }
    }

    void start(const QString &key, Job &job) {
        job.phase = Phase::Network;
        ++job.attempts;
        const bool startedLow = job.low;
        ++active_;
        if (startedLow) ++activeLow_;
        QNetworkRequest request(job.url);
        request.setTransferTimeout(9000);
        request.setMaximumRedirectsAllowed(2);
        request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::SameOriginRedirectPolicy);
        request.setPriority(startedLow ? QNetworkRequest::LowPriority : QNetworkRequest::HighPriority);
        request.setRawHeader("User-Agent", "AnimePlayer/0.1 (mostcalmman; https://github.com/mostcalmman/anime-player)");
        request.setRawHeader("Accept", "image/jpeg,image/png,image/webp,image/*;q=0.8");
        auto *reply = network_->get(request);
        reply->setReadBufferSize(maximumBody + 1);
        replies_.insert(key, reply);
        const auto body = std::make_shared<Body>();
        connect(reply, &QIODevice::readyRead, this, [reply, body] {
            if (body->overflow) return;
            body->bytes += reply->read(maximumBody - body->bytes.size() + 1);
            if (body->bytes.size() > maximumBody) {
                body->overflow = true;
                reply->abort();
            }
        });
        connect(reply, &QNetworkReply::finished, this, [this, key, startedLow, reply, body] {
            --active_;
            if (startedLow) --activeLow_;
            replies_.remove(key);
            const auto response = reply->error();
            const auto status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if (!body->overflow && response == QNetworkReply::NoError)
                body->bytes += reply->read(maximumBody - body->bytes.size() + 1);
            reply->deleteLater();
            auto found = jobs_.find(key);
            if (found == jobs_.end()) {
                pump();
                return;
            }
            if (body->overflow || body->bytes.size() > maximumBody) {
                done(key, {}, QStringLiteral("封面超过大小限制"));
            } else if (response == QNetworkReply::NoError && status == 200) {
                found->phase = Phase::Decode;
                decode(key, std::move(body->bytes));
            } else if (found->attempts < 2 && hasListener(*found) && transientError(response, status)) {
                found->phase = Phase::Retry;
                QTimer::singleShot(status == 429 ? 2500 : 700, this, [this, key] { queue(key); });
            } else {
                done(key, {}, QStringLiteral("封面下载失败"));
            }
            pump();
        });
    }

    void decode(const QString &key, QByteArray bytes) {
        const auto path = diskFile(key);
        workers_.start([this, key, path, bytes = std::move(bytes), revision = diskRevision_]() mutable {
            QBuffer input(&bytes);
            input.open(QIODevice::ReadOnly);
            const auto image = readThumbnail(input);
            qint64 newSize = 0;
            qint64 oldSize = 0;
            if (!image.isNull() && !path.isEmpty() && !QFileInfo(path).isSymLink()) {
                oldSize = QFileInfo(path).size();
                QSaveFile saved(path);
                if (saved.open(QIODevice::WriteOnly) && image.save(&saved, "JPEG", 86) && saved.commit())
                    newSize = QFileInfo(path).size();
            }
            QMetaObject::invokeMethod(this, [this, key, image, newSize, oldSize, revision] {
                if (newSize > 0 && revision == diskRevision_) {
                    diskBytes_ += newSize - oldSize;
                    if (!oldSize) ++diskFiles_;
                    if (diskBytes_ > maximumCacheBytes || diskFiles_ > maximumCacheFiles) trimDisk();
                }
                done(key, image, image.isNull() ? QStringLiteral("封面格式无效") : QString());
            }, Qt::QueuedConnection);
        });
    }

    void done(const QString &key, const QImage &image, const QString &error) {
        auto found = jobs_.find(key);
        if (found == jobs_.end()) return;
        const auto recipients = std::move(found->tickets);
        jobs_.erase(found);
        if (!image.isNull()) {
            decoded_.insert(key, new QImage(image), image.sizeInBytes());
            blockedUntil_.remove(key);
        } else {
            if (blockedUntil_.size() > 256) blockedUntil_.clear();
            blockedUntil_.insert(key, QDateTime::currentMSecsSinceEpoch() + retryCooldownMs);
        }
        for (const auto &recipient : recipients) {
            const auto listener = recipient.lock();
            if (listener && !listener->cancelled) emit result(listener->id, image, error);
        }
    }

    QPointer<QNetworkAccessManager> network_;
    QString directory_;
    QThreadPool workers_;
    QCache<QString, QImage> decoded_{24 * 1024 * 1024};
    QHash<QString, Job> jobs_;
    QHash<QString, QPointer<QNetworkReply>> replies_;
    QHash<QString, qint64> blockedUntil_;
    QQueue<QString> high_;
    QQueue<QString> low_;
    quint64 diskRevision_ = 0;
    qint64 diskBytes_ = 0;
    int diskFiles_ = 0;
    int active_ = 0;
    int activeLow_ = 0;
};

namespace {
class CoverResponse final : public QQuickImageResponse {
public:
    explicit CoverResponse(CoverStore *store, std::shared_ptr<Ticket> ticket)
        : ticket_(std::move(ticket)) {
        QObject::connect(store, &CoverStore::result, this,
            [this](quint64 id, const QImage &image, const QString &error) {
                if (id == ticket_->id) complete(image, error);
            }, Qt::QueuedConnection);
    }

    QQuickTextureFactory *textureFactory() const override {
        QMutexLocker guard(&lock_);
        return image_.isNull() ? nullptr : QQuickTextureFactory::textureFactoryForImage(image_);
    }

    QString errorString() const override {
        QMutexLocker guard(&lock_);
        return error_;
    }

    void cancel() override {
        ticket_->cancelled = true;
        QMetaObject::invokeMethod(this, [this] { complete({}, QStringLiteral("已取消")); }, Qt::QueuedConnection);
    }

private:
    void complete(const QImage &image, const QString &error) {
        {
            QMutexLocker guard(&lock_);
            if (finished_) return;
            finished_ = true;
            image_ = image;
            error_ = error;
        }
        emit finished();
    }

    std::shared_ptr<Ticket> ticket_;
    mutable QMutex lock_;
    QImage image_;
    QString error_;
    bool finished_ = false;
};
}

CoverCache::CoverCache(const QString &directory, QNetworkAccessManager *network)
    : store_(std::make_unique<CoverStore>(directory, network)) {}

CoverCache::~CoverCache() = default;

void CoverCache::prune(int days) { store_->prune(days); }

QQuickImageResponse *CoverCache::requestImageResponse(const QString &id, const QSize &) {
    static std::atomic<quint64> nextId{1};
    auto ticket = std::make_shared<Ticket>();
    ticket->id = nextId.fetch_add(1, std::memory_order_relaxed);
    auto *store = store_.get();
    auto *response = new CoverResponse(store, ticket);
    QMetaObject::invokeMethod(store, [store, id, ticket] { store->request(id, ticket); }, Qt::QueuedConnection);
    return response;
}

#include "covercache.moc"
