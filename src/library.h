#pragma once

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
    QVariantList pending() const;
    QVariantList media() const;
    QVariantList mediaFor(int subject) const;
    QVariantMap mediaOne(int subject, int episode) const;
    QVariantMap mediaByPath(const QString &path) const;
    bool hasEpisode(int subject, int episode) const;
    bool hasHash(const QString &hash) const;
    bool putTask(int subject, int episode, const QString &title, const QString &hash);
    bool setTaskState(const QString &hash, const QString &state, const QString &detail = {});
    bool imported(const QString &hash, const QString &path);
    bool addExternal(const QString &path);
    bool setProgress(const QString &path, double position);
    bool setWatched(const QString &path, bool watched);
    bool setKeep(const QString &path, bool keep);
    int cleanup(const QString &root, int days, const QString &activeFile);
    bool redownload(int subject, int episode);
    QVariantMap options() const;
    bool setOptions(bool enabled, int days);
    QByteArray cached(const QString &key) const;
    void cache(const QString &key, const QByteArray &data);
private:
    QSqlQuery query(const QString &statement, const QVariantList &values = {}) const;
    QVariantList records(const QString &statement, const QVariantList &values = {}) const;
    bool execute(const QString &statement, const QVariantList &values = {}) const;
    QString connection_;
    QSqlDatabase db_;
    QString error_;
};
