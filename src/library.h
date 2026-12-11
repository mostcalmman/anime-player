#pragma once

#include <QDate>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QVariantList>
#include <functional>

class Library final {
public:
    explicit Library(const QString &path);
    ~Library();
    QString error() const { return error_; }
    bool setFollowing(const QVariantMap &card, bool enabled);
    QVariantList following() const;
    bool isFollowing(int subject) const;
    QVariantList reservations(int subject = 0) const;
    QVariantList allReservations() const;
    bool hasReservation(int subject, int episode) const;
    bool reserveEpisode(int subject, int episode, const QString &title, const QDate &airDate,
                        const QString &episodeTitle = {});
    bool cancelReservation(int subject, int episode);
    QVariantList pending() const;
    QVariantList pendingFor(int subject) const;
    QVariantMap taskFor(int subject, int episode) const;
    QVariantMap taskByHash(const QString &hash) const;
    QVariantList media() const;
    QVariantList mediaFor(int subject) const;
    QVariantMap mediaOne(int subject, int episode) const;
    QVariantMap mediaByPath(const QString &path) const;
    bool hasEpisode(int subject, int episode) const;
    bool hasHash(const QString &hash) const;
    bool putTask(int subject, int episode, const QString &title, const QString &hash, bool replaceReady = false,
                 const QString &destination = {}, const QString &seedFolder = {});
    bool setTaskState(const QString &hash, const QString &state, const QString &detail = {});
    bool imported(const QString &hash, const QString &path);
    bool addExternal(const QString &path);
    bool setProgress(const QString &path, double position);
    bool setWatched(const QString &path, bool watched);
    bool setKeep(const QString &path, bool keep);
    int cleanup(const QString &root, int days, const QString &activeFile);
    QVariantMap options() const;
    bool setOptions(bool enabled, int days);
    QVariantMap storageOptions() const;
    bool setMediaDirectory(const QString &path);
    bool setCacheOptions(bool enabled, int days);
    bool setKeepTorrents(bool keep);
    QString seriesFolder(int subject, const QString &suggested);
    QString persistentPath(const QString &path) const { return encodePath(path); }
    qint64 cacheBytes() const;
    void cleanCache(int days);
    QByteArray cached(const QString &key) const;
    qint64 cacheUpdated(const QString &key) const;
    void cache(const QString &key, const QByteArray &data);
private:
    QSqlQuery query(const QString &statement, const QVariantList &values = {}) const;
    QVariantList records(const QString &statement, const QVariantList &values = {}) const;
    bool execute(const QString &statement, const QVariantList &values = {}) const;
    QString encodePath(const QString &path) const;
    QString decodePath(const QString &path) const;
    QString dataDirectory_;
    QString connection_;
    QSqlDatabase db_;
    QString error_;
};
