#include "downloader.h"
#include "catalog.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QPair>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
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
#include <cmath>
#include <exception>
#include <utility>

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
    QString storageRoot;
    qint64 videoSize = 0;
    qint64 totalSize = 0;
    lt::torrent_handle handle;
    QElapsedTimer active;
    qint64 lastSaved = 0;
    qint64 lastProgressAt = 0;
    qint64 finishingAt = -1;
    double maxPercent = 0.0;
    double lastActivePercent = 0.0;
    double lastEmittedPercent = -1.0;
    qint64 lastEmittedAt = -1000;
    QString lastStatusText;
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
        closing_ = nullptr;
    }
}
bool Downloader::busy() const { return !active_.isEmpty() || !queue_.isEmpty() || closing_ || session_; }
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
    if (quitting_ || !validHash(hash) || active_.contains(hash) ||
        std::any_of(queue_.cbegin(), queue_.cend(), [&hash](const Job &job) { return job.hash == hash; })) return;
    queue_.enqueue({hash, destination, seedFolder});
    next();
}

void Downloader::next() {
    if (starting_ || closing_ || quitting_) return;
    struct StartingGuard {
        bool &flag;
        ~StartingGuard() { flag = false; }
    };
    starting_ = true;
    {
        StartingGuard guard{starting_};
        while (!quitting_ && !closing_ && active_.size() < kMaxConcurrent && !queue_.isEmpty()) {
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
            bool resumed = false;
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
                    resumed = true;
                }
            }
            if (!resumed && storage.isValid() && storage.bytesAvailable() >= 0) {
                qint64 reserved = 0;
                const auto rootPath = storage.rootPath();
                if (!rootPath.isEmpty()) {
                    for (const auto &other : std::as_const(active_)) {
                        if (other->finishingAt >= 0 || other->storageRoot != rootPath || !other->handle.is_valid())
                            continue;
                        qint64 wanted = other->totalSize;
                        qint64 done = 0;
                        try {
                            const auto st = other->handle.status();
                            if (st.total_wanted > 0) wanted = st.total_wanted;
                            done = st.total_wanted_done;
                        } catch (const std::exception &) {
                        }
                        reserved += std::max<qint64>(0, wanted - done);
                    }
                }
                if (storage.bytesAvailable() - reserved < selection.size) {
                    emit failed(hash, QStringLiteral("目标磁盘空间不足"));
                    continue;
                }
            }

            if (!session_) {
                lt::settings_pack settings;
                settings.set_bool(lt::settings_pack::enable_upnp, false);
                settings.set_bool(lt::settings_pack::enable_natpmp, false);
                settings.set_bool(lt::settings_pack::enable_lsd, false);
                const bool localOnly = network_ == Network::Loopback;
                settings.set_bool(lt::settings_pack::enable_dht, !localOnly);
                settings.set_str(lt::settings_pack::listen_interfaces, localOnly ? "127.0.0.1:0" : "0.0.0.0:0,[::]:0");
                settings.set_int(lt::settings_pack::connections_limit, 280);
                settings.set_int(lt::settings_pack::active_downloads, kMaxConcurrent);
                settings.set_int(lt::settings_pack::active_limit, kMaxConcurrent + 4);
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
            parameters.max_connections = 60;
            parameters.flags &= ~(lt::torrent_flags::auto_managed | lt::torrent_flags::paused |
                                  lt::torrent_flags::seed_mode | lt::torrent_flags::upload_mode |
                                  lt::torrent_flags::share_mode);
            lt::error_code code;
            const auto handle = session_->add_torrent(std::move(parameters), code);
            if (code || !handle.is_valid()) {
                emit failed(hash, code ? QString::fromStdString(code.message()) : QStringLiteral("无法添加下载任务"));
                continue;
            }
            double initialPercent = 0.0;
            try {
                initialPercent = std::clamp(handle.status().progress_ppm / 10000.0, 0.0, 99.9);
            } catch (const std::exception &) {
            }
            const auto initialStatus = QStringLiteral("正在连接节点");
            auto work = std::make_shared<Work>();
            work->hash = hash;
            work->seedFolder = job.seedFolder;
            work->video = selection.video;
            work->directory = directory;
            work->storageRoot = storage.rootPath();
            work->videoSize = selection.videoSize;
            work->totalSize = selection.size;
            work->handle = handle;
            work->active.start();
            work->maxPercent = initialPercent;
            work->lastActivePercent = initialPercent;
            work->lastEmittedPercent = initialPercent;
            work->lastEmittedAt = 0;
            work->lastStatusText = initialStatus;
            active_.insert(hash, std::move(work));
            emit progress(hash, initialPercent, initialStatus);
        }
    }
    if (quitting_ || closing_) return;
    if (!active_.isEmpty()) {
        if (!timer_.isActive()) timer_.start();
    } else if (queue_.isEmpty()) {
        closeSession();
    }
}

void Downloader::tick() {
    if (!session_ || quitting_ || active_.isEmpty()) return;
    const auto findWork = [this](const lt::torrent_handle &handle) -> std::shared_ptr<Work> {
        for (const auto &work : std::as_const(active_)) {
            if (work->handle == handle) return work;
        }
        return nullptr;
    };

    QList<QPair<QString, QString>> toFail;
    QStringList toFinish;
    QStringList toSettle;
    {
        std::vector<lt::alert *> alerts;
        session_->pop_alerts(&alerts);
        for (const auto *alert : alerts) {
            if (const auto *resume = lt::alert_cast<lt::save_resume_data_alert>(alert)) {
                if (const auto work = findWork(resume->handle)) {
                    const auto bytes = lt::write_resume_data_buf(resume->params);
                    writeFile(stateFile(work->hash, QStringLiteral(".fastresume"), work->seedFolder),
                              {bytes.data(), qsizetype(bytes.size())});
                }
            }
            if (const auto *finished = lt::alert_cast<lt::torrent_finished_alert>(alert)) {
                if (const auto work = findWork(finished->handle); work && !toSettle.contains(work->hash))
                    toSettle.append(work->hash);
            }
            if (const auto *flushed = lt::alert_cast<lt::cache_flushed_alert>(alert)) {
                if (const auto work = findWork(flushed->handle);
                    work && work->finishingAt >= 0 && !toFinish.contains(work->hash)) {
                    toFinish.append(work->hash);
                }
            }
            if (const auto *error = lt::alert_cast<lt::torrent_error_alert>(alert)) {
                if (const auto work = findWork(error->handle)) {
                    const bool listed = std::any_of(toFail.cbegin(), toFail.cend(),
                                                    [&work](const auto &item) { return item.first == work->hash; });
                    if (!listed) toFail.emplaceBack(work->hash, QString::fromStdString(error->error.message()));
                }
            }
        }
    }

    bool changed = false;
    for (const auto &[hash, reason] : std::as_const(toFail)) {
        if (!session_ || quitting_) return;
        if (active_.contains(hash)) {
            failTask(hash, reason);
            changed = true;
        }
    }
    for (const auto &hash : std::as_const(toFinish)) {
        if (!session_ || quitting_) return;
        if (active_.contains(hash)) {
            finishTask(hash);
            changed = true;
        }
    }
    for (const auto &hash : std::as_const(toSettle)) {
        if (!session_ || quitting_) return;
        if (const auto work = active_.value(hash)) settle(*work);
    }

    const auto hashes = active_.keys();
    for (const auto &hash : hashes) {
        if (!session_ || quitting_) return;
        const auto work = active_.value(hash);
        if (!work) continue;
        if (work->finishingAt >= 0) {
            if (work->active.elapsed() - work->finishingAt > 15000) {
                failTask(hash, QStringLiteral("写入视频文件超时，可重试后重新校验"));
                changed = true;
            }
            continue;
        }
        lt::torrent_status status;
        try {
            status = work->handle.status();
        } catch (const std::exception &e) {
            failTask(hash, QString::fromUtf8(e.what()));
            changed = true;
            continue;
        }
        if (status.errc) {
            failTask(hash, QString::fromStdString(status.errc.message()));
            changed = true;
            continue;
        }
        if (status.is_finished) {
            settle(*work);
            continue;
        }
        const auto elapsed = work->active.elapsed();
        if (elapsed - work->lastSaved > 15000) {
            work->lastSaved = elapsed;
            work->handle.save_resume_data(lt::torrent_handle::only_if_modified);
        }
        const double rawPercent = std::clamp(status.progress_ppm / 10000.0, 0.0, 99.9);
        const double percent = std::max(work->maxPercent, rawPercent);
        if (percent > work->lastActivePercent + 0.001 || status.download_payload_rate > 0) {
            work->lastProgressAt = elapsed;
            work->lastActivePercent = percent;
        }
        work->maxPercent = percent;
        if (elapsed - work->lastProgressAt > 10 * 60 * 1000) {
            failTask(hash, QStringLiteral("长时间没有下载进度，可稍后重试"));
            changed = true;
            continue;
        }
        QString statusText;
        if (status.state == lt::torrent_status::checking_files ||
            status.state == lt::torrent_status::checking_resume_data) {
            statusText = QStringLiteral("正在校验文件");
        } else if (status.num_peers == 0 && status.download_payload_rate <= 0) {
            statusText = QStringLiteral("等待可用节点");
        } else if (status.download_payload_rate >= 1024 * 1024) {
            statusText = QStringLiteral("%1 MiB/s").arg(status.download_payload_rate / (1024.0 * 1024.0), 0, 'f', 1);
        } else {
            statusText = QStringLiteral("%1 KiB/s").arg(status.download_payload_rate / 1024);
        }
        const bool updated = (percent != work->lastEmittedPercent) || (statusText != work->lastStatusText);
        if (updated && (statusText != work->lastStatusText ||
                        std::abs(percent - work->lastEmittedPercent) >= 0.05 ||
                        elapsed - work->lastEmittedAt >= 200)) {
            work->lastEmittedPercent = percent;
            work->lastEmittedAt = elapsed;
            work->lastStatusText = statusText;
            emit progress(hash, percent, statusText);
        }
    }
    if (changed || active_.isEmpty()) next();
}

void Downloader::settle(Work &work) {
    if (work.finishingAt >= 0) return;
    work.finishingAt = work.active.elapsed();
    if (work.handle.is_valid()) {
        work.handle.pause();
        work.handle.flush_cache();
    }
    const auto statusText = QStringLiteral("正在完成写入");
    const auto hash = work.hash;
    work.maxPercent = 100.0;
    work.lastActivePercent = 100.0;
    work.lastEmittedPercent = 100.0;
    work.lastEmittedAt = work.finishingAt;
    work.lastStatusText = statusText;
    emit progress(hash, 100.0, statusText);
}

void Downloader::finishTask(const QString &hash) {
    const auto task = active_.take(hash);
    if (!task) return;
    if (session_ && task->handle.is_valid()) session_->remove_torrent(task->handle);
    const auto path = QFileInfo(QDir(task->directory).filePath(task->video)).canonicalFilePath();
    const auto taskRoot = QDir(task->directory).canonicalPath();
    const QFileInfo file(path);
    if (!taskRoot.isEmpty() && path.startsWith(taskRoot + u'/') && file.isFile() && file.size() == task->videoSize) {
        QFile::remove(stateFile(task->hash, QStringLiteral(".fastresume"), task->seedFolder));
        emit completed(task->hash, path);
    } else {
        emit failed(task->hash, QStringLiteral("无法核对完成的视频文件"));
    }
}

void Downloader::failTask(const QString &hash, const QString &reason) {
    const auto task = active_.take(hash);
    if (!task) return;
    if (task->handle.is_valid()) task->handle.pause();
    if (session_ && task->handle.is_valid()) session_->remove_torrent(task->handle);
    emit failed(task->hash, reason);
}

void Downloader::cancel(const QString &hash) {
    queue_.removeIf([&hash](const Job &job) { return job.hash == hash; });
    if (active_.contains(hash)) {
        failTask(hash, QStringLiteral("已取消，可重新下载"));
        next();
    }
}

void Downloader::closeSession() {
    timer_.stop();
    if (!session_) {
        if (!closing_ && !quitting_) emit idle();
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
    timer_.stop();
    queue_.clear();
    if (!active_.isEmpty() && session_) {
        session_->set_alert_notify({});
        QSet<QString> waiting;
        for (const auto &work : std::as_const(active_)) {
            if (!work->handle.is_valid()) continue;
            work->handle.pause();
            if (work->finishingAt < 0) {
                work->handle.save_resume_data(lt::torrent_handle::flush_disk_cache);
                waiting.insert(work->hash);
            }
        }
        QElapsedTimer limit;
        limit.start();
        while (!waiting.isEmpty() && limit.elapsed() < 1500) {
            session_->wait_for_alert(std::chrono::milliseconds(60));
            std::vector<lt::alert *> alerts;
            session_->pop_alerts(&alerts);
            for (const auto *alert : alerts) {
                if (const auto *resume = lt::alert_cast<lt::save_resume_data_alert>(alert)) {
                    for (const auto &work : std::as_const(active_)) {
                        if (work->handle != resume->handle) continue;
                        const auto bytes = lt::write_resume_data_buf(resume->params);
                        writeFile(stateFile(work->hash, QStringLiteral(".fastresume"), work->seedFolder),
                                  {bytes.data(), qsizetype(bytes.size())});
                        waiting.remove(work->hash);
                        break;
                    }
                } else if (const auto *failedResume = lt::alert_cast<lt::save_resume_data_failed_alert>(alert)) {
                    for (const auto &work : std::as_const(active_)) {
                        if (work->handle != failedResume->handle) continue;
                        waiting.remove(work->hash);
                        break;
                    }
                }
            }
        }
        for (const auto &work : std::as_const(active_)) {
            if (work->handle.is_valid()) session_->remove_torrent(work->handle);
        }
    }
    active_.clear();
    closeSession();
}
