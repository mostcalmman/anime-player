#include "downloader.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QHostAddress>
#include <QRegularExpression>
#include <QSet>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QTimer>
#include <libtorrent/load_torrent.hpp>
#include <libtorrent/session.hpp>
#include <libtorrent/torrent_flags.hpp>
#include <algorithm>
#include <cstdio>

namespace lt = libtorrent;
namespace {
QByteArray bString(const QByteArray &data) { return QByteArray::number(data.size()) + ':' + data; }

QByteArray torrent(const QByteArray &name, const QByteArray &payload, const QByteArray &url, bool peers) {
    QByteArray pieces;
    for (qsizetype offset = 0; offset < payload.size(); offset += 16384)
        pieces += QCryptographicHash::hash(payload.mid(offset, 16384), QCryptographicHash::Sha1);
    const auto info = "4:infod6:lengthi" + QByteArray::number(payload.size()) + "e4:name" + bString(name) +
                      "12:piece lengthi16384e6:pieces" + bString(pieces) + 'e';
    if (url.isEmpty()) return "d" + info + 'e';
    return peers ? "d8:announce" + bString(url) + info + 'e' : "d" + info + "8:url-list" + bString(url) + 'e';
}

void serve(QTcpSocket *client, const QByteArray &payload, bool splitBody) {
    QObject::connect(client, &QTcpSocket::disconnected, client, &QObject::deleteLater);
    QObject::connect(client, &QTcpSocket::readyRead, client,
                     [client, payload, splitBody, request = QByteArray{}, responded = false]() mutable {
        request += client->readAll();
        if (responded || !request.contains("\r\n\r\n")) return;
        responded = true;
        QByteArray response("HTTP/1.1 200 OK\r\n");
        qint64 first = 0;
        qint64 last = payload.size() - 1;
        static const QRegularExpression range(QStringLiteral(R"((?:^|\r\n)Range: bytes=(\d+)-(\d*))"),
                                               QRegularExpression::CaseInsensitiveOption);
        const auto match = range.match(QString::fromLatin1(request));
        if (match.hasMatch()) {
            first = qBound<qint64>(0, match.captured(1).toLongLong(), last);
            if (!match.captured(2).isEmpty()) last = qBound(first, match.captured(2).toLongLong(), last);
            response = "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes " +
                       QByteArray::number(first) + '-' + QByteArray::number(last) + '/' +
                       QByteArray::number(payload.size()) + "\r\n";
        }
        const auto content = payload.mid(first, last - first + 1);
        response += "Accept-Ranges: bytes\r\nConnection: close\r\nContent-Length: " +
                    QByteArray::number(content.size()) + "\r\n\r\n";
        if (request.startsWith("HEAD ")) {
            client->write(response);
            client->disconnectFromHost();
            return;
        }
        if (!splitBody || content.size() < 2) {
            client->write(response + content);
            client->disconnectFromHost();
            return;
        }
        const qsizetype midpoint = content.size() / 2;
        client->write(response + content.left(midpoint));
        client->flush();
        const QByteArray secondChunk = content.mid(midpoint);
        QTimer::singleShot(60, client, [client, secondChunk] {
            client->write(secondChunk);
            client->disconnectFromHost();
        });
    });
}
}

int main(int argc, char **argv) {
    QCoreApplication application(argc, argv);
    QTemporaryDir scratch;
    QTcpServer server;
    if (!scratch.isValid() || !server.listen(QHostAddress::LocalHost)) return 1;
    const bool peers = application.arguments().contains(QStringLiteral("--peers"));
    std::unique_ptr<lt::session> seed;
    if (peers) {
        lt::settings_pack options;
        options.set_str(lt::settings_pack::listen_interfaces, "127.0.0.1:0");
        options.set_bool(lt::settings_pack::enable_dht, false);
        options.set_bool(lt::settings_pack::enable_lsd, false);
        options.set_bool(lt::settings_pack::enable_upnp, false);
        options.set_bool(lt::settings_pack::enable_natpmp, false);
        seed = std::make_unique<lt::session>(std::move(options));
    }
    QByteArray payload;
    for (int i = 0; i < 6000; ++i) payload += QByteArray::number(i) + ":local synthetic payload\n";
    int accepted = 0;
    QObject::connect(&server, &QTcpServer::newConnection, &server, [&] {
        while (auto *client = server.nextPendingConnection()) {
            ++accepted;
            if (!peers) {
                serve(client, payload, true);
                continue;
            }
            const auto port = seed->listen_port();
            const char compact[]{char(127), char(0), char(0), char(1), char(port >> 8), char(port & 255)};
            serve(client, "d8:intervali60e5:peers" + bString(QByteArray(compact, sizeof(compact))) + 'e', false);
        }
    });
    Downloader downloader(scratch.filePath(QStringLiteral("seeds")), scratch.filePath(QStringLiteral("media")),
                          nullptr, Downloader::Network::Loopback);
    const auto series = QStringLiteral("Example [42]");
    const auto destination = scratch.filePath(QStringLiteral("alternate/Example [42]"));
    int received = 0;
    int peakSimultaneousActive = 0;
    QSet<QString> activeHashes;
    QSet<QString> completedHashes;
    QHash<QString, double> lastPercent;

    QObject::connect(&downloader, &Downloader::progress, &application,
                     [&](const QString &hash, double percent, const QString &status) {
        if (percent < 0.0 || percent > 100.0 || status.startsWith(QStringLiteral("下载中 · "))) {
            std::fprintf(stderr, "Invalid progress event for %s: %.4f (%s)\n",
                         qPrintable(hash), percent, qPrintable(status));
            application.exit(10);
            return;
        }
        const double previous = lastPercent.value(hash, -1.0);
        if (percent < previous) {
            std::fprintf(stderr, "Non-monotonic progress for %s: %.4f < %.4f\n",
                         qPrintable(hash), percent, previous);
            application.exit(11);
            return;
        }
        lastPercent.insert(hash, percent);
        if (!completedHashes.contains(hash)) {
            activeHashes.insert(hash);
            peakSimultaneousActive = std::max(peakSimultaneousActive, int(activeHashes.size()));
        }
    });

    QObject::connect(&downloader, &Downloader::completed, &application, [&](const QString &hash, const QString &path) {
        activeHashes.remove(hash);
        completedHashes.insert(hash);
        QFile file(path);
        const bool opened = file.open(QIODevice::ReadOnly);
        const QByteArray actual = opened ? file.readAll() : QByteArray();
        if (!opened || actual != payload) {
            std::fprintf(stderr, "Downloaded payload differs: opened %d, read %lld bytes, expected %lld\n",
                         int(opened), static_cast<long long>(actual.size()), static_cast<long long>(payload.size()));
            application.exit(2);
        } else {
            if (QFileInfo(path).fileName() == QStringLiteral("second.mkv")) {
                const auto storedSeed = scratch.filePath(QStringLiteral("seeds/%1/%2.torrent").arg(series, hash));
                const auto expectedMedia = QDir(destination).filePath(hash + QStringLiteral("/second.mkv"));
                if (!QFile::exists(storedSeed) || QFileInfo(path).canonicalFilePath() != QFileInfo(expectedMedia).canonicalFilePath()) {
                    application.exit(8);
                    return;
                }
                downloader.removeSeed(hash, series);
                if (QFile::exists(storedSeed)) {
                    application.exit(9);
                    return;
                }
            }
            ++received;
        }
    });
    QObject::connect(&downloader, &Downloader::failed, &application, [&](const QString &, const QString &error) {
        std::fprintf(stderr, "Download failed: %s\n", qPrintable(error));
        application.exit(3);
    });
    QObject::connect(&downloader, &Downloader::idle, &application, [&] {
        if (received == 3 && !downloader.busy()) {
            if (peakSimultaneousActive < 2) {
                std::fprintf(stderr, "Expected parallel active downloads (>= 2), observed peak %d\n",
                             peakSimultaneousActive);
                application.exit(12);
                return;
            }
            application.exit(0);
        }
    });
    const auto url = QByteArray("http://127.0.0.1:") + QByteArray::number(server.serverPort()) + '/';
    QTimer::singleShot(peers ? 350 : 0, &application, [&] {
        for (const auto &filename : {QByteArray("first.mkv"), QByteArray("second.mkv"), QByteArray("third.mkv")}) {
            const auto data = torrent(filename, payload, url + (peers ? QByteArray("announce") : filename), peers);
            if (peers) {
                QFile file(scratch.filePath(QString::fromLatin1(filename)));
                if (!file.open(QIODevice::WriteOnly) || file.write(payload) != payload.size()) {
                    application.exit(6);
                    return;
                }
                file.close();
                const auto seedData = torrent(filename, payload, {}, false);
                auto parameters = lt::load_torrent_buffer({seedData.constData(), seedData.size()});
                parameters.save_path = scratch.path().toStdString();
                parameters.flags |= lt::torrent_flags::seed_mode;
                parameters.flags &= ~(lt::torrent_flags::paused | lt::torrent_flags::auto_managed);
                lt::error_code error;
                seed->add_torrent(std::move(parameters), error);
                if (error) {
                    std::fprintf(stderr, "%s\n", error.message().c_str());
                    application.exit(7);
                    return;
                }
            }
            QString problem;
            const auto hash = Downloader::inspect(data, &problem);
            const bool organized = filename == "second.mkv";
            const auto seedFolder = organized ? series : QString();
            if (hash.isEmpty() || !downloader.saveSeed(hash, data, seedFolder)) {
                std::fprintf(stderr, "Invalid fixture: %s\n", qPrintable(problem));
                application.exit(4);
                return;
            }
            downloader.enqueue(hash, organized ? destination : QString(), seedFolder);
        }
    });
    QTimer::singleShot(32000, &application, [&] {
        std::fprintf(stderr, "Download/idle deadline exceeded (%d completed, %d server connections, seed port %d)\n",
                     received, accepted, seed ? int(seed->listen_port()) : 0);
        application.exit(5);
    });
    return application.exec();
}
