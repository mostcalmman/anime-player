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
class CoverCache;

class Controller final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList catalog READ catalog NOTIFY catalogChanged)
    Q_PROPERTY(QVariantList featured READ featured NOTIFY featuredChanged)
    Q_PROPERTY(QString featuredStatus READ featuredStatus NOTIFY featuredChanged)
    Q_PROPERTY(bool isCalendar READ isCalendar NOTIFY discoveryChanged)
    Q_PROPERTY(QString discoveryMode READ discoveryMode NOTIFY discoveryChanged)
    Q_PROPERTY(QString sortMode READ sortMode NOTIFY discoveryChanged)
    Q_PROPERTY(QVariantMap discoveryFilters READ discoveryFilters NOTIFY discoveryChanged)
    Q_PROPERTY(QString filterError READ filterError NOTIFY discoveryChanged)
    Q_PROPERTY(bool discoveryEnriching READ discoveryEnriching NOTIFY discoveryChanged)
    Q_PROPERTY(QVariantList follows READ follows NOTIFY libraryChanged)
    Q_PROPERTY(QVariantList media READ media NOTIFY libraryChanged)
    Q_PROPERTY(QVariantList tasks READ tasks NOTIFY tasksChanged)
    Q_PROPERTY(QVariantList reservations READ reservations NOTIFY libraryChanged)
    Q_PROPERTY(QVariantList episodes READ episodes NOTIFY detailChanged)
    Q_PROPERTY(QVariantMap detail READ detail NOTIFY detailChanged)
    Q_PROPERTY(QString notice READ notice NOTIFY statusChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY statusChanged)
    Q_PROPERTY(bool isFollowing READ isFollowing NOTIFY detailChanged)
    Q_PROPERTY(bool cleanupEnabled READ cleanupEnabled NOTIFY libraryChanged)
    Q_PROPERTY(int keepDays READ keepDays NOTIFY libraryChanged)
    Q_PROPERTY(QString dataDirectory READ dataDirectory CONSTANT)
    Q_PROPERTY(QString mediaDirectory READ mediaDirectory NOTIFY storageChanged)
    Q_PROPERTY(bool cacheCleanupEnabled READ cacheCleanupEnabled NOTIFY storageChanged)
    Q_PROPERTY(int cacheKeepDays READ cacheKeepDays NOTIFY storageChanged)
    Q_PROPERTY(qint64 cacheBytes READ cacheBytes NOTIFY storageChanged)
    Q_PROPERTY(bool keepTorrents READ keepTorrents NOTIFY storageChanged)
    Q_PROPERTY(QString appVersion READ appVersion CONSTANT)

public:
    Controller(QString dataDirectory, Player *player, bool schedule = true, QObject *parent = nullptr);
    void setWindow(QWindow *window);
    void setCoverCache(CoverCache *cache) { coverCache_ = cache; }
    QString storageError() const { return library_.error(); }
    QVariantList catalog() const { return cards_; }
    QVariantList featured() const { return featured_; }
    QString featuredStatus() const { return featuredStatus_; }
    bool isCalendar() const { return calendarMode_; }
    QString discoveryMode() const { return discoveryMode_; }
    QString sortMode() const { return sortMode_; }
    QVariantMap discoveryFilters() const { return discoveryFilters_; }
    QString filterError() const { return filterError_; }
    bool discoveryEnriching() const;
    QVariantList follows() const;
    QVariantList media() const;
    QVariantList tasks() const;
    QVariantList reservations() const;
    QVariantList episodes() const;
    QVariantMap detail() const { return detail_; }
    QString notice() const { return notice_; }
    bool loading() const { return loading_; }
    bool isFollowing() const;
    bool cleanupEnabled() const;
    int keepDays() const;
    QString dataDirectory() const { return directory_; }
    QString mediaDirectory() const;
    bool cacheCleanupEnabled() const;
    int cacheKeepDays() const;
    qint64 cacheBytes() const;
    bool keepTorrents() const;
    QString appVersion() const { return QStringLiteral(ANIMEPLAYER_VERSION); }

    Q_INVOKABLE void showCalendar(bool manual = false);
    Q_INVOKABLE void search(const QString &keyword);
    Q_INVOKABLE void setDiscoveryMode(const QString &mode);
    Q_INVOKABLE void setSortMode(const QString &mode);
    Q_INVOKABLE void setDiscoveryFilters(const QVariantMap &filters);
    Q_INVOKABLE void openSubject(const QVariantMap &card);
    Q_INVOKABLE void toggleFollow();
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void retry(const QString &hash);
    Q_INVOKABLE void cancel(const QString &hash);
    Q_INVOKABLE void requestEpisode(int episode);
    Q_INVOKABLE void cancelReservation(int episode);
    Q_INVOKABLE void cancelSubjectReservation(int subject, int episode);
    Q_INVOKABLE void openLocal(const QUrl &url);
    Q_INVOKABLE void playPath(const QString &path);
    Q_INVOKABLE void markWatched(const QString &path, bool watched);
    Q_INVOKABLE void keepEpisode(const QString &path, bool keep);
    Q_INVOKABLE void setCleanup(bool enable, int days);
    Q_INVOKABLE bool canSuspendWindow() const;
    Q_INVOKABLE bool suspendWindow();
    Q_INVOKABLE void quit();
    Q_INVOKABLE void cleanNow();
    Q_INVOKABLE void setMediaDirectory(const QUrl &url);
    Q_INVOKABLE void resetMediaDirectory();
    Q_INVOKABLE void setCacheCleanup(bool enabled, int days);
    Q_INVOKABLE void cleanCache();
    Q_INVOKABLE void setKeepTorrents(bool keep);

signals:
    void catalogChanged();
    void featuredChanged();
    void discoveryChanged();
    void libraryChanged();
    void tasksChanged();
    void detailChanged();
    void statusChanged();
    void storageChanged();
    void windowRevealed();

private:
    using EpisodeList = QList<Episode>;
    using EpisodeCallback = std::function<void(EpisodeList, QString)>;
    struct SourceResult {
        QList<Release> releases;
        QString error;
        bool truncated = false;
    };
    using SourceCallback = std::function<void(const SourceResult &)>;
    using SourceKey = QPair<int, int>;
    enum class DownloadReason { Subscription, Reservation, Manual };
    void setNotice(const QString &text);
    void notifyLibrary();
    void requestCards(const QString &key, bool calendar, const QString &keyword = {}, bool manual = false);
    void arrangeCards();
    void saveDiscoveryOptions();
    void prepareMetadata();
    void fetchMoreMetadata();
    void refreshFeatured(bool manual = false);
    void localizeFeaturedCards();
    void updateEpisodes(int subject, EpisodeCallback callback);
    EpisodeList episodesWithPlaceholders(int subject, EpisodeList listed, int announced) const;
    EpisodeList listedEpisodes() const;
    bool isCacheFresh(const QString &key, qint64 ttlSecs) const;
    std::optional<SourceResult> cachedSource(int subject, int episode = 0) const;
    void refreshDetailSource(int subject, bool silent = false);
    void checkNextDetailEpisode();
    void updateSource(int subject, int episode, SourceCallback callback);
    void startSource(const SourceKey &key);
    void checkNextExactSource();
    std::optional<Release> detailRelease(int episode) const;
    void queueSource(const QVariantMap &card);
    void pollNext();
    void finishPoll(int subject);
    void evaluate(const QVariantMap &card, const EpisodeList &known, const QList<Release> &releases, bool sourceTruncated);
    void fulfillReservations(const QVariantMap &card, const SourceResult &source);
    void checkReservation(const QVariantMap &card, int episode);
    void addCandidate(const QVariantMap &card, const Release &release, DownloadReason reason);
    void updateProgress();
    void storeWatch();
    void revealWindow();
    void cleanCache(int days);
    void enqueueTask(const QVariantMap &task);

    QString directory_;
    Player *player_;
    CoverCache *coverCache_ = nullptr;
    Library library_;
    Catalog catalog_;
    Downloader downloader_;
    QTimer scheduler_;
    QTimer cacheStatsTimer_;
    QSystemTrayIcon tray_;
    QPointer<QWindow> window_;
    QVariantList cards_;
    QVariantList rawCards_;
    QVariantList featured_;
    QString featuredStatus_;
    QString discoveryMode_ = QStringLiteral("grid");
    QString sortMode_ = QStringLiteral("popularity");
    QVariantMap discoveryFilters_;
    QString filterError_;
    bool calendarMode_ = true;
    bool featuredLoading_ = false;
    QDateTime featuredLastAttempt_;
    QDateTime featuredUpdated_;
    QHash<int, QVariantMap> metadata_;
    QSet<int> metadataRequested_;
    QHash<int, QDateTime> metadataRetryAfter_;
    QQueue<int> metadataQueue_;
    int pendingMetadata_ = 0;
    QTimer discoveryUpdate_;
    QVariantMap detail_;
    EpisodeList currentEpisodes_;
    QHash<int, QList<EpisodeCallback>> episodeRequests_;
    int announcedEpisodes_ = 0;
    SourceResult currentSource_;
    QHash<int, SourceResult> currentExactSources_;
    QHash<SourceKey, QList<SourceCallback>> sourceRequests_;
    QQueue<SourceKey> exactRequests_;
    int detailSourceGeneration_ = 0;
    bool checkingDetailSource_ = false;
    bool detailExactActive_ = false;
    bool exactSourceActive_ = false;
    QHash<int, QString> sourceStatus_;
    QHash<SourceKey, QString> episodeErrors_;
    QHash<QString, QVariantMap> taskStatus_;
    QQueue<QVariantMap> polls_;
    QSet<int> scheduled_;
    QHash<SourceKey, DownloadReason> fetching_;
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
