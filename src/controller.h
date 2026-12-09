#pragma once

#include "catalog.h"
#include "downloader.h"
#include "library.h"
#include <QElapsedTimer>
#include <QPointer>
#include <QQueue>
#include <QSet>
#include <QSystemTrayIcon>
#include <QWindow>
#include <functional>

class Player;

class Controller final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList catalog READ catalog NOTIFY catalogChanged)
    Q_PROPERTY(QVariantList follows READ follows NOTIFY libraryChanged)
    Q_PROPERTY(QVariantList media READ media NOTIFY libraryChanged)
    Q_PROPERTY(QVariantList tasks READ tasks NOTIFY libraryChanged)
    Q_PROPERTY(QVariantList episodes READ episodes NOTIFY detailChanged)
    Q_PROPERTY(QVariantMap detail READ detail NOTIFY detailChanged)
    Q_PROPERTY(QString notice READ notice NOTIFY statusChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY statusChanged)
    Q_PROPERTY(bool isFollowing READ isFollowing NOTIFY detailChanged)
    Q_PROPERTY(bool cleanupEnabled READ cleanupEnabled NOTIFY libraryChanged)
    Q_PROPERTY(int keepDays READ keepDays NOTIFY libraryChanged)
    Q_PROPERTY(QString dataDirectory READ dataDirectory CONSTANT)

public:
    Controller(QString dataDirectory, Player *player, bool schedule = true, QObject *parent = nullptr);
    void setWindow(QWindow *window);
    QString storageError() const { return library_.error(); }
    QVariantList catalog() const { return cards_; }
    QVariantList follows() const;
    QVariantList media() const;
    QVariantList tasks() const;
    QVariantList episodes() const;
    QVariantMap detail() const { return detail_; }
    QString notice() const { return notice_; }
    bool loading() const { return loading_; }
    bool isFollowing() const;
    bool cleanupEnabled() const;
    int keepDays() const;
    QString dataDirectory() const { return directory_; }

    Q_INVOKABLE void showCalendar();
    Q_INVOKABLE void search(const QString &keyword);
    Q_INVOKABLE void openSubject(const QVariantMap &card);
    Q_INVOKABLE void toggleFollow();
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void retry(const QString &hash);
    Q_INVOKABLE void cancel(const QString &hash);
    Q_INVOKABLE void redownload(int episode);
    Q_INVOKABLE void openLocal(const QUrl &url);
    Q_INVOKABLE void playPath(const QString &path);
    Q_INVOKABLE void markWatched(const QString &path, bool watched);
    Q_INVOKABLE void keepEpisode(const QString &path, bool keep);
    Q_INVOKABLE void setCleanup(bool enable, int days);
    Q_INVOKABLE bool suspendWindow();
    Q_INVOKABLE void quit();
    Q_INVOKABLE void cleanNow();

signals:
    void catalogChanged();
    void libraryChanged();
    void detailChanged();
    void statusChanged();

private:
    using EpisodeList = QList<Episode>;
    void setNotice(const QString &text);
    void notifyLibrary();
    void requestCards(const QString &key, bool calendar, const QString &keyword = {});
    void updateEpisodes(int subject, std::function<void(EpisodeList, QString)> callback);
    void queueSource(const QVariantMap &card);
    void pollNext();
    void evaluate(const QVariantMap &card, const EpisodeList &known, const QList<Release> &releases, int explicitEpisode);
    void addCandidate(const QVariantMap &card, const Release &release, bool requested);
    void updateProgress();
    void storeWatch();
    void revealWindow();

    QString directory_;
    Player *player_;
    Library library_;
    Catalog catalog_;
    Downloader downloader_;
    QTimer scheduler_;
    QSystemTrayIcon tray_;
    QPointer<QWindow> window_;
    QVariantList cards_;
    QVariantMap detail_;
    EpisodeList currentEpisodes_;
    QHash<int, QString> sourceStatus_;
    QHash<QString, QVariantMap> taskStatus_;
    QQueue<QVariantMap> polls_;
    QSet<int> scheduled_;
    QSet<QString> fetching_;
    QList<QPair<double, double>> watchedIntervals_;
    QString trackedPath_;
    QString coverageKey_;
    QString notice_;
    bool loading_ = false;
    bool polling_ = false;
    bool quitting_ = false;
    int cardRequest_ = 0;
    double lastPosition_ = -1;
    double lastSavedPosition_ = -1;
    QElapsedTimer watchClock_;
};
