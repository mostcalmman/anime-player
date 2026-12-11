#include "controller.h"
#include "covercache.h"
#include "discovery.h"
#include "featured.h"
#include "player.h"

#include <QApplication>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QIcon>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMenu>
#include <QPainter>
#include <QPixmap>
#include <QRegularExpression>
#include <QStyle>
#include <QTemporaryFile>
#include <algorithm>
#include <cmath>
#include <limits>

namespace {
constexpr qint64 kDiscoveryCacheTtlSecs = 15 * 60;
constexpr qint64 kDetailCacheTtlSecs = 30 * 60;

QString feedCacheKey(int subject, int episode = 0) {
    return episode > 0
        ? QStringLiteral("feed:%1:%2").arg(subject).arg(episode)
        : QStringLiteral("feed:%1").arg(subject);
}

QString seriesDirectoryName(QString title, int subject) {
    static const QRegularExpression invalid(QStringLiteral(R"([\x00-\x1f\\/:*?"<>|])"));
    static const QRegularExpression reserved(QStringLiteral(R"(^(?:CON|PRN|AUX|NUL|COM[0-9¹²³]|LPT[0-9¹²³])(?:\.|$))"),
                                             QRegularExpression::CaseInsensitiveOption);
    title.replace(invalid, QStringLiteral("_"));
    title = title.simplified().left(80);
    if (!title.isEmpty() && title.back().isHighSurrogate()) title.chop(1);
    while (title.endsWith(u' ') || title.endsWith(u'.')) title.chop(1);
    if (title.isEmpty()) title = QStringLiteral("番剧");
    if (reserved.match(title).hasMatch()) title.prepend(u'_');
    return QStringLiteral("%1 [%2]").arg(title).arg(subject);
}

QList<Episode> decodeEpisodes(const QByteArray &data) {
    QList<Episode> result;
    const auto episodes = QJsonDocument::fromJson(data).object().value("data").toArray();
    QSet<int> seen;
    for (const auto &entry : episodes) {
        const auto fields = entry.toObject();
        const auto number = fields.value("sort").toDouble();
        if (fields.value("type").toInt() != 0 || number <= 0 || number > std::numeric_limits<int>::max() ||
            std::floor(number) != number || seen.contains(int(number))) continue;
        seen.insert(int(number));
        const auto title = fields.value("name_cn").toString();
        result.append({fields.value("id").toInt(), int(number), title.isEmpty() ? fields.value("name").toString() : title,
                       QDate::fromString(fields.value("airdate").toString(), Qt::ISODate)});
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
    discoveryFilters_ = normalizedDiscoveryFilters(discover.value("filters").toObject().toVariantMap());
    const auto shelf = QJsonDocument::fromJson(library_.cached(QStringLiteral("featured:anime"))).object();
    featured_ = shelf.value("items").toArray().toVariantList();
    featuredUpdated_ = QDateTime::fromString(shelf.value("time").toString(), Qt::ISODate);
    if (!featured_.isEmpty()) featuredStatus_ = QStringLiteral("根据最近 30 日标记");
    discoveryUpdate_.setSingleShot(true);
    discoveryUpdate_.setInterval(180);
    connect(&discoveryUpdate_, &QTimer::timeout, this, &Controller::arrangeCards);
    scheduler_.setInterval(30 * 60 * 1000);
    connect(&scheduler_, &QTimer::timeout, this, [this] {
        refresh();
        if (calendarMode_) showCalendar(false);
        cleanNow();
        if (cacheCleanupEnabled()) cleanCache(cacheKeepDays());
    });
    cacheStatsTimer_.setInterval(15000);
    connect(&cacheStatsTimer_, &QTimer::timeout, this, &Controller::storageChanged);
    if (schedule) {
        scheduler_.start();
        cacheStatsTimer_.start();
    }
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
    connect(&downloader_, &Downloader::progress, this, [this](const QString &hash, double percent, const QString &status) {
        const auto prior = taskStatus_.value(hash);
        if (!prior.isEmpty() && std::abs(prior.value("percent").toDouble() - percent) < 0.01 &&
            prior.value("detail").toString() == status) return;
        if (prior.isEmpty()) library_.setTaskState(hash, QStringLiteral("downloading"), status);
        taskStatus_.insert(hash, {{"percent", percent}, {"detail", status}});
        emit tasksChanged();
    });
    connect(&downloader_, &Downloader::failed, this, [this](const QString &hash, const QString &detail) {
        library_.setTaskState(hash, QStringLiteral("failed"), detail);
        taskStatus_.remove(hash);
        notifyLibrary();
    });
    connect(&downloader_, &Downloader::completed, this, [this](const QString &hash, const QString &path) {
        taskStatus_.remove(hash);
        const auto task = library_.taskByHash(hash);
        if (!library_.imported(hash, path)) {
            library_.setTaskState(hash, QStringLiteral("failed"), QStringLiteral("无法写入本地片库"));
            notifyLibrary();
            return;
        }
        if (!keepTorrents()) downloader_.removeSeed(hash, task.value("seed_folder").toString());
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
                enqueueTask(task);
        }
        cleanNow();
        if (cacheCleanupEnabled()) cleanCache(cacheKeepDays());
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
bool Controller::canSuspendWindow() const {
    return !quitting_ && tray_.isVisible() && window_;
}
bool Controller::suspendWindow() {
    if (!canSuspendWindow()) return false;
    player_->setPaused(true);
    window_->hide();
    return true;
}
void Controller::revealWindow() {
    if (window_) {
        window_->show();
        window_->raise();
        window_->requestActivate();
        emit windowRevealed();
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
void Controller::notifyLibrary() {
    emit libraryChanged();
    emit tasksChanged();
    emit detailChanged();
}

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
        row.insert("percent", extra.value("percent", 0.0).toDouble());
        if (!extra.isEmpty()) row.insert("detail", extra.value("detail"));
        value = row;
    }
    return rows;
}
QVariantList Controller::reservations() const {
    return library_.allReservations();
}
QVariantList Controller::episodes() const {
    const auto subject = detail_.value("id").toInt();
    if (subject <= 0) return {};
    QHash<int, QVariantMap> files;
    for (const auto &entry : library_.mediaFor(subject)) {
        const auto file = entry.toMap();
        const auto number = file.value("episode").toInt();
        if (!files.contains(number) || (!hasPath(files.value(number)) && hasPath(file))) files.insert(number, file);
    }
    QHash<int, QVariantMap> tasks;
    for (const auto &entry : library_.pendingFor(subject)) {
        const auto task = entry.toMap();
        tasks.insert(task.value("episode").toInt(), task);
    }
    QSet<int> reserved;
    for (const auto &entry : library_.reservations(subject)) reserved.insert(entry.toMap().value("episode").toInt());

    QVariantList result;
    const auto today = QDate::currentDate();
    for (const auto &episode : listedEpisodes()) {
        const auto number = episode.number;
        const SourceKey key{subject, number};
        const auto file = files.value(number);
        const auto task = tasks.value(number);
        const auto exact = currentExactSources_.constFind(number);
        QString action;
        QString state;
        QString path;
        if (hasPath(file)) {
            action = QStringLiteral("play");
            state = file.value("watched").toBool() ? QStringLiteral("已看") : QStringLiteral("可播放");
            path = file.value("path").toString();
        } else if (!task.isEmpty()) {
            const bool failed = task.value("state").toString() == QStringLiteral("failed");
            action = failed ? QStringLiteral("retry") : QStringLiteral("pending");
            state = failed ? QStringLiteral("下载中断") : QStringLiteral("等待下载或下载中");
        } else if (fetching_.contains(key)) {
            action = QStringLiteral("pending");
            state = QStringLiteral("正在检查种子");
        } else if (reserved.contains(number)) {
            action = QStringLiteral("reserved");
            if (episode.airDate.isValid() && episode.airDate > today)
                state = episode.airDate.toString(QStringLiteral("yyyy-MM-dd")) + QStringLiteral(" 更新");
            else if (episode.airDate.isValid() && episode.airDate <= today)
                state = QStringLiteral("已预约 · 等待中文字幕资源");
            else
                state = QStringLiteral("已预约");
        } else if (detailRelease(number)) {
            action = QStringLiteral("download");
            if (file.value("deleted").toBool()) state = QStringLiteral("已清理 · 可重新下载");
            else if (!file.isEmpty()) state = QStringLiteral("文件缺失 · 可重新下载");
            else state = QStringLiteral("有中文字幕资源");
        } else if (checkingDetailSource_ || (currentSource_.truncated && exact == currentExactSources_.cend() &&
                   episode.id > 0 && (!episode.airDate.isValid() || episode.airDate <= today))) {
            action = QStringLiteral("checking");
            state = QStringLiteral("正在检查资源");
        } else if (!currentSource_.error.isEmpty() || (exact != currentExactSources_.cend() && !exact->error.isEmpty())) {
            action = QStringLiteral("unavailable");
            state = QStringLiteral("种子源暂不可用");
        } else {
            action = QStringLiteral("reserve");
            if (episode.airDate.isValid() && episode.airDate > today)
                state = episode.airDate.toString(QStringLiteral("yyyy-MM-dd")) + QStringLiteral(" 更新");
            else if (episode.airDate.isValid() && episode.airDate <= today)
                state = QStringLiteral("已更新，但当前暂无中文字幕资源");
            else
                state = QString();
        }
        if (const auto error = episodeErrors_.constFind(key); error != episodeErrors_.cend()) state = *error;
        result.append(QVariantMap{{"number", number}, {"title", episode.title}, {"path", path},
                                  {"state", state}, {"action", action},
                                  {"airDate", episode.airDate.isValid() ? episode.airDate.toString(Qt::ISODate) : QString()}});
    }
    return result;
}
bool Controller::isFollowing() const {
    return library_.isFollowing(detail_.value("id").toInt());
}
bool Controller::cleanupEnabled() const { return library_.options().value("enabled").toBool(); }
int Controller::keepDays() const { return library_.options().value("days", 7).toInt(); }
QString Controller::mediaDirectory() const {
    const auto configured = library_.storageOptions().value("media_directory").toString();
    return configured.isEmpty() ? downloader_.root() : configured;
}
bool Controller::cacheCleanupEnabled() const { return library_.storageOptions().value("cache_enabled", true).toBool(); }
int Controller::cacheKeepDays() const { return library_.storageOptions().value("cache_days", 7).toInt(); }
bool Controller::keepTorrents() const { return library_.storageOptions().value("keep_torrents", false).toBool(); }

qint64 Controller::cacheBytes() const {
    const auto cache = QDir(directory_).filePath(QStringLiteral("cache"));
    qint64 result = library_.cacheBytes();
    if (QFileInfo(cache).isSymLink()) return result;
    QDirIterator files(cache, QDir::Files | QDir::NoSymLinks | QDir::Hidden, QDirIterator::Subdirectories);
    while (files.hasNext()) result += files.nextFileInfo().size();
    return result;
}

void Controller::setMediaDirectory(const QUrl &url) {
    const QFileInfo chosen(url.toLocalFile());
    const auto path = chosen.canonicalFilePath();
    const auto cache = QDir(directory_).filePath(QStringLiteral("cache"));
    const auto cacheRelative = QDir(cache).relativeFilePath(path);
    const bool insideCache = cacheRelative != QStringLiteral("..") &&
        !cacheRelative.startsWith(QStringLiteral("../")) && !QDir::isAbsolutePath(cacheRelative);
    QTemporaryFile probe(QDir(path).filePath(QStringLiteral(".animeplayer-write-XXXXXX")));
    if (!url.isLocalFile() || !chosen.isDir() || path.isEmpty() || insideCache ||
        !probe.open() || !library_.setMediaDirectory(path)) {
        setNotice(QStringLiteral("无法使用所选的视频目录"));
        return;
    }
    emit storageChanged();
}

void Controller::resetMediaDirectory() {
    if (!library_.setMediaDirectory({})) setNotice(QStringLiteral("无法恢复默认视频目录"));
    emit storageChanged();
}

void Controller::setCacheCleanup(bool enabled, int days) {
    if (!library_.setCacheOptions(enabled, days)) setNotice(QStringLiteral("无法保存缓存清理选项"));
    emit storageChanged();
}

void Controller::setKeepTorrents(bool keep) {
    if (!library_.setKeepTorrents(keep)) setNotice(QStringLiteral("无法保存种子保留选项"));
    emit storageChanged();
}

void Controller::cleanCache() {
    cleanCache(0);
    setNotice(QStringLiteral("已清理应用缓存"));
}

void Controller::cleanCache(int days) {
    library_.cleanCache(days);
    if (coverCache_) coverCache_->prune(days);
    const auto cache = QDir(directory_).filePath(QStringLiteral("cache"));
    const auto covers = QDir(cache).filePath(QStringLiteral("covers"));
    const auto cutoff = QDateTime::currentDateTimeUtc().addDays(-days);
    if (!QFileInfo(cache).isSymLink()) {
        QDirIterator files(cache, QDir::Files | QDir::NoSymLinks | QDir::Hidden, QDirIterator::Subdirectories);
        while (files.hasNext()) {
            const auto info = files.nextFileInfo();
            if (info.absolutePath() == covers) continue;
            if (days == 0 || info.lastModified() <= cutoff) QFile::remove(info.absoluteFilePath());
        }
    }
    emit storageChanged();
}

void Controller::enqueueTask(const QVariantMap &task) {
    downloader_.enqueue(task.value("hash").toString(), task.value("destination").toString(), task.value("seed_folder").toString());
}

void Controller::showCalendar(bool manual) {
    requestCards(QStringLiteral("calendar"), true, {}, manual);
    refreshFeatured(manual);
}
void Controller::refreshFeatured(bool manual) {
    const auto now = QDateTime::currentDateTimeUtc();
    if (featuredLoading_) return;
    if (!manual) {
        if (!featured_.isEmpty() && featuredUpdated_.isValid() && featuredUpdated_.secsTo(now) >= 0 &&
            featuredUpdated_.secsTo(now) < kDetailCacheTtlSecs) return;
        if (featuredLastAttempt_.isValid() && featuredLastAttempt_.secsTo(now) >= 0 &&
            featuredLastAttempt_.secsTo(now) < 60) return;
    }
    featuredLastAttempt_ = now;
    featuredLoading_ = true;
    if (featured_.isEmpty()) featuredStatus_ = QStringLiteral("正在读取官网");
    emit featuredChanged();
    catalog_.featured([this, manual](QByteArray html, const QString &error) {
        featuredLoading_ = false;
        const auto cards = error.isEmpty() ? parseFeaturedAnime(html) : QVariantList{};
        if (cards.isEmpty()) {
            if (featured_.isEmpty())
                featuredStatus_ = QStringLiteral("暂时无法读取官网榜单");
            else if (manual)
                featuredStatus_ = QStringLiteral("无法访问 Bangumi，已使用缓存");
            else
                featuredStatus_ = QStringLiteral("根据最近 30 日标记");
        } else {
            featured_ = cards;
            featuredUpdated_ = QDateTime::currentDateTimeUtc();
            featuredStatus_ = QStringLiteral("根据最近 30 日标记");
            const QJsonObject cache{{"time", featuredUpdated_.toString(Qt::ISODate)},
                                    {"items", QJsonArray::fromVariantList(featured_)}};
            library_.cache(QStringLiteral("featured:anime"), QJsonDocument(cache).toJson(QJsonDocument::Compact));
            prepareMetadata();
        }
        emit featuredChanged();
    });
}
void Controller::search(const QString &keyword) {
    const auto input = keyword.trimmed().left(120);
    if (input.isEmpty()) { showCalendar(false); return; }
    requestCards(QStringLiteral("search:") + input, false, input, true);
}
void Controller::requestCards(const QString &key, bool calendar, const QString &keyword, bool manual) {
    const auto request = ++cardRequest_;
    calendarMode_ = calendar;
    const auto cached = library_.cached(key);
    rawCards_ = decodeDiscoveryCards(cached, calendar);
    if (calendar && !manual && !rawCards_.isEmpty() && isCacheFresh(key, kDiscoveryCacheTtlSecs)) {
        loading_ = false;
        arrangeCards();
        prepareMetadata();
        emit statusChanged();
        return;
    }
    loading_ = true;
    arrangeCards();
    prepareMetadata();
    emit statusChanged();
    auto callback = [this, key, request, calendar, manual](QByteArray bytes, QString problem) {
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
            if (stored.isEmpty()) setNotice(QStringLiteral("番剧接口当前不可用 · ") + problem);
            else if (manual) setNotice(QStringLiteral("无法访问 Bangumi，当前显示缓存内容"));
            else setNotice(QString());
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
    auto accepted = normalizedDiscoveryFilters(filters);
    if (accepted == discoveryFilters_) return;
    discoveryFilters_ = std::move(accepted);
    saveDiscoveryOptions();
    arrangeCards();
    prepareMetadata();
}

bool Controller::discoveryEnriching() const {
    return usesDiscoveryMetadata(discoveryFilters_) && (pendingMetadata_ > 0 || !metadataQueue_.isEmpty());
}

void Controller::prepareMetadata() {
    metadataQueue_.clear();
    const auto now = QDateTime::currentDateTimeUtc();
    const auto prepareSubject = [this, &now](int subject) {
        if (subject <= 0 || metadata_.contains(subject) || metadataRequested_.contains(subject) ||
            metadataRetryAfter_.value(subject) > now || metadataQueue_.contains(subject)) return;
        const auto key = QStringLiteral("subject:") + QString::number(subject);
        const auto existing = QJsonDocument::fromJson(library_.cached(key)).object();
        if (existing.value("id").toInt() == subject) {
            metadata_.insert(subject, discoveryMetadata(existing));
            discoveryUpdate_.start();
        } else {
            metadataQueue_.enqueue(subject);
        }
    };
    for (const auto &row : featured_) prepareSubject(row.toMap().value("id").toInt());
    localizeFeaturedCards();
    if (usesDiscoveryMetadata(discoveryFilters_)) {
        const bool formatActive = discoveryFilters_.value("tv").toInt() ||
                                  discoveryFilters_.value("movie").toInt() || discoveryFilters_.value("ova").toInt();
        const bool regionActive = discoveryFilters_.value("japanese").toInt() || discoveryFilters_.value("chinese").toInt();
        for (const auto &row : rawCards_) {
            const auto card = row.toMap();
            if ((!formatActive || card.contains("format")) && (!regionActive || card.contains("regions"))) continue;
            prepareSubject(card.value("id").toInt());
        }
    }
    fetchMoreMetadata();
    emit discoveryChanged();
}

void Controller::localizeFeaturedCards() {
    bool changed = false;
    for (auto &row : featured_) {
        const auto card = row.toMap();
        const auto found = metadata_.constFind(card.value("id").toInt());
        if (found == metadata_.cend()) continue;
        auto localized = localizeFeaturedCard(card, *found);
        if (localized != card) {
            row = std::move(localized);
            changed = true;
        }
    }
    if (changed) emit featuredChanged();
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
                localizeFeaturedCards();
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

bool Controller::isCacheFresh(const QString &key, qint64 ttlSecs) const {
    const qint64 updated = library_.cacheUpdated(key);
    if (updated <= 0) return false;
    const qint64 age = QDateTime::currentSecsSinceEpoch() - updated;
    return age >= 0 && age < ttlSecs;
}

std::optional<Controller::SourceResult> Controller::cachedSource(int subject, int episode) const {
    const auto bytes = library_.cached(feedCacheKey(subject, episode));
    if (bytes.isEmpty()) return std::nullopt;
    SourceResult result;
    int count = 0;
    QString error;
    result.releases = readFeed(bytes, subject, &error, &count);
    if (!error.isEmpty()) return std::nullopt;
    result.truncated = episode == 0 && count >= 100;
    return result;
}

void Controller::openSubject(const QVariantMap &card) {
    const auto subject = card.value("id").toInt();
    if (subject <= 0) return;
    detail_ = card;
    const auto episodesKey = QStringLiteral("episodes:") + QString::number(subject);
    const auto subjectKey = QStringLiteral("subject:") + QString::number(subject);
    currentEpisodes_ = decodeEpisodes(library_.cached(episodesKey));
    currentSource_ = {};
    currentExactSources_.clear();
    announcedEpisodes_ = 0;
    const auto cached = QJsonDocument::fromJson(library_.cached(subjectKey)).object();
    const bool hasCachedSubject = cached.value("id").toInt() == subject;
    if (hasCachedSubject) {
        detail_ = subjectCard(cached);
        announcedEpisodes_ = cached.value("eps").toInt();
    }
    const auto cachedFeed = cachedSource(subject, 0);
    if (cachedFeed) {
        currentSource_ = *cachedFeed;
        checkingDetailSource_ = false;
        for (const auto &episode : listedEpisodes()) {
            if (const auto exact = cachedSource(subject, episode.number))
                currentExactSources_.insert(episode.number, *exact);
        }
    } else {
        checkingDetailSource_ = true;
    }
    emit detailChanged();

    const bool feedFresh = cachedFeed.has_value() && isCacheFresh(feedCacheKey(subject, 0), kDetailCacheTtlSecs);
    if (!feedFresh) refreshDetailSource(subject, cachedFeed.has_value());
    else checkNextDetailEpisode();

    if (!hasCachedSubject || !isCacheFresh(subjectKey, kDetailCacheTtlSecs)) {
        catalog_.subject(subject, [this, subject, subjectKey](QByteArray bytes, const QString &problem) {
            if (!problem.isEmpty()) return;
            const auto fields = QJsonDocument::fromJson(bytes).object();
            if (fields.value("id").toInt() != subject) return;
            library_.cache(subjectKey, bytes);
            if (detail_.value("id").toInt() == subject) {
                detail_ = subjectCard(fields);
                announcedEpisodes_ = fields.value("eps").toInt();
                emit detailChanged();
                checkNextDetailEpisode();
            }
        });
    }
    if (currentEpisodes_.isEmpty() || !isCacheFresh(episodesKey, kDetailCacheTtlSecs)) {
        updateEpisodes(subject, [this, subject](EpisodeList listed, const QString &problem) {
            if (detail_.value("id").toInt() != subject) return;
            currentEpisodes_ = std::move(listed);
            if (!problem.isEmpty() && currentEpisodes_.isEmpty()) setNotice(QStringLiteral("暂时无法获取分集"));
            emit detailChanged();
            checkNextDetailEpisode();
        });
    }
}
Controller::EpisodeList Controller::episodesWithPlaceholders(int subject, EpisodeList listed, int announced) const {
    // Bangumi's wiki episode count can be known before its individual records exist.
    // A series using continuing episode numbers cannot use those one-based placeholders.
    if (announced > 0 && announced <= 100 &&
        std::none_of(listed.cbegin(), listed.cend(), [announced](const Episode &episode) {
            return episode.number > announced;
        })) {
        QSet<int> numbers;
        for (const auto &episode : listed) numbers.insert(episode.number);
        for (int number = 1; number <= announced; ++number)
            if (!numbers.contains(number)) listed.append({0, number, {}, {}});
    }
    // A saved reservation remains manageable if the upstream episode list changes.
    for (const auto &entry : library_.reservations(subject)) {
        const auto saved = entry.toMap();
        const int number = saved.value("episode").toInt();
        if (std::none_of(listed.cbegin(), listed.cend(), [number](const Episode &episode) { return episode.number == number; }))
            listed.append({0, number, saved.value("episode_title").toString(),
                           QDate::fromString(saved.value("air_date").toString(), Qt::ISODate)});
    }
    std::sort(listed.begin(), listed.end(), [](const Episode &left, const Episode &right) { return left.number < right.number; });
    return listed;
}
Controller::EpisodeList Controller::listedEpisodes() const {
    return episodesWithPlaceholders(detail_.value("id").toInt(), currentEpisodes_, announcedEpisodes_);
}
void Controller::updateEpisodes(int subject, EpisodeCallback callback) {
    const auto key = QStringLiteral("episodes:") + QString::number(subject);
    auto &waiting = episodeRequests_[subject];
    waiting.append(std::move(callback));
    if (waiting.size() != 1) return;
    catalog_.episodes(subject, [this, key, subject](QByteArray bytes, QString problem) {
        auto known = decodeEpisodes(bytes);
        if (problem.isEmpty()) library_.cache(key, bytes);
        else {
            const auto cached = decodeEpisodes(library_.cached(key));
            if (cached.size() > known.size()) known = cached;
        }
        const auto callbacks = episodeRequests_.take(subject);
        for (const auto &callback : callbacks) callback(known, problem);
    });
}
void Controller::refreshDetailSource(int subject, bool silent) {
    if (quitting_ || subject <= 0) return;
    const auto generation = ++detailSourceGeneration_;
    if (!silent) {
        checkingDetailSource_ = true;
        emit detailChanged();
    }
    updateSource(subject, 0, [this, generation, subject](const SourceResult &source) {
        if (generation != detailSourceGeneration_) return;
        if (source.error.isEmpty() || currentSource_.releases.isEmpty()) {
            currentSource_ = source;
            if (source.error.isEmpty()) {
                currentExactSources_.clear();
                for (const auto &episode : listedEpisodes()) {
                    if (const auto exact = cachedSource(subject, episode.number)) {
                        if (isCacheFresh(feedCacheKey(subject, episode.number), kDetailCacheTtlSecs))
                            currentExactSources_.insert(episode.number, *exact);
                    }
                }
            }
        }
        checkingDetailSource_ = false;
        emit detailChanged();
        checkNextDetailEpisode();
    });
}
void Controller::checkNextDetailEpisode() {
    if (quitting_ || checkingDetailSource_ || detailExactActive_ || !currentSource_.truncated) return;
    int episode = 0;
    for (const auto &entry : episodes()) {
        const auto row = entry.toMap();
        if (row.value("action").toString() == QStringLiteral("checking")) {
            episode = row.value("number").toInt();
            break;
        }
    }
    if (episode <= 0) return;
    const int subject = detail_.value("id").toInt();
    if (const auto cached = cachedSource(subject, episode);
        cached && isCacheFresh(feedCacheKey(subject, episode), kDetailCacheTtlSecs)) {
        currentExactSources_.insert(episode, *cached);
        emit detailChanged();
        checkNextDetailEpisode();
        return;
    }
    const int generation = detailSourceGeneration_;
    detailExactActive_ = true;
    updateSource(subject, episode, [this, episode, generation](const SourceResult &source) {
        detailExactActive_ = false;
        if (generation == detailSourceGeneration_) {
            currentExactSources_.insert(episode, source);
            emit detailChanged();
        }
        checkNextDetailEpisode();
    });
}
void Controller::updateSource(int subject, int episode, SourceCallback callback) {
    const SourceKey key{subject, episode};
    auto &callbacks = sourceRequests_[key];
    callbacks.append(std::move(callback));
    if (callbacks.size() != 1) return;
    if (episode == 0) startSource(key);
    else {
        exactRequests_.enqueue(key);
        checkNextExactSource();
    }
}
void Controller::startSource(const SourceKey &key) {
    catalog_.feed(key.first, [this, key](QByteArray bytes, QString error) {
        if (quitting_) return;
        SourceResult source;
        int count = 0;
        if (error.isEmpty()) source.releases = readFeed(bytes, key.first, &error, &count);
        if (error.isEmpty()) {
            source.truncated = key.second == 0 && count >= 100;
            library_.cache(feedCacheKey(key.first, key.second), bytes);
        } else if (const auto fallback = cachedSource(key.first, key.second)) {
            source = *fallback;
        } else {
            source.error = std::move(error);
        }
        const auto callbacks = sourceRequests_.take(key);
        for (const auto &callback : callbacks) callback(source);
        if (key.second > 0) QTimer::singleShot(1100, this, [this] {
            exactSourceActive_ = false;
            checkNextExactSource();
        });
    }, key.second);
}
void Controller::checkNextExactSource() {
    if (quitting_ || exactSourceActive_ || exactRequests_.isEmpty()) return;
    exactSourceActive_ = true;
    startSource(exactRequests_.dequeue());
}
std::optional<Release> Controller::detailRelease(int episode) const {
    if (const auto selected = bestRelease(currentSource_.releases, episode)) return selected;
    const auto exact = currentExactSources_.constFind(episode);
    if (exact != currentExactSources_.cend()) return bestRelease(exact->releases, episode);
    return std::nullopt;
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
    for (const auto &row : library_.reservations()) queueSource(row.toMap());
    const int subject = detail_.value("id").toInt();
    if (subject > 0) {
        if (!checkingDetailSource_) refreshDetailSource(subject, false);
        updateEpisodes(subject, [this, subject](EpisodeList listed, const QString &) {
            if (detail_.value("id").toInt() != subject || listed.isEmpty()) return;
            currentEpisodes_ = std::move(listed);
            emit detailChanged();
            checkNextDetailEpisode();
        });
    }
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
    updateSource(id, 0, [this, id, card](const SourceResult &source) {
        if (!source.error.isEmpty()) {
            sourceStatus_[id] = QStringLiteral("种子源暂不可用");
            finishPoll(id);
            return;
        }
        fulfillReservations(card, source);
        if (!library_.isFollowing(id)) {
            finishPoll(id);
            return;
        }
        updateEpisodes(id, [this, id, card, source](EpisodeList known, QString problem) {
            if (quitting_) return;
            if (!problem.isEmpty() && known.isEmpty()) sourceStatus_[id] = QStringLiteral("分集资料暂不可用");
            else if (library_.isFollowing(id)) evaluate(card, known, source.releases, source.truncated);
            finishPoll(id);
        });
    });
}
void Controller::finishPoll(int subject) {
    scheduled_.remove(subject);
    polling_ = false;
    notifyLibrary();
    QTimer::singleShot(1100, this, &Controller::pollNext);
}
void Controller::evaluate(const QVariantMap &card, const EpisodeList &known, const QList<Release> &releases, bool sourceTruncated) {
    const int subject = card.value("id").toInt();
    const auto title = card.value("title").toString();
    const auto cachedSubject = QJsonDocument::fromJson(library_.cached(QStringLiteral("subject:") + QString::number(subject))).object();
    const int announced = cachedSubject.value("id").toInt() == subject ? cachedSubject.value("eps").toInt() : 0;
    const auto allEpisodes = episodesWithPlaceholders(subject, known, announced);
    if (allEpisodes.isEmpty()) {
        sourceStatus_[subject] = QStringLiteral("暂无分集资料");
        return;
    }
    int queued = 0;
    int reserved = 0;
    const auto today = QDate::currentDate();
    for (const auto &episode : allEpisodes) {
        if (library_.hasEpisode(subject, episode.number)) continue;
        if (const auto selected = bestRelease(releases, episode.number)) {
            addCandidate(card, *selected, DownloadReason::Subscription);
            ++queued;
        } else {
            if (!library_.hasReservation(subject, episode.number) &&
                library_.reserveEpisode(subject, episode.number, title, episode.airDate, episode.title)) {
                ++reserved;
            }
            if (sourceTruncated && (!episode.airDate.isValid() || episode.airDate <= today))
                checkReservation(card, episode.number);
        }
    }
    if (queued > 0 && reserved > 0)
        sourceStatus_[subject] = QStringLiteral("已入队 %1 集 · 已预约 %2 集").arg(queued).arg(reserved);
    else if (queued > 0)
        sourceStatus_[subject] = QStringLiteral("已将 %1 集加入下载队列").arg(queued);
    else if (reserved > 0)
        sourceStatus_[subject] = QStringLiteral("已预约 %1 集，等待资源").arg(reserved);
    else
        sourceStatus_[subject] = QStringLiteral("已检查 · 全部集数已处理");
}
void Controller::fulfillReservations(const QVariantMap &card, const SourceResult &source) {
    const int subject = card.value("id").toInt();
    for (const auto &entry : library_.reservations(subject)) {
        const auto reservation = entry.toMap();
        const int episode = reservation.value("episode").toInt();
        if (const auto selected = bestRelease(source.releases, episode)) {
            addCandidate(card, *selected, DownloadReason::Reservation);
            continue;
        }
        const auto date = QDate::fromString(reservation.value("air_date").toString(), Qt::ISODate);
        if (source.truncated && (!date.isValid() || date <= QDate::currentDate())) checkReservation(card, episode);
    }
}
void Controller::checkReservation(const QVariantMap &card, int episode) {
    const int subject = card.value("id").toInt();
    updateSource(subject, episode, [this, subject, episode, card](const SourceResult &source) {
        if (!library_.hasReservation(subject, episode)) return;
        if (const auto selected = bestRelease(source.releases, episode))
            addCandidate(card, *selected, DownloadReason::Reservation);
    });
}
void Controller::addCandidate(const QVariantMap &card, const Release &release, DownloadReason reason) {
    const SourceKey key{release.subject, release.episode};
    auto checking = fetching_.find(key);
    if (checking != fetching_.end()) {
        if (reason == DownloadReason::Manual ||
            (reason == DownloadReason::Reservation && *checking == DownloadReason::Subscription)) *checking = reason;
        return;
    }
    fetching_.insert(key, reason);
    episodeErrors_.remove(key);
    sourceStatus_[release.subject] = QStringLiteral("已找到第 %1 集，正在检查种子").arg(release.episode);
    notifyLibrary();
    catalog_.torrent(release.url, [this, key, card, release](QByteArray seed, QString problem) {
        const auto reason = fetching_.take(key);
        if (quitting_) return;
        if ((reason == DownloadReason::Subscription && !library_.isFollowing(release.subject)) ||
            (reason == DownloadReason::Reservation && !library_.hasReservation(release.subject, release.episode))) {
            notifyLibrary();
            return;
        }
        auto hash = problem.isEmpty() ? Downloader::inspect(seed, &problem) : QString();
        const auto existing = library_.taskFor(release.subject, release.episode);
        const bool replaceReady = reason != DownloadReason::Subscription &&
                                  existing.value("state").toString() == QStringLiteral("ready");
        if (!hash.isEmpty() && (existing.isEmpty() || replaceReady)) {
            const bool newHash = !library_.hasHash(hash) || (replaceReady && existing.value("hash").toString() == hash);
            const auto title = card.value("title").toString();
            const auto folder = library_.seriesFolder(release.subject, seriesDirectoryName(title, release.subject));
            const auto destination = QDir(mediaDirectory()).filePath(folder);
            if (!newHash || folder.isEmpty() || !downloader_.saveSeed(hash, seed, folder) ||
                !library_.putTask(release.subject, release.episode, title, hash, replaceReady, destination, folder))
                problem = QStringLiteral("无法保存下载任务");
            else {
                sourceStatus_[release.subject] = QStringLiteral("第 %1 集已加入下载队列").arg(release.episode);
                enqueueTask(library_.taskByHash(hash));
            }
        }
        if (!problem.isEmpty()) {
            sourceStatus_[release.subject] = problem;
            if (reason == DownloadReason::Manual) {
                episodeErrors_.insert(key, problem);
                setNotice(problem);
            }
        }
        notifyLibrary();
    });
}
void Controller::retry(const QString &hash) {
    const auto pending = library_.pending();
    for (const auto &item : pending) {
        const auto row = item.toMap();
        if (row.value("hash") == hash && row.value("state") == QStringLiteral("failed")) {
            library_.setTaskState(hash, QStringLiteral("queued"));
            enqueueTask(row);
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
void Controller::requestEpisode(int number) {
    const auto subject = detail_.value("id").toInt();
    if (subject <= 0 || number <= 0 || quitting_) return;
    QString action;
    for (const auto &entry : episodes()) {
        const auto row = entry.toMap();
        if (row.value("number").toInt() == number) {
            action = row.value("action").toString();
            break;
        }
    }
    if (action == QStringLiteral("retry")) {
        retry(library_.taskFor(subject, number).value("hash").toString());
    } else if (action == QStringLiteral("download")) {
        if (const auto selected = detailRelease(number)) addCandidate(detail_, *selected, DownloadReason::Manual);
    } else if (action == QStringLiteral("reserve")) {
        const auto known = listedEpisodes();
        const auto episode = std::find_if(known.cbegin(), known.cend(), [number](const Episode &value) { return value.number == number; });
        if (episode == known.cend()) return;
        episodeErrors_.remove({subject, number});
        if (!library_.reserveEpisode(subject, number, detail_.value("title").toString(), episode->airDate, episode->title)) {
            setNotice(QStringLiteral("无法保存预约"));
            return;
        }
        notifyLibrary();
        if (currentSource_.truncated && !currentExactSources_.contains(number)) checkReservation(detail_, number);
    }
}
void Controller::cancelReservation(int number) {
    cancelSubjectReservation(detail_.value("id").toInt(), number);
}
void Controller::cancelSubjectReservation(int subject, int number) {
    if (subject <= 0 || number <= 0 || !library_.hasReservation(subject, number)) return;
    if (!library_.cancelReservation(subject, number)) {
        setNotice(QStringLiteral("无法取消预约"));
        return;
    }
    notifyLibrary();
    if (detail_.value("id").toInt() == subject) checkNextDetailEpisode();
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
    const auto mtime = file.lastModified().toMSecsSinceEpoch();
    coverageKey_ = QStringLiteral("watch:%1:%2:%3").arg(library_.persistentPath(trackedPath_)).arg(file.size()).arg(mtime);
    lastPosition_ = -1;
    lastSavedPosition_ = -1;
    watchedIntervals_.clear();
    auto trackedCoverage = library_.cached(coverageKey_);
    if (trackedCoverage.isEmpty()) trackedCoverage = library_.cached(
        QStringLiteral("watch:%1:%2:%3").arg(trackedPath_).arg(file.size()).arg(mtime));
    const auto coverage = QJsonDocument::fromJson(trackedCoverage).array();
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
