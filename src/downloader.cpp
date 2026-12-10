#include "downloader.h"
#include "catalog.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStorageInfo>
#include <libtorrent/alert_types.hpp>
#include <libtorrent/file_storage.hpp>
#include <libtorrent/load_torrent.hpp>
#include <libtorrent/read_resume_data.hpp>
#include <libtorrent/session.hpp>
#include <libtorrent/torrent_flags.hpp>
#include <libtorrent/write_resume_data.hpp>
#include <algorithm>
#include <chrono>
#include <exception>

namespace lt = libtorrent;
namespace {
struct Selection {
    lt::add_torrent_params parameters;
    QString hash;
    QString video;
    qint64 videoSize = 0;
    qint64 size = 0;
};

bool validHash(const QString &hash) {
    static const QRegularExpression allowed(QStringLiteral("^(?:[0-9a-f]{40}|[0-9a-f]{64})$"));
    return allowed.match(hash).hasMatch();
}

bool safePath(const QString &path) {
    if (path.isEmpty() || QDir::isAbsolutePath(path) || path.contains(u':') || path.contains(u'\\')) return false;
    static const QRegularExpression reserved(QStringLiteral(R"(^(?:CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(?:\..*)?$)"),
                                               QRegularExpression::CaseInsensitiveOption);
    const auto parts = path.split(u'/');
    return std::all_of(parts.cbegin(), parts.cend(), [](const QString &p) {
        return !p.isEmpty() && p != QStringLiteral(".") && p != QStringLiteral("..") &&
            !p.endsWith(u'.') && !p.endsWith(u' ') && !reserved.match(p).hasMatch() &&
            std::none_of(p.cbegin(), p.cend(), [](QChar c) {
                return c.unicode() < 32 || QStringLiteral("<>\"|?*").contains(c);
            });
    });
}

Selection inspectSeed(const QByteArray &data, QString *error) {
    Selection result;
    if (data.isEmpty() || data.size() > 4 * 1024 * 1024) {
        *error = QStringLiteral("种子文件大小无效");
        return result;
    }
    try {
        result.parameters = lt::load_torrent_buffer({data.constData(), data.size()});
    } catch (const std::exception &) {
        *error = QStringLiteral("无法读取种子元数据");
        return {};
    }
    const auto torrent = result.parameters.ti;
    const auto hashes = torrent->info_hashes();
    result.hash = hashes.has_v1() ? QByteArray(hashes.v1.data(), int(hashes.v1.size())).toHex() :
                                   QByteArray(hashes.v2.data(), int(hashes.v2.size())).toHex();
    const auto &files = torrent->files();
    if (files.num_files() > 60) {
        *error = QStringLiteral("种子包含过多文件");
        return {};
    }

    QStringList paths;
    result.parameters.file_priorities.resize(size_t(files.num_files()), lt::dont_download);
    lt::file_index_t video{-1};
    for (const auto index : files.file_range()) {
        auto path = QString::fromStdString(files.file_path(index));
#ifdef Q_OS_WIN
        path = QDir::fromNativeSeparators(path);
#endif
        const auto flags = files.file_flags(index);
        if (!safePath(path) || (flags & lt::file_storage::flag_symlink)) {
            *error = QStringLiteral("种子包含不可接受的文件路径");
            return {};
        }
        paths.append(path);
        if (isVideo(path)) {
            if (video != lt::file_index_t{-1}) {
                *error = QStringLiteral("多视频或合集不会自动下载");
                return {};
            }
            video = index;
            result.video = path;
            result.videoSize = files.file_size(index);
            result.size = result.videoSize;
        }
    }
    if (video == lt::file_index_t{-1} || result.size <= 0) {
        *error = QStringLiteral("种子没有支持的视频文件");
        return {};
    }
    result.parameters.file_priorities[size_t(int(video))] = lt::default_priority;
    const QFileInfo main(result.video);
    for (const auto index : files.file_range()) {
        const auto &path = paths.at(int(index));
        if (!isSubtitle(path)) continue;
        const QFileInfo subtitle(path);
        const auto mainName = main.completeBaseName();
        if (subtitle.path() == main.path() &&
            (subtitle.completeBaseName().compare(mainName, Qt::CaseInsensitive) == 0 ||
             subtitle.completeBaseName().startsWith(mainName + u'.', Qt::CaseInsensitive))) {
            result.parameters.file_priorities[size_t(int(index))] = lt::default_priority;
            result.size += files.file_size(index);
        }
    }
    return result;
}

bool writeFile(const QString &path, const QByteArray &contents) {
    QSaveFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size() && file.commit();
}
}

struct Downloader::Work {
    QString hash;
    QString seedFolder;
    QString video;
    QString directory;
    qint64 videoSize = 0;
    lt::torrent_handle handle;
    QElapsedTimer active;
    qint64 lastSaved = 0;
    qint64 lastProgressAt = 0;
    qint64 finishingAt = -1;
    int lastProgress = -1;
};

Downloader::Downloader(QString stateDirectory, QString mediaDirectory, QObject *parent, Network network)
    : QObject(parent), stateDirectory_(std::move(stateDirectory)), mediaDirectory_(std::move(mediaDirectory)),
      network_(network) {
    QDir().mkpath(stateDirectory_);
    QDir().mkpath(mediaDirectory_);
    timer_.setInterval(200);
    connect(&timer_, &QTimer::timeout, this, &Downloader::tick);
}

Downloader::~Downloader() {
    shutdown();
    if (closing_) {
        closing_->wait();
        delete closing_;
    }
}
bool Downloader::busy() const { return work_ || !queue_.empty() || closing_ || session_; }
QString Downloader::stateFile(const QString &hash, const QString &extension, const QString &seedFolder) const {
    if (seedFolder.isEmpty()) return QDir(stateDirectory_).filePath(hash + extension);
    if (!safePath(seedFolder) || seedFolder.contains(u'/')) return {};
    const auto folder = QDir(stateDirectory_).filePath(seedFolder);
    const auto canonicalRoot = QDir(stateDirectory_).canonicalPath();
    if (canonicalRoot.isEmpty() || QDir(folder).canonicalPath() != QDir(canonicalRoot).filePath(seedFolder)) return {};
    return QDir(folder).filePath(hash + extension);
}
QString Downloader::inspect(const QByteArray &data, QString *error) {
    return inspectSeed(data, error).hash;
}
bool Downloader::saveSeed(const QString &hash, const QByteArray &data, const QString &seedFolder) {
    if (!validHash(hash)) return false;
    if (!seedFolder.isEmpty() && (!safePath(seedFolder) || seedFolder.contains(u'/') ||
        !QDir(stateDirectory_).mkpath(seedFolder))) return false;
    const auto path = stateFile(hash, QStringLiteral(".torrent"), seedFolder);
    return !path.isEmpty() && !QFileInfo(path).isSymLink() && writeFile(path, data);
}
void Downloader::removeSeed(const QString &hash, const QString &seedFolder) {
    if (!validHash(hash)) return;
    const auto path = stateFile(hash, QStringLiteral(".torrent"), seedFolder);
    if (!path.isEmpty()) QFile::remove(path);
    if (!seedFolder.isEmpty() && !path.isEmpty()) QDir(stateDirectory_).rmdir(seedFolder);
}
void Downloader::enqueue(const QString &hash, const QString &destination, const QString &seedFolder) {
    if (quitting_ || !validHash(hash) || (work_ && work_->hash == hash) ||
        std::any_of(queue_.cbegin(), queue_.cend(), [&hash](const Job &job) { return job.hash == hash; })) return;
    queue_.enqueue({hash, destination, seedFolder});
    next();
}

void Downloader::next() {
    if (work_ || closing_ || quitting_) return;
    while (!queue_.isEmpty()) {
        const auto job = queue_.dequeue();
        const auto &hash = job.hash;
        QFile seed(stateFile(hash, QStringLiteral(".torrent"), job.seedFolder));
        QString problem;
        Selection selection;
        if (seed.open(QIODevice::ReadOnly)) selection = inspectSeed(seed.read(4 * 1024 * 1024 + 1), &problem);
        if (selection.hash != hash) {
            emit failed(hash, problem.isEmpty() ? QStringLiteral("种子文件不存在或已改变") : problem);
            continue;
        }
        const auto destination = job.destination.isEmpty() ? mediaDirectory_ : job.destination;
        const auto directory = QDir(destination).filePath(hash);
        if (QFileInfo(destination).isSymLink() || QFileInfo(directory).isSymLink() || !QDir().mkpath(directory)) {
            emit failed(hash, QStringLiteral("无法创建下载目录"));
            continue;
        }
        const auto canonicalRoot = QDir(destination).canonicalPath();
        if (QDir(directory).canonicalPath() != QDir(canonicalRoot).filePath(hash)) {
            emit failed(hash, QStringLiteral("下载目录已被重定向"));
            continue;
        }
        const QStorageInfo storage(directory);
        QFile resume(stateFile(hash, QStringLiteral(".fastresume"), job.seedFolder));
        if (resume.open(QIODevice::ReadOnly)) {
            lt::error_code code;
            const auto bytes = resume.read(4 * 1024 * 1024 + 1);
            auto previous = lt::read_resume_data({bytes.constData(), bytes.size()}, code);
            if (!code && previous.info_hashes == selection.parameters.info_hashes) {
                previous.ti = selection.parameters.ti;
                previous.file_priorities = selection.parameters.file_priorities;
                previous.renamed_files.clear();
                selection.parameters = std::move(previous);
            }
        } else if (storage.isValid() && storage.bytesAvailable() >= 0 && storage.bytesAvailable() < selection.size) {
            emit failed(hash, QStringLiteral("目标磁盘空间不足"));
            continue;
        }

        if (!session_) {
            lt::settings_pack settings;
            settings.set_bool(lt::settings_pack::enable_upnp, false);
            settings.set_bool(lt::settings_pack::enable_natpmp, false);
            settings.set_bool(lt::settings_pack::enable_lsd, false);
            const bool localOnly = network_ == Network::Loopback;
            settings.set_bool(lt::settings_pack::enable_dht, !localOnly);
            settings.set_str(lt::settings_pack::listen_interfaces, localOnly ? "127.0.0.1:0" : "0.0.0.0:0,[::]:0");
            settings.set_int(lt::settings_pack::connections_limit, 70);
            const auto alerts = lt::alert_category::status | lt::alert_category::error | lt::alert_category::storage;
            settings.set_int(lt::settings_pack::alert_mask, int(static_cast<std::uint32_t>(alerts)));
            try {
                session_ = std::make_unique<lt::session>(std::move(settings));
                session_->set_alert_notify([this] {
                    QMetaObject::invokeMethod(this, &Downloader::tick, Qt::QueuedConnection);
                });
            } catch (const std::exception &e) {
                emit failed(hash, QString::fromUtf8(e.what()));
                continue;
            }
        }
        auto &parameters = selection.parameters;
        parameters.save_path = directory.toStdString();
        parameters.flags &= ~(lt::torrent_flags::auto_managed | lt::torrent_flags::paused |
                              lt::torrent_flags::seed_mode | lt::torrent_flags::upload_mode |
                              lt::torrent_flags::share_mode);
        lt::error_code code;
        const auto handle = session_->add_torrent(std::move(parameters), code);
        if (code) {
            emit failed(hash, QString::fromStdString(code.message()));
            continue;
        }
        work_ = std::make_unique<Work>();
        work_->hash = hash;
        work_->seedFolder = job.seedFolder;
        work_->video = selection.video;
        work_->directory = directory;
        work_->videoSize = selection.videoSize;
        work_->handle = handle;
        work_->active.start();
        timer_.start();
        emit progress(hash, 0, QStringLiteral("正在连接节点"));
        return;
    }
    closeSession();
}

void Downloader::tick() {
    if (!session_ || !work_) return;
    std::vector<lt::alert *> alerts;
    session_->pop_alerts(&alerts);
    for (const auto *alert : alerts) {
        if (const auto *resume = lt::alert_cast<lt::save_resume_data_alert>(alert)) {
            if (resume->handle != work_->handle) continue;
            const auto bytes = lt::write_resume_data_buf(resume->params);
            writeFile(stateFile(work_->hash, QStringLiteral(".fastresume"), work_->seedFolder), {bytes.data(), qsizetype(bytes.size())});
        }
        if (const auto *finished = lt::alert_cast<lt::torrent_finished_alert>(alert)) {
            if (finished->handle == work_->handle) settle();
        }
        if (const auto *flushed = lt::alert_cast<lt::cache_flushed_alert>(alert)) {
            if (flushed->handle == work_->handle && work_->finishingAt >= 0) {
                finish();
                return;
            }
        }
        if (const auto *error = lt::alert_cast<lt::torrent_error_alert>(alert)) {
            if (error->handle == work_->handle) {
                fail(QString::fromStdString(error->error.message()));
                return;
            }
        }
    }
    if (work_->finishingAt >= 0) {
        if (work_->active.elapsed() - work_->finishingAt > 15000)
            fail(QStringLiteral("写入视频文件超时，可重试后重新校验"));
        return;
    }
    const auto status = work_->handle.status();
    if (status.errc) {
        fail(QString::fromStdString(status.errc.message()));
        return;
    }
    if (status.is_finished) {
        settle();
        return;
    }
    const auto elapsed = work_->active.elapsed();
    if (elapsed - work_->lastSaved > 15000) {
        work_->lastSaved = elapsed;
        work_->handle.save_resume_data(lt::torrent_handle::only_if_modified);
    }
    const int percent = status.progress_ppm / 10000;
    if (percent != work_->lastProgress || status.download_payload_rate > 0) {
        work_->lastProgressAt = elapsed;
        work_->lastProgress = percent;
    }
    if (elapsed - work_->lastProgressAt > 10 * 60 * 1000) {
        fail(QStringLiteral("长时间没有下载进度，可稍后重试"));
        return;
    }
    emit progress(work_->hash, percent, status.num_peers == 0 ? QStringLiteral("等待可用节点") :
                  QStringLiteral("下载中 · %1 KiB/s").arg(status.download_payload_rate / 1024));
}

void Downloader::settle() {
    if (work_->finishingAt >= 0) return;
    work_->finishingAt = work_->active.elapsed();
    work_->handle.pause();
    work_->handle.flush_cache();
    emit progress(work_->hash, 100, QStringLiteral("正在完成写入"));
}

void Downloader::finish() {
    auto task = std::move(work_);
    session_->remove_torrent(task->handle);
    const auto path = QFileInfo(QDir(task->directory).filePath(task->video)).canonicalFilePath();
    const auto taskRoot = QDir(task->directory).canonicalPath();
    const QFileInfo file(path);
    if (!taskRoot.isEmpty() && path.startsWith(taskRoot + u'/') && file.isFile() && file.size() == task->videoSize) {
        QFile::remove(stateFile(task->hash, QStringLiteral(".fastresume"), task->seedFolder));
        emit completed(task->hash, path);
    } else {
        emit failed(task->hash, QStringLiteral("无法核对完成的视频文件"));
    }
    next();
}

void Downloader::fail(const QString &reason) {
    auto task = std::move(work_);
    task->handle.pause();
    session_->remove_torrent(task->handle);
    emit failed(task->hash, reason);
    next();
}
void Downloader::cancel(const QString &hash) {
    queue_.removeIf([&hash](const Job &job) { return job.hash == hash; });
    if (work_ && work_->hash == hash) fail(QStringLiteral("已取消，可重新下载"));
}
void Downloader::closeSession() {
    timer_.stop();
    if (!session_) {
        if (!closing_) emit idle();
        return;
    }
    session_->set_alert_notify({});
    auto *instance = session_.release();
    closing_ = QThread::create([instance] {
        std::unique_ptr<lt::session> closed(instance);
        auto wait = closed->abort();
        closed.reset();
    });
    connect(closing_, &QThread::finished, this, [this] {
        closing_->deleteLater();
        closing_ = nullptr;
        next();
    });
    closing_->start();
}

void Downloader::shutdown() {
    if (quitting_) return;
    quitting_ = true;
    queue_.clear();
    if (work_ && session_) {
        work_->handle.pause();
        work_->handle.save_resume_data(lt::torrent_handle::flush_disk_cache);
        QElapsedTimer limit;
        limit.start();
        while (limit.elapsed() < 1200) {
            session_->wait_for_alert(std::chrono::milliseconds(60));
            std::vector<lt::alert *> alerts;
            session_->pop_alerts(&alerts);
            bool saved = false;
            for (const auto *alert : alerts) {
                if (const auto *resume = lt::alert_cast<lt::save_resume_data_alert>(alert)) {
                    if (resume->handle != work_->handle) continue;
                    const auto bytes = lt::write_resume_data_buf(resume->params);
                    writeFile(stateFile(work_->hash, QStringLiteral(".fastresume"), work_->seedFolder), {bytes.data(), qsizetype(bytes.size())});
                    saved = true;
                }
            }
            if (saved) break;
        }
        session_->remove_torrent(work_->handle);
        work_.reset();
    }
    closeSession();
}
