#pragma once

#include <QColor>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QQuickFramebufferObject>
#include <QQuickPaintedItem>
#include <QTimer>
#include <QUrl>
#include <QVariantList>
#include <memory>

class MpvSession;
class MpvRenderer;

class Player final : public QObject {
    Q_OBJECT
    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(double duration READ duration NOTIFY durationChanged)
    Q_PROPERTY(bool paused READ paused WRITE setPaused NOTIFY pausedChanged)
    Q_PROPERTY(double speed READ speed WRITE setSpeed NOTIFY speedChanged)
    Q_PROPERTY(QString mediaPath READ mediaPath NOTIFY mediaPathChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(QVariantList subtitleTracks READ subtitleTracks NOTIFY subtitleTracksChanged)
    Q_PROPERTY(int subtitleTrack READ subtitleTrack WRITE setSubtitleTrack NOTIFY subtitleTrackChanged)
    Q_PROPERTY(bool hasDanmaku READ hasDanmaku NOTIFY danmakuChanged)
public:
    explicit Player(QObject *parent = nullptr);
    ~Player() override;

    double position() const { return position_; }
    double duration() const { return duration_; }
    bool paused() const { return paused_; }
    double speed() const { return speed_; }
    QString mediaPath() const { return mediaPath_; }
    bool ready() const { return ready_; }
    QString error() const { return error_; }
    QVariantList subtitleTracks() const { return subtitleTracks_; }
    int subtitleTrack() const { return subtitleTrack_; }
    bool hasDanmaku() const { return !danmaku_.isEmpty(); }

    Q_INVOKABLE bool open(const QUrl &file, double resumePosition = 0);
    Q_INVOKABLE void stop();
    Q_INVOKABLE void togglePause() { setPaused(!paused_); }
    Q_INVOKABLE void seek(double seconds);
    Q_INVOKABLE bool loadSubtitle(const QUrl &file);
    Q_INVOKABLE bool loadDanmaku(const QUrl &file);

    void setPaused(bool paused);
    void setSpeed(double speed);
    void setSubtitleTrack(int id);

signals:
    void positionChanged();
    void durationChanged();
    void pausedChanged();
    void speedChanged();
    void mediaPathChanged();
    void readyChanged();
    void errorChanged();
    void subtitleTracksChanged();
    void subtitleTrackChanged();
    void danmakuChanged();
    void playbackEnded(QString path);

private:
    friend class VideoSurface;
    friend class MpvRenderer;
    friend class DanmakuOverlay;

    struct Comment {
        double time;
        int mode;
        int size;
        int lane;
        QColor color;
        QString text;
    };

    void poll();
    void setError(QString error);
    void setReady(bool ready);
    void updatePosition(double position);
    void updateDuration(double duration);
    void clearMedia();
    void observeSubtitles();
    void autoloadSubtitles();
    void autoloadDanmaku();

    std::shared_ptr<MpvSession> session_;
    QTimer timer_;
    QString mediaPath_;
    QString error_;
    QVariantList subtitleTracks_;
    QList<Comment> danmaku_;
    double position_ = 0;
    double duration_ = 0;
    double speed_ = 1;
    double resumePosition_ = 0;
    int subtitleTrack_ = -1;
    qint64 entryId_ = -1;
    bool ready_ = false;
    bool paused_ = true;
    bool ended_ = false;
};

class VideoSurface : public QQuickFramebufferObject {
    Q_OBJECT
    Q_PROPERTY(Player *player READ player WRITE setPlayer NOTIFY playerChanged)
public:
    explicit VideoSurface(QQuickItem *parent = nullptr);
    Player *player() const { return player_.data(); }
    void setPlayer(Player *player);

    Renderer *createRenderer() const override;

signals:
    void playerChanged();

private:
    QPointer<Player> player_;
};

class DanmakuOverlay : public QQuickPaintedItem {
    Q_OBJECT
    Q_PROPERTY(Player *player READ player WRITE setPlayer NOTIFY playerChanged)
    Q_PROPERTY(double timeOffset READ timeOffset WRITE setTimeOffset NOTIFY timeOffsetChanged)
public:
    explicit DanmakuOverlay(QQuickItem *parent = nullptr);
    Player *player() const { return player_.data(); }
    void setPlayer(Player *player);
    double timeOffset() const { return timeOffset_; }
    void setTimeOffset(double seconds);
    void paint(QPainter *painter) override;

signals:
    void playerChanged();
    void timeOffsetChanged();

private:
    QPointer<Player> player_;
    double timeOffset_ = 0;
};
