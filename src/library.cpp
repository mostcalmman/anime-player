#include "library.h"
#include "catalog.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QSqlError>
#include <QSqlRecord>
#include <QUuid>
#include <algorithm>
#include <atomic>
#include <tuple>

namespace {
qint64 now() { return QDateTime::currentSecsSinceEpoch(); }

qint64 nowMs() {
    static std::atomic<qint64> last{0};
    qint64 current = QDateTime::currentMSecsSinceEpoch();
    qint64 prev = last.load(std::memory_order_relaxed);
    while (true) {
        const qint64 next = current > prev ? current : prev + 1;
        if (last.compare_exchange_weak(prev, next, std::memory_order_relaxed)) return next;
    }
}

QVariantList sortGroupedByRecency(QVariantList rows, const QString &stampKey) {
    struct Meta {
        QString group;
        std::pair<qint64, qint64> recency;
        int episode = 0;
    };
    QHash<QString, std::pair<qint64, qint64>> groupMax;
    QList<std::pair<QVariantMap, Meta>> items;
    items.reserve(rows.size());
    for (const auto &entry : rows) {
        auto map = entry.toMap();
        const int subject = map.value(QStringLiteral("subject")).toInt();
        const QString group = subject > 0
            ? QStringLiteral("s:%1").arg(subject)
            : QStringLiteral("p:%1").arg(map.value(QStringLiteral("path")).toString());
        const qint64 stamp = map.value(stampKey).toLongLong();
        const qint64 rowid = map.value(QStringLiteral("sort_rowid")).toLongLong();
        const std::pair<qint64, qint64> recency{stamp, rowid};
        map.remove(QStringLiteral("sort_rowid"));
        auto it = groupMax.find(group);
        if (it == groupMax.end() || recency > *it) groupMax.insert(group, recency);
        items.append({std::move(map), {group, recency, map.value(QStringLiteral("episode")).toInt()}});
    }
    std::stable_sort(items.begin(), items.end(), [&groupMax](const auto &a, const auto &b) {
        const auto &ga = groupMax.value(a.second.group);
        const auto &gb = groupMax.value(b.second.group);
        if (ga != gb) return ga > gb;
        if (a.second.group != b.second.group) return a.second.group < b.second.group;
        if (a.second.recency != b.second.recency) return a.second.recency > b.second.recency;
        return a.second.episode > b.second.episode;
    });
    QVariantList sorted;
    sorted.reserve(items.size());
    for (auto &item : items) sorted.append(std::move(item.first));
    return sorted;
}

QVariantMap one(const QVariantList &rows) {
    return rows.isEmpty() ? QVariantMap{} : rows.first().toMap();
}

QString canonicalFile(const QString &path) {
    return QDir::fromNativeSeparators(QFileInfo(path).canonicalFilePath());
}

bool inside(const QString &path, const QString &root) {
    if (root.isEmpty() || path.isEmpty()) return false;
#ifdef Q_OS_WIN
    return path.startsWith(root + u'/', Qt::CaseInsensitive);
#else
    return path.startsWith(root + u'/');
#endif
}
}

Library::Library(const QString &path)
    : dataDirectory_(QFileInfo(path).absolutePath()), connection_(QUuid::createUuid().toString()),
      db_(QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connection_)) {
    db_.setDatabaseName(path);
    if (!db_.open()) {
        error_ = db_.lastError().text();
        return;
    }
    const QStringList schema{
        QStringLiteral("PRAGMA busy_timeout=3000"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS following (id INTEGER PRIMARY KEY,title TEXT NOT NULL,image TEXT,score REAL,summary TEXT)"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS reservations (subject INTEGER NOT NULL,episode INTEGER NOT NULL,title TEXT NOT NULL,air_date TEXT,PRIMARY KEY(subject,episode))"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS tasks (subject INTEGER,episode INTEGER,title TEXT,hash TEXT PRIMARY KEY,state TEXT,detail TEXT, UNIQUE(subject,episode))"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS media (path TEXT PRIMARY KEY,subject INTEGER,episode INTEGER,title TEXT,managed INTEGER,file_size INTEGER,modified INTEGER,position REAL DEFAULT 0,watched INTEGER DEFAULT 0,keep INTEGER DEFAULT 0,deleted INTEGER DEFAULT 0,cleaning INTEGER DEFAULT 0)"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS cache (key TEXT PRIMARY KEY,data BLOB NOT NULL)"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS options (id INTEGER PRIMARY KEY, enabled INTEGER NOT NULL, days INTEGER NOT NULL)"),
        QStringLiteral("INSERT OR IGNORE INTO options VALUES (1,0,7)"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS storage_options (id INTEGER PRIMARY KEY, media_directory TEXT NOT NULL, cache_enabled INTEGER NOT NULL, cache_days INTEGER NOT NULL, keep_torrents INTEGER NOT NULL)"),
        QStringLiteral("INSERT OR IGNORE INTO storage_options VALUES (1,'',1,7,0)"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS series_folders (subject INTEGER PRIMARY KEY, folder TEXT NOT NULL)")
    };
    for (const auto &command : schema) {
        auto result = query(command);
        if (result.lastError().isValid()) {
            error_ = result.lastError().text();
            break;
        }
    }
    for (const auto &[table, name, definition] : {
        std::tuple{QStringLiteral("tasks"), QStringLiteral("destination"), QStringLiteral("TEXT NOT NULL DEFAULT ''")},
        std::tuple{QStringLiteral("tasks"), QStringLiteral("seed_folder"), QStringLiteral("TEXT NOT NULL DEFAULT ''")},
        std::tuple{QStringLiteral("media"), QStringLiteral("managed_root"), QStringLiteral("TEXT NOT NULL DEFAULT ''")},
        std::tuple{QStringLiteral("media"), QStringLiteral("added"), QStringLiteral("INTEGER NOT NULL DEFAULT 0")},
        std::tuple{QStringLiteral("reservations"), QStringLiteral("created"), QStringLiteral("INTEGER NOT NULL DEFAULT 0")},
        std::tuple{QStringLiteral("reservations"), QStringLiteral("episode_title"), QStringLiteral("TEXT NOT NULL DEFAULT ''")},
        std::tuple{QStringLiteral("cache"), QStringLiteral("updated"), QStringLiteral("INTEGER NOT NULL DEFAULT 0")}
    }) {
        if (!error_.isEmpty()) break;
        auto columns = query(QStringLiteral("PRAGMA table_info(%1)").arg(table));
        bool present = false;
        while (columns.next()) if (columns.value(1).toString() == name) present = true;
        columns.finish();
        if (present) continue;
        const auto result = query(QStringLiteral("ALTER TABLE %1 ADD COLUMN %2 %3").arg(table, name, definition));
        if (result.lastError().isValid()) error_ = result.lastError().text();
    }
}

Library::~Library() {
    db_.close();
    db_ = QSqlDatabase();
    QSqlDatabase::removeDatabase(connection_);
}

QSqlQuery Library::query(const QString &statement, const QVariantList &values) const {
    QSqlQuery result(db_);
    result.prepare(statement);
    for (const auto &value : values) {
        if (value.isNull() || (value.typeId() == QMetaType::QString && value.toString().isNull()))
            result.addBindValue(QVariant(QStringLiteral("")));
        else
            result.addBindValue(value);
    }
    result.exec();
    return result;
}

bool Library::execute(const QString &statement, const QVariantList &values) const {
    return query(statement, values).isActive();
}
QString Library::encodePath(const QString &path) const {
    if (path.isEmpty()) return QStringLiteral("");
    const auto clean = QDir::fromNativeSeparators(QDir::cleanPath(path));
    const auto relative = QDir(dataDirectory_).relativeFilePath(clean);
    if (!QDir::isAbsolutePath(relative) && relative != QStringLiteral("..") &&
        !relative.startsWith(QStringLiteral("../")))
        return QStringLiteral("@portable/") + relative;
    return clean;
}
QString Library::decodePath(const QString &path) const {
    if (!path.startsWith(QStringLiteral("@portable/"))) return path;
    const auto resolved = QDir::cleanPath(QDir(dataDirectory_).absoluteFilePath(path.mid(10)));
    return resolved == dataDirectory_ || inside(resolved, dataDirectory_) ? resolved : QString();
}

QVariantList Library::records(const QString &statement, const QVariantList &values) const {
    auto result = query(statement, values);
    QVariantList rows;
    const auto record = result.record();
    while (result.next()) {
        QVariantMap row;
        for (int i = 0; i < record.count(); ++i) {
            const auto key = record.fieldName(i);
            const auto value = result.value(i);
            if (key == QStringLiteral("path") || key == QStringLiteral("destination") ||
                key == QStringLiteral("media_directory") || key == QStringLiteral("managed_root")) {
                row.insert(key, decodePath(value.toString()));
                if (key == QStringLiteral("path")) row.insert(QStringLiteral("stored_path"), value);
            } else row.insert(key, value);
        }
        rows.append(row);
    }
    return rows;
}

bool Library::setFollowing(const QVariantMap &card, bool enabled) {
    if (!enabled) return execute(QStringLiteral("DELETE FROM following WHERE id=?"), {card.value("id")});
    return execute(QStringLiteral("INSERT OR IGNORE INTO following VALUES (?,?,?,?,?)"),
                   {card.value("id"), card.value("title"), card.value("image"), card.value("score"), card.value("summary")});
}
QVariantList Library::following() const {
    return records(QStringLiteral("SELECT * FROM following ORDER BY rowid DESC"));
}
bool Library::isFollowing(int subject) const {
    return !records(QStringLiteral("SELECT 1 FROM following WHERE id=?"), {subject}).isEmpty();
}
QVariantList Library::reservations(int subject) const {
    if (subject > 0)
        return records(QStringLiteral("SELECT subject AS id,episode,title,episode_title,air_date,created FROM reservations WHERE subject=? ORDER BY episode"),
                       {subject});
    return records(QStringLiteral("SELECT subject AS id,title FROM reservations GROUP BY subject ORDER BY subject"));
}
QVariantList Library::allReservations() const {
    return sortGroupedByRecency(
        records(QStringLiteral("SELECT rowid AS sort_rowid,subject,episode,title,episode_title,air_date,created FROM reservations")),
        QStringLiteral("created"));
}
bool Library::hasReservation(int subject, int episode) const {
    return !records(QStringLiteral("SELECT 1 FROM reservations WHERE subject=? AND episode=?"), {subject, episode}).isEmpty();
}
bool Library::reserveEpisode(int subject, int episode, const QString &title, const QDate &airDate,
                             const QString &episodeTitle) {
    if (subject <= 0 || episode <= 0) return false;
    return execute(QStringLiteral(
        "INSERT INTO reservations(subject,episode,title,air_date,created,episode_title) "
        "SELECT ?,?,?,?,?,? WHERE NOT EXISTS(SELECT 1 FROM tasks WHERE subject=? AND episode=? AND state!='ready') "
        "ON CONFLICT(subject,episode) DO NOTHING"),
        {subject, episode, title, airDate.toString(Qt::ISODate), nowMs(), episodeTitle, subject, episode});
}
bool Library::cancelReservation(int subject, int episode) {
    return execute(QStringLiteral("DELETE FROM reservations WHERE subject=? AND episode=?"), {subject, episode});
}
QVariantList Library::pending() const {
    return records(QStringLiteral("SELECT * FROM tasks WHERE state!='ready' ORDER BY rowid"));
}
QVariantList Library::pendingFor(int subject) const {
    return records(QStringLiteral("SELECT * FROM tasks WHERE subject=? AND state!='ready'"), {subject});
}
QVariantMap Library::taskFor(int subject, int episode) const {
    return one(records(QStringLiteral("SELECT * FROM tasks WHERE subject=? AND episode=?"), {subject, episode}));
}
QVariantMap Library::taskByHash(const QString &hash) const {
    return one(records(QStringLiteral("SELECT * FROM tasks WHERE hash=?"), {hash}));
}
QVariantList Library::media() const {
    return sortGroupedByRecency(
        records(QStringLiteral("SELECT rowid AS sort_rowid,* FROM media")),
        QStringLiteral("added"));
}
QVariantList Library::mediaFor(int subject) const {
    return records(QStringLiteral("SELECT * FROM media WHERE subject=? ORDER BY episode DESC"), {subject});
}
QVariantMap Library::mediaOne(int subject, int episode) const {
    return one(records(QStringLiteral("SELECT * FROM media WHERE subject=? AND episode=? ORDER BY rowid DESC LIMIT 1"), {subject, episode}));
}
QVariantMap Library::mediaByPath(const QString &path) const {
    const auto absolute = canonicalFile(path);
    return one(records(QStringLiteral("SELECT * FROM media WHERE path IN (?,?) AND deleted=0 ORDER BY rowid DESC"),
                       {encodePath(absolute), absolute}));
}
bool Library::hasEpisode(int subject, int episode) const {
    return !records(QStringLiteral("SELECT 1 FROM tasks WHERE subject=? AND episode=?"), {subject, episode}).isEmpty();
}
bool Library::hasHash(const QString &hash) const {
    return !records(QStringLiteral("SELECT 1 FROM tasks WHERE hash=?"), {hash}).isEmpty();
}
bool Library::putTask(int subject, int episode, const QString &title, const QString &hash, bool replaceReady,
                      const QString &destination, const QString &seedFolder) {
    if (!db_.transaction()) return false;
    bool canQueue = true;
    if (replaceReady) {
        const auto row = mediaOne(subject, episode);
        canQueue = (row.value("deleted").toBool() || !QFileInfo(row.value("path").toString()).isFile()) &&
                   execute(QStringLiteral("DELETE FROM tasks WHERE subject=? AND episode=? AND state='ready'"), {subject, episode});
    }
    const bool success = canQueue &&
        execute(QStringLiteral("INSERT INTO tasks(subject,episode,title,hash,state,detail,destination,seed_folder) "
                               "VALUES (?,?,?,?,'queued','',?,?)"),
                {subject, episode, title, hash, encodePath(destination),
                 seedFolder.isEmpty() ? QStringLiteral("") : seedFolder}) &&
        cancelReservation(subject, episode);
    if (success && db_.commit()) return true;
    db_.rollback();
    return false;
}
bool Library::setTaskState(const QString &hash, const QString &state, const QString &detail) {
    return execute(QStringLiteral("UPDATE tasks SET state=?,detail=? WHERE hash=?"), {state, detail, hash});
}
bool Library::imported(const QString &hash, const QString &path) {
    const auto task = one(records(QStringLiteral("SELECT * FROM tasks WHERE hash=?"), {hash}));
    const QFileInfo file(path);
    if (task.isEmpty() || !file.isFile() || !db_.transaction()) return false;
    const bool success = execute(QStringLiteral(
        "INSERT INTO media(path,subject,episode,title,managed,file_size,modified,managed_root,added) VALUES(?,?,?,?,1,?,?,?,?) "
        "ON CONFLICT(path) DO UPDATE SET deleted=0,cleaning=0,file_size=excluded.file_size,"
        "modified=excluded.modified,managed_root=excluded.managed_root,added=excluded.added"),
        {encodePath(file.canonicalFilePath()), task.value("subject"), task.value("episode"), task.value("title"),
         file.size(), file.lastModified().toMSecsSinceEpoch(), encodePath(task.value("destination").toString()), nowMs()}) &&
        setTaskState(hash, QStringLiteral("ready"));
    if (success && db_.commit()) return true;
    db_.rollback();
    return false;
}
bool Library::addExternal(const QString &path) {
    const QFileInfo file(path);
    if (!file.isFile()) return false;
    return execute(QStringLiteral(
        "INSERT OR IGNORE INTO media(path,subject,episode,title,managed,file_size,modified,added) VALUES(?,0,0,?,0,?,?,?)"),
        {encodePath(file.canonicalFilePath()), file.completeBaseName(), file.size(), file.lastModified().toMSecsSinceEpoch(), nowMs()});
}
bool Library::setProgress(const QString &path, double position) {
    const auto absolute = canonicalFile(path);
    return execute(QStringLiteral("UPDATE media SET position=? WHERE path IN (?,?) AND deleted=0"),
                   {position, encodePath(absolute), absolute});
}
bool Library::setWatched(const QString &path, bool watched) {
    const auto absolute = canonicalFile(path);
    if (watched)
        return execute(QStringLiteral("UPDATE media SET watched=? WHERE path IN (?,?) AND deleted=0 AND watched=0"),
                       {now(), encodePath(absolute), absolute});
    return execute(QStringLiteral("UPDATE media SET watched=0 WHERE path IN (?,?) AND deleted=0"), {encodePath(absolute), absolute});
}
bool Library::setKeep(const QString &path, bool keep) {
    const auto absolute = canonicalFile(path);
    return execute(QStringLiteral("UPDATE media SET keep=? WHERE path IN (?,?) AND deleted=0"),
                   {keep ? 1 : 0, encodePath(absolute), absolute});
}
int Library::cleanup(const QString &root, int days, const QString &activeFile) {
    const auto active = canonicalFile(activeFile);
    const auto candidates = records(QStringLiteral(
        "SELECT * FROM media WHERE managed=1 AND deleted=0 AND keep=0 AND watched>0 AND watched<=?"),
        {now() - qint64(qMax(1, days)) * 86400});
    int count = 0;
    for (const auto &item : candidates) {
        const auto row = item.toMap();
        const auto path = row.value("path").toString();
        const auto stored = row.value("stored_path");
        const auto managedRoot = row.value("managed_root").toString();
        const auto boundary = canonicalFile(managedRoot.isEmpty() ? root : managedRoot);
        const QFileInfo info(path);
        const auto canonical = canonicalFile(path);
        if (!info.exists() && row.value("cleaning").toBool() && inside(QDir::fromNativeSeparators(path), boundary)) {
            execute(QStringLiteral("UPDATE media SET deleted=1,cleaning=0 WHERE path=?"), {stored});
            ++count;
            continue;
        }
        if (!info.isFile() || info.isSymLink() || canonical == active || !inside(canonical, boundary) ||
            canonical != QDir::fromNativeSeparators(path) || info.size() != row.value("file_size").toLongLong() ||
            info.lastModified().toMSecsSinceEpoch() != row.value("modified").toLongLong()) continue;
        if (!execute(QStringLiteral("UPDATE media SET cleaning=1 WHERE path=?"), {stored})) continue;
        if (QFile::moveToTrash(path)) {
            execute(QStringLiteral("UPDATE media SET deleted=1,cleaning=0 WHERE path=?"), {stored});
            ++count;
        } else {
            execute(QStringLiteral("UPDATE media SET cleaning=0 WHERE path=?"), {stored});
        }
    }
    return count;
}
QVariantMap Library::options() const { return one(records(QStringLiteral("SELECT enabled,days FROM options WHERE id=1"))); }
bool Library::setOptions(bool enabled, int days) {
    return execute(QStringLiteral("UPDATE options SET enabled=?,days=? WHERE id=1"), {enabled ? 1 : 0, qBound(1, days, 365)});
}
QVariantMap Library::storageOptions() const {
    return one(records(QStringLiteral("SELECT * FROM storage_options WHERE id=1")));
}
bool Library::setMediaDirectory(const QString &path) {
    return execute(QStringLiteral("UPDATE storage_options SET media_directory=? WHERE id=1"), {encodePath(path)});
}
bool Library::setCacheOptions(bool enabled, int days) {
    return execute(QStringLiteral("UPDATE storage_options SET cache_enabled=?,cache_days=? WHERE id=1"),
                   {enabled ? 1 : 0, qBound(1, days, 365)});
}
bool Library::setKeepTorrents(bool keep) {
    return execute(QStringLiteral("UPDATE storage_options SET keep_torrents=? WHERE id=1"), {keep ? 1 : 0});
}
QString Library::seriesFolder(int subject, const QString &suggested) {
    execute(QStringLiteral("INSERT OR IGNORE INTO series_folders VALUES (?,?)"), {subject, suggested});
    return one(records(QStringLiteral("SELECT folder FROM series_folders WHERE subject=?"), {subject}))
        .value(QStringLiteral("folder")).toString();
}
namespace {
const auto cacheEntries = QStringLiteral("(key='calendar' OR key='featured:anime' OR key LIKE 'subject:%' "
                                         "OR key LIKE 'episodes:%' OR key LIKE 'search:%' OR key LIKE 'feed:%')");
}
qint64 Library::cacheBytes() const {
    return one(records(QStringLiteral("SELECT COALESCE(SUM(length(data)),0) AS total FROM cache WHERE ") + cacheEntries))
        .value(QStringLiteral("total")).toLongLong();
}
void Library::cleanCache(int days) {
    if (days == 0) execute(QStringLiteral("DELETE FROM cache WHERE ") + cacheEntries);
    else execute(QStringLiteral("DELETE FROM cache WHERE ") + cacheEntries + QStringLiteral(" AND updated<=?"),
                 {now() - qint64(days) * 86400});
}
QByteArray Library::cached(const QString &key) const {
    return one(records(QStringLiteral("SELECT data FROM cache WHERE key=?"), {key})).value("data").toByteArray();
}
qint64 Library::cacheUpdated(const QString &key) const {
    return one(records(QStringLiteral("SELECT updated FROM cache WHERE key=?"), {key})).value("updated").toLongLong();
}
void Library::cache(const QString &key, const QByteArray &data) {
    execute(QStringLiteral("INSERT OR REPLACE INTO cache(key,data,updated) VALUES(?,?,?)"), {key, data, now()});
}
