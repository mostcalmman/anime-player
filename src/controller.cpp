#include "controller.h"
#include "discovery.h"
#include "featured.h"
#include "player.h"

#include <QApplication>
#include <QDir>
#include <QFileInfo>
#include <QIcon>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMenu>
#include <QPainter>
#include <QPixmap>
#include <QStyle>
#include <algorithm>
#include <cmath>

namespace {
QList<Episode> decodeEpisodes(const QByteArray &data) {
    QList<Episode> result;
    const auto episodes = QJsonDocument::fromJson(data).object().value("data").toArray();
    for (const auto &entry : episodes) {
        const auto fields = entry.toObject();
        const auto number = fields.value("sort").toDouble();
        if (fields.value("type").toInt() != 0 || number <= 0 || std::floor(number) != number) continue;
        const auto title = fields.value("name_cn").toString();
        result.append({fields.value("id").toInt(), int(number), title.isEmpty() ? fields.value("name").toString() : title});
    }
    return result;
}

bool hasPath(const QVariantMap &row) {
    return !row.value("deleted").toBool() && QFileInfo(row.value("path").toString()).isFile();
}
QIcon trayIcon() {
    QPixmap bitmap(64, 64);
    bitmap.fill(Qt::transparent);
    QPainter painter(&bitmap);
    painter.setRenderHint(QPainter::Antialiasing);
    painter.setPen(Qt::NoPen);
    painter.setBrush(QColor(QStringLiteral("#e7a569")));
    painter.drawRoundedRect(QRectF(4, 4, 56, 56), 16, 16);
    painter.setBrush(QColor(QStringLiteral("#242127")));
    painter.drawPolygon(QPolygonF{QPointF(25, 17), QPointF(47, 32), QPointF(25, 47)});
    return QIcon(bitmap);
}
}

Controller::Controller(QString dataDirectory, Player *player, bool schedule, QObject *parent)
    : QObject(parent), directory_(std::move(dataDirectory)), player_(player),
      library_(QDir(directory_).filePath(QStringLiteral("library.sqlite"))),
      downloader_(QDir(directory_).filePath(QStringLiteral("torrents")), QDir(directory_).filePath(QStringLiteral("media"))) {
    const auto discover = QJsonDocument::fromJson(library_.cached(QStringLiteral("discovery:settings"))).object();
    const auto mode = discover.value("mode").toString();
    if (mode == QStringLiteral("schedule")) discoveryMode_ = mode;
    const auto sort = discover.value("sort").toString();
    if (sort == QStringLiteral("score") || sort == QStringLiteral("name")) sortMode_ = sort;
    discoveryFilters_ = discover.value("filters").toObject().toVariantMap();
    const auto shelf = QJsonDocument::fromJson(library_.cached(QStringLiteral("featured:anime"))).object();
    featured_ = shelf.value("items").toArray().toVariantList();
    featuredUpdated_ = QDateTime::fromString(shelf.value("time").toString(), Qt::ISODate);
    if (!featured_.isEmpty()) featuredStatus_ = QStringLiteral("官网近 30 日标记");
    discoveryUpdate_.setSingleShot(true);
    discoveryUpdate_.setInterval(180);
    connect(&discoveryUpdate_, &QTimer::timeout, this, &Controller::arrangeCards);
    scheduler_.setInterval(30 * 60 * 1000);
    connect(&scheduler_, &QTimer::timeout, this, [this] { refresh(); cleanNow(); });
    if (schedule) scheduler_.start();
    watchClock_.start();
    connect(player_, &Player::positionChanged, this, &Controller::updateProgress);
    connect(player_, &Player::playbackEnded, this, [this] { storeWatch(); });
    connect(player_, &Player::mediaPathChanged, this, [this] {
        if (!player_->mediaPath().isEmpty()) return;
        storeWatch();
        trackedPath_.clear();
        coverageKey_.clear();
    });
    connect(player_, &Player::errorChanged, this, [this] {
        if (!player_->error().isEmpty()) setNotice(player_->error());
    });
    connect(&downloader_, &Downloader::progress, this, [this](const QString &hash, int percent, const QString &status) {
        const auto prior = taskStatus_.value(hash);
        if (!prior.isEmpty() && prior.value("percent").toInt() == percent && prior.value("detail") == status) return;
        if (prior.isEmpty()) library_.setTaskState(hash, QStringLiteral("downloading"), status);
        taskStatus_.insert(hash, {{"percent", percent}, {"detail", status}});
        emit libraryChanged();
    });
    connect(&downloader_, &Downloader::failed, this, [this](const QString &hash, const QString &detail) {
        library_.setTaskState(hash, QStringLiteral("failed"), detail);
        taskStatus_.remove(hash);
        notifyLibrary();
    });
    connect(&downloader_, &Downloader::completed, this, [this](const QString &hash, const QString &path) {
        taskStatus_.remove(hash);
        if (!library_.imported(hash, path)) {
            library_.setTaskState(hash, QStringLiteral("failed"), QStringLiteral("无法写入本地片库"));
            notifyLibrary();
            return;
        }
        setNotice(QStringLiteral("新剧集已下载并加入片库"));
        if (tray_.isVisible() && window_ && !window_->isVisible())
            tray_.showMessage(QStringLiteral("Anime Player"), notice_);
        notifyLibrary();
    });
    if (schedule) QTimer::singleShot(500, this, [this] {
        if (quitting_) return;
        for (const auto &item : library_.pending()) {
            const auto task = item.toMap();
            if (task.value("state") == QStringLiteral("queued") || task.value("state") == QStringLiteral("downloading"))
                downloader_.enqueue(task.value("hash").toString());
        }
        cleanNow();
        refresh();
    });
}

void Controller::setWindow(QWindow *window) {
    window_ = window;
    QApplication::setWindowIcon(trayIcon());
    if (!QSystemTrayIcon::isSystemTrayAvailable()) return;
    auto *menu = new QMenu;
    connect(this, &QObject::destroyed, menu, &QObject::deleteLater);
    menu->addAction(QStringLiteral("打开 Anime Player"), this, &Controller::revealWindow);
    menu->addAction(QStringLiteral("立即检查更新"), this, &Controller::refresh);
    menu->addSeparator();
    menu->addAction(QStringLiteral("退出"), this, &Controller::quit);
    tray_.setIcon(trayIcon());
    tray_.setToolTip(QStringLiteral("Anime Player · 本地追番"));
    tray_.setContextMenu(menu);
    connect(&tray_, &QSystemTrayIcon::activated, this, [this](QSystemTrayIcon::ActivationReason reason) {
        if (reason == QSystemTrayIcon::Trigger || reason == QSystemTrayIcon::DoubleClick) revealWindow();
    });
    tray_.show();
}
bool Controller::suspendWindow() {
    if (quitting_ || !tray_.isVisible() || !window_) return false;
    player_->setPaused(true);
    window_->hide();
    return true;
}
void Controller::revealWindow() {
    if (window_) {
        window_->show();
        window_->raise();
        window_->requestActivate();
    }
}
void Controller::quit() {
    if (quitting_) return;
    quitting_ = true;
    storeWatch();
    downloader_.shutdown();
    QCoreApplication::quit();
}
void Controller::setNotice(const QString &value) {
    notice_ = value;
    emit statusChanged();
}
void Controller::notifyLibrary() { emit libraryChanged(); emit detailChanged(); }

QVariantList Controller::follows() const {
    auto rows = library_.following();
    for (auto &value : rows) {
        auto row = value.toMap();
        row.insert("state", sourceStatus_.value(row.value("id").toInt(), QStringLiteral("等待下次检查")));
        value = row;
    }
    return rows;
}
QVariantList Controller::media() const {
    auto rows = library_.media();
    for (auto &value : rows) {
        auto row = value.toMap();
        row.insert("available", hasPath(row));
        value = row;
    }
    return rows;
}
QVariantList Controller::tasks() const {
    auto rows = library_.pending();
    for (auto &value : rows) {
        auto row = value.toMap();
        const auto extra = taskStatus_.value(row.value("hash").toString());
        row.insert("percent", extra.value("percent", 0));
        if (!extra.isEmpty()) row.insert("detail", extra.value("detail"));
        value = row;
    }
    return rows;
}
QVariantList Controller::episodes() const {
    const auto subject = detail_.value("id").toInt();
    auto rows = library_.mediaFor(subject);
    auto queue = library_.pending();
    QVariantList result;
    for (const auto &episode : currentEpisodes_) {
        QVariantMap row{{"number", episode.number}, {"title", episode.title}, {"path", QStringLiteral("")},
                        {"state", QStringLiteral("未下载")}};
        for (const auto &task : queue) {
            const auto fields = task.toMap();
            if (fields.value("subject").toInt() == subject && fields.value("episode").toInt() == episode.number)
                row.insert("state", fields.value("state") == QStringLiteral("failed") ? QStringLiteral("下载中断") : QStringLiteral("等待下载或下载中"));
        }
        for (const auto &media : rows) {
            const auto fields = media.toMap();
            if (fields.value("episode").toInt() != episode.number) continue;
            if (hasPath(fields)) row.insert("path", fields.value("path"));
            row.insert("state", hasPath(fields) ? (fields.value("watched").toBool() ? QStringLiteral("已看") : QStringLiteral("可播放"))
                                                   : fields.value("deleted").toBool() ? QStringLiteral("已清理") : QStringLiteral("文件缺失"));
            break;
        }
        result.append(row);
    }
    return result;
}
bool Controller::isFollowing() const {
    const auto subject = detail_.value("id").toInt();
    const auto all = library_.following();
    return std::any_of(all.cbegin(), all.cend(), [subject](const QVariant &row) { return row.toMap().value("id").toInt() == subject; });
}
bool Controller::cleanupEnabled() const { return library_.options().value("enabled").toBool(); }
int Controller::keepDays() const { return library_.options().value("days", 7).toInt(); }

void Controller::showCalendar() {
    requestCards(QStringLiteral("calendar"), true);
    refreshFeatured();
}
void Controller::refreshFeatured() {
    const auto now = QDateTime::currentDateTimeUtc();
    if (featuredLoading_ || (featuredUpdated_.isValid() && featuredUpdated_.secsTo(now) >= 0 &&
                              featuredUpdated_.secsTo(now) < 30 * 60)) return;
    if (featuredLastAttempt_.isValid() && featuredLastAttempt_.secsTo(now) >= 0 &&
        featuredLastAttempt_.secsTo(now) < 60) return;
    featuredLastAttempt_ = now;
    featuredLoading_ = true;
    if (featured_.isEmpty()) featuredStatus_ = QStringLiteral("正在读取官网");
    emit featuredChanged();
    catalog_.featured([this](QByteArray html, const QString &error) {
        featuredLoading_ = false;
        const auto cards = error.isEmpty() ? parseFeaturedAnime(html) : QVariantList{};
        if (cards.isEmpty()) {
            featuredStatus_ = featured_.isEmpty() ? QStringLiteral("暂时无法读取官网榜单")
                                                 : QStringLiteral("官网暂不可用 · 显示上次保存");
        } else {
            featured_ = cards;
            featuredUpdated_ = QDateTime::currentDateTimeUtc();
            featuredStatus_ = QStringLiteral("官网近 30 日标记");
            const QJsonObject cache{{"time", featuredUpdated_.toString(Qt::ISODate)},
                                    {"items", QJsonArray::fromVariantList(featured_)}};
            library_.cache(QStringLiteral("featured:anime"), QJsonDocument(cache).toJson(QJsonDocument::Compact));
        }
        emit featuredChanged();
    });
}
void Controller::search(const QString &keyword) {
    const auto input = keyword.trimmed().left(120);
    if (input.isEmpty()) { showCalendar(); return; }
    requestCards(QStringLiteral("search:") + input, false, input);
}
void Controller::requestCards(const QString &key, bool calendar, const QString &keyword) {
    const auto request = ++cardRequest_;
    calendarMode_ = calendar;
    loading_ = true;
    const auto cached = library_.cached(key);
    rawCards_ = decodeDiscoveryCards(cached, calendar);
    arrangeCards();
    prepareMetadata();
    emit statusChanged();
    auto callback = [this, key, request, calendar](QByteArray bytes, QString problem) {
        if (problem.isEmpty() && QJsonDocument::fromJson(bytes).isNull()) problem = QStringLiteral("数据格式无法识别");
        if (problem.isEmpty()) library_.cache(key, bytes);
        if (request != cardRequest_) return;
        loading_ = false;
        if (problem.isEmpty()) {
            rawCards_ = decodeDiscoveryCards(bytes, calendar);
            setNotice(rawCards_.isEmpty() ? QStringLiteral("这次没有找到结果") : QString());
        } else {
            const auto stored = library_.cached(key);
            rawCards_ = decodeDiscoveryCards(stored, calendar);
            setNotice(stored.isEmpty() ? QStringLiteral("番剧接口当前不可用 · ") + problem
                                       : QStringLiteral("正在显示上次保存的番剧列表"));
        }
        arrangeCards();
        prepareMetadata();
    };
    if (calendar) catalog_.calendar(std::move(callback));
    else catalog_.search(keyword, std::move(callback));
}

void Controller::arrangeCards() {
    auto rows = rawCards_;
    for (auto &value : rows) {
        auto row = value.toMap();
        const auto id = row.value("id").toInt();
        if (const auto found = metadata_.constFind(id); found != metadata_.cend()) {
            for (const auto &key : {QStringLiteral("format"), QStringLiteral("platform"), QStringLiteral("regions")})
                if (found->contains(key)) row.insert(key, found->value(key));
            value = row;
        }
    }
    filterError_.clear();
    auto arranged = arrangeDiscovery(std::move(rows), calendarMode_ ? discoveryMode_ : QStringLiteral("grid"),
                                     sortMode_, discoveryFilters_, &filterError_, QDate::currentDate());
    const bool changed = cards_ != arranged;
    if (changed) cards_ = std::move(arranged);
    emit discoveryChanged();
    if (changed || cards_.isEmpty()) emit catalogChanged();
}

void Controller::saveDiscoveryOptions() {
    const QJsonObject options{{"mode", discoveryMode_}, {"sort", sortMode_},
                              {"filters", QJsonObject::fromVariantMap(discoveryFilters_)}};
    library_.cache(QStringLiteral("discovery:settings"), QJsonDocument(options).toJson(QJsonDocument::Compact));
}

void Controller::setDiscoveryMode(const QString &mode) {
    if ((mode != QStringLiteral("grid") && mode != QStringLiteral("schedule")) || mode == discoveryMode_) return;
    discoveryMode_ = mode;
    saveDiscoveryOptions();
    arrangeCards();
}

void Controller::setSortMode(const QString &mode) {
    if ((mode != QStringLiteral("popularity") && mode != QStringLiteral("score") && mode != QStringLiteral("name"))
        || mode == sortMode_) return;
    sortMode_ = mode;
    saveDiscoveryOptions();
    arrangeCards();
}

void Controller::setDiscoveryFilters(const QVariantMap &filters) {
    QVariantMap accepted;
    for (const auto &key : {"tv", "movie", "ova", "japanese", "chinese"})
        accepted.insert(key, qBound(0, filters.value(key).toInt(), 2));
    accepted.insert("patternMode", qBound(0, filters.value("patternMode").toInt(), 4));
    accepted.insert("pattern", filters.value("pattern").toString().left(128));
    if (accepted == discoveryFilters_) return;
    discoveryFilters_ = std::move(accepted);
    saveDiscoveryOptions();
    arrangeCards();
    prepareMetadata();
}

void Controller::prepareMetadata() {
    metadataQueue_.clear();
    if (usesDiscoveryMetadata(discoveryFilters_)) {
        const auto now = QDateTime::currentDateTimeUtc();
        const bool formatActive = discoveryFilters_.value("tv").toInt() ||
                                  discoveryFilters_.value("movie").toInt() || discoveryFilters_.value("ova").toInt();
        const bool regionActive = discoveryFilters_.value("japanese").toInt() || discoveryFilters_.value("chinese").toInt();
        for (const auto &row : rawCards_) {
            const auto card = row.toMap();
            const auto subject = card.value("id").toInt();
            if (subject <= 0 || metadata_.contains(subject) || metadataRequested_.contains(subject) ||
                metadataRetryAfter_.value(subject) > now) continue;
            if ((!formatActive || card.contains("format")) && (!regionActive || card.contains("regions"))) continue;
            const auto key = QStringLiteral("subject:") + QString::number(subject);
            const auto existing = QJsonDocument::fromJson(library_.cached(key)).object();
            if (existing.value("id").toInt() == subject) {
                metadata_.insert(subject, discoveryMetadata(existing));
                discoveryUpdate_.start();
            } else {
                metadataQueue_.enqueue(subject);
            }
        }
        fetchMoreMetadata();
    }
    emit discoveryChanged();
}

void Controller::fetchMoreMetadata() {
    while (!quitting_ && pendingMetadata_ < 3 && !metadataQueue_.isEmpty()) {
        const auto subject = metadataQueue_.dequeue();
        if (metadataRequested_.contains(subject)) continue;
        ++pendingMetadata_;
        metadataRequested_.insert(subject);
        catalog_.subject(subject, [this, subject](QByteArray bytes, const QString &error) {
            if (quitting_) return;
            --pendingMetadata_;
            metadataRequested_.remove(subject);
            const auto fields = QJsonDocument::fromJson(bytes).object();
            if (error.isEmpty() && fields.value("id").toInt() == subject) {
                library_.cache(QStringLiteral("subject:") + QString::number(subject), bytes);
                metadata_.insert(subject, discoveryMetadata(fields));
                discoveryUpdate_.start();
                QTimer::singleShot(300, this, &Controller::fetchMoreMetadata);
            } else {
                metadataRetryAfter_[subject] = QDateTime::currentDateTimeUtc().addSecs(60);
                QTimer::singleShot(1500, this, &Controller::fetchMoreMetadata);
            }
            emit discoveryChanged();
        });
    }
}

void Controller::openSubject(const QVariantMap &card) {
    const auto subject = card.value("id").toInt();
    if (subject <= 0) return;
    detail_ = card;
    currentEpisodes_.clear();
    const auto key = QStringLiteral("subject:") + QString::number(subject);
    const auto cached = QJsonDocument::fromJson(library_.cached(key)).object();
    if (cached.value("id").toInt() == subject) detail_ = subjectCard(cached);
    emit detailChanged();
    catalog_.subject(subject, [this, subject, key](QByteArray bytes, const QString &problem) {
        if (!problem.isEmpty()) return;
        const auto fields = QJsonDocument::fromJson(bytes).object();
        if (fields.value("id").toInt() != subject) return;
        library_.cache(key, bytes);
        if (detail_.value("id").toInt() == subject) {
            detail_ = subjectCard(fields);
            emit detailChanged();
        }
    });
    updateEpisodes(subject, [this, subject](EpisodeList listed, const QString &problem) {
        if (detail_.value("id").toInt() != subject) return;
        currentEpisodes_ = std::move(listed);
        if (!problem.isEmpty() && currentEpisodes_.isEmpty()) setNotice(QStringLiteral("暂时无法获取分集"));
        emit detailChanged();
    });
}
void Controller::updateEpisodes(int subject, std::function<void(EpisodeList, QString)> callback) {
    const auto key = QStringLiteral("episodes:") + QString::number(subject);
    catalog_.episodes(subject, [this, key, callback = std::move(callback)](QByteArray bytes, QString problem) {
        if (problem.isEmpty() && QJsonDocument::fromJson(bytes).isObject()) library_.cache(key, bytes);
        else {
            if (problem.isEmpty()) problem = QStringLiteral("无法识别分集数据");
            bytes = library_.cached(key);
        }
        callback(decodeEpisodes(bytes), problem);
    });
}
void Controller::toggleFollow() {
    if (detail_.value("id").toInt() <= 0) return;
    const bool enable = !isFollowing();
    if (!library_.setFollowing(detail_, enable)) { setNotice(QStringLiteral("无法保存订阅")); return; }
    if (enable) queueSource(detail_);
    notifyLibrary();
}
void Controller::refresh() {
    for (const auto &row : library_.following()) queueSource(row.toMap());
}
void Controller::queueSource(const QVariantMap &card) {
    const auto id = card.value("id").toInt();
    if (quitting_ || id <= 0 || scheduled_.contains(id)) return;
    scheduled_.insert(id);
    polls_.enqueue(card);
    pollNext();
}
void Controller::pollNext() {
    if (quitting_ || polling_ || polls_.isEmpty()) return;
    const auto card = polls_.dequeue();
    const auto id = card.value("id").toInt();
    polling_ = true;
    sourceStatus_[id] = QStringLiteral("正在查找新集");
    emit libraryChanged();
    updateEpisodes(id, [this, id, card](EpisodeList known, QString problem) {
        if (quitting_) return;
        if (!problem.isEmpty() && known.isEmpty()) {
            sourceStatus_[id] = QStringLiteral("分集资料暂不可用");
            scheduled_.remove(id);
            polling_ = false;
            notifyLibrary();
            pollNext();
            return;
        }
        catalog_.feed(id, [this, id, card, known = std::move(known)](QByteArray xml, QString error) {
            if (quitting_) return;
            QList<Release> releases;
            if (error.isEmpty()) releases = readFeed(xml, id, &error);
            if (error.isEmpty()) {
                const auto follows = library_.following();
                if (std::any_of(follows.cbegin(), follows.cend(), [id](const QVariant &entry){ return entry.toMap().value("id").toInt() == id; }))
                    evaluate(card, known, releases, 0);
            } else sourceStatus_[id] = QStringLiteral("种子源暂不可用");
            scheduled_.remove(id);
            polling_ = false;
            notifyLibrary();
            QTimer::singleShot(350, this, &Controller::pollNext);
        });
    });
}
void Controller::evaluate(const QVariantMap &card, const EpisodeList &known, const QList<Release> &releases, int explicitEpisode) {
    const int subject = card.value("id").toInt();
    const auto key = QStringLiteral("subscription-floor:") + QString::number(subject);
    int floor = library_.cached(key).toInt();
    QList<int> matches;
    for (const auto &episode : known) {
        if (explicitEpisode > 0 && episode.number != explicitEpisode) continue;
        if (bestRelease(releases, episode.number)) matches.append(episode.number);
    }
    if (matches.isEmpty()) {
        sourceStatus_[subject] = QStringLiteral("暂无合适的中文字幕资源");
        if (explicitEpisode > 0) setNotice(sourceStatus_[subject]);
        return;
    }
    std::sort(matches.begin(), matches.end());
    if (explicitEpisode == 0 && floor == 0) {
        floor = matches.last();
        library_.cache(key, QByteArray::number(floor));
    }
    sourceStatus_[subject] = QStringLiteral("已检查 · 暂无待下载新集");
    for (const int number : matches) {
        if ((explicitEpisode == 0 && number < floor) || library_.hasEpisode(subject, number)) continue;
        if (const auto selected = bestRelease(releases, number)) addCandidate(card, *selected, explicitEpisode > 0);
    }
}
void Controller::addCandidate(const QVariantMap &card, const Release &release, bool requested) {
    const auto key = QStringLiteral("%1:%2").arg(release.subject).arg(release.episode);
    if (fetching_.contains(key)) return;
    fetching_.insert(key);
    sourceStatus_[release.subject] = QStringLiteral("已找到第 %1 集，正在检查种子").arg(release.episode);
    catalog_.torrent(release.url, [this, key, card, release, requested](QByteArray seed, QString problem) {
        fetching_.remove(key);
        if (quitting_) return;
        if (!requested) {
            const auto followed = library_.following();
            if (std::none_of(followed.cbegin(), followed.cend(), [&release](const QVariant &row) {
                return row.toMap().value("id").toInt() == release.subject;
            })) return;
        }
        auto hash = problem.isEmpty() ? Downloader::inspect(seed, &problem) : QString();
        if (!hash.isEmpty() && !library_.hasHash(hash) && !library_.hasEpisode(release.subject, release.episode)) {
            if (!downloader_.saveSeed(hash, seed) ||
                !library_.putTask(release.subject, release.episode, card.value("title").toString(), hash))
                problem = QStringLiteral("无法保存下载任务");
            else {
                sourceStatus_[release.subject] = QStringLiteral("第 %1 集已加入下载队列").arg(release.episode);
                downloader_.enqueue(hash);
            }
        }
        if (!problem.isEmpty()) sourceStatus_[release.subject] = problem;
        notifyLibrary();
    });
}
void Controller::retry(const QString &hash) {
    const auto pending = library_.pending();
    for (const auto &item : pending) {
        const auto row = item.toMap();
        if (row.value("hash") == hash && row.value("state") == QStringLiteral("failed")) {
            library_.setTaskState(hash, QStringLiteral("queued"));
            downloader_.enqueue(hash);
            notifyLibrary();
            break;
        }
    }
}
void Controller::cancel(const QString &hash) {
    downloader_.cancel(hash);
    library_.setTaskState(hash, QStringLiteral("failed"), QStringLiteral("已取消，可重新下载"));
    taskStatus_.remove(hash);
    notifyLibrary();
}
void Controller::redownload(int number) {
    const auto subject = detail_.value("id").toInt();
    if (subject <= 0 || number <= 0) return;
    const auto card = detail_;
    const auto known = currentEpisodes_;
    catalog_.feed(subject, [this, subject, known, number, card](QByteArray xml, QString problem) {
        if (problem.isEmpty()) {
            const auto releases = readFeed(xml, subject, &problem);
            if (problem.isEmpty() && bestRelease(releases, number)) {
                library_.redownload(subject, number);
                evaluate(card, known, releases, number);
                notifyLibrary();
                return;
            }
        }
        setNotice(QStringLiteral("暂时找不到可重新下载的同集资源"));
    });
}

void Controller::openLocal(const QUrl &url) {
    if (url.isLocalFile()) playPath(url.toLocalFile());
}
void Controller::playPath(const QString &path) {
    const QFileInfo file(path);
    if (!file.isFile() || !isVideo(path)) { setNotice(QStringLiteral("找不到支持的视频文件")); return; }
    storeWatch();
    auto row = library_.mediaByPath(path);
    if (row.isEmpty()) {
        if (!library_.addExternal(path)) { setNotice(QStringLiteral("无法记录本地文件")); return; }
        row = library_.mediaByPath(path);
    }
    trackedPath_ = file.canonicalFilePath();
    coverageKey_ = QStringLiteral("watch:%1:%2:%3").arg(trackedPath_).arg(file.size()).arg(file.lastModified().toMSecsSinceEpoch());
    lastPosition_ = -1;
    lastSavedPosition_ = -1;
    watchedIntervals_.clear();
    const auto coverage = QJsonDocument::fromJson(library_.cached(coverageKey_)).array();
    for (const auto &item : coverage) {
        const auto range = item.toArray();
        if (range.size() != 2) continue;
        const double first = range.at(0).toDouble(-1);
        const double last = range.at(1).toDouble(-1);
        if (first >= 0 && last > first) watchedIntervals_.append({first, last});
    }
    double resume = row.value("position").toDouble();
    if (row.value("watched").toBool()) resume = 0;
    if (!player_->open(QUrl::fromLocalFile(trackedPath_), resume)) {
        trackedPath_.clear();
        coverageKey_.clear();
    }
    notifyLibrary();
}
void Controller::updateProgress() {
    const auto position = player_->position();
    const auto gap = watchClock_.restart();
    if (trackedPath_.isEmpty() || player_->mediaPath() != trackedPath_ || player_->duration() <= 0) return;
    if (lastPosition_ < 0) lastPosition_ = position;
    const auto delta = position - lastPosition_;
    if (delta > 0 && delta <= qMax(1.5, gap / 1000.0 * player_->speed() + 0.75) && !player_->paused()) {
        QPair<double, double> interval{lastPosition_, position};
        auto it = watchedIntervals_.begin();
        while (it != watchedIntervals_.end() && it->second < interval.first) ++it;
        while (it != watchedIntervals_.end() && it->first <= interval.second) {
            interval.first = qMin(interval.first, it->first);
            interval.second = qMax(interval.second, it->second);
            it = watchedIntervals_.erase(it);
        }
        watchedIntervals_.insert(it, interval);
        double covered = 0;
        for (const auto &part : watchedIntervals_) covered += part.second - part.first;
        if (covered >= player_->duration() * 0.90) {
            const auto row = library_.mediaByPath(trackedPath_);
            if (!row.value("watched").toBool()) markWatched(trackedPath_, true);
        }
    }
    lastPosition_ = position;
    if (lastSavedPosition_ < 0 || std::abs(position - lastSavedPosition_) >= 5) storeWatch();
}
void Controller::storeWatch() {
    if (trackedPath_.isEmpty() || lastPosition_ < 0) return;
    library_.setProgress(trackedPath_, lastPosition_);
    lastSavedPosition_ = lastPosition_;
    QJsonArray coverage;
    for (const auto &range : watchedIntervals_) coverage.append(QJsonArray{range.first, range.second});
    library_.cache(coverageKey_, QJsonDocument(coverage).toJson(QJsonDocument::Compact));
}
void Controller::markWatched(const QString &path, bool watched) {
    if (!library_.setWatched(path, watched)) return;
    if (!watched && QFileInfo(path).canonicalFilePath() == trackedPath_) {
        watchedIntervals_.clear();
        storeWatch();
    }
    notifyLibrary();
}
void Controller::keepEpisode(const QString &path, bool keep) {
    if (library_.setKeep(path, keep)) notifyLibrary();
}
void Controller::setCleanup(bool enabled, int days) {
    if (!library_.setOptions(enabled, days)) setNotice(QStringLiteral("无法保存清理选项"));
    emit libraryChanged();
}
void Controller::cleanNow() {
    if (!cleanupEnabled()) return;
    const auto count = library_.cleanup(downloader_.root(), keepDays(), player_->mediaPath());
    if (count > 0) {
        setNotice(QStringLiteral("%1 个已看文件已移入回收站").arg(count));
        notifyLibrary();
    }
}
