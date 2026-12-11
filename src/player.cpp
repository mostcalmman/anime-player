#include "player.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFontMetricsF>
#include <QLibrary>
#include <QOpenGLContext>
#include <QOpenGLFramebufferObject>
#include <QOpenGLFunctions>
#include <QPainter>
#include <QPainterPath>
#include <QQuickOpenGLUtils>
#include <QVariantMap>
#include <QXmlStreamReader>

#include <mpv/client.h>
#include <mpv/render_gl.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <initializer_list>

namespace {
constexpr double commentLifetime = 5.5;
constexpr int commentLaneCount = 12;
constexpr int bottomLaneCount = 3;

QString localPath(const QUrl &file) {
    if (!file.isLocalFile()) return {};
    const QFileInfo info(file.toLocalFile());
    return info.isFile() && info.isReadable() ? info.canonicalFilePath() : QString();
}

bool subtitleFile(const QString &path) {
    static const QStringList formats{QStringLiteral("ass"), QStringLiteral("ssa"), QStringLiteral("srt"),
                                     QStringLiteral("vtt"), QStringLiteral("webvtt")};
    return formats.contains(QFileInfo(path).suffix().toLower());
}

void *getProcAddress(void *, const char *name) {
    auto *context = QOpenGLContext::currentContext();
    return context ? reinterpret_cast<void *>(context->getProcAddress(QByteArray(name))) : nullptr;
}

const mpv_node *field(const mpv_node &node, const char *name) {
    if (node.format != MPV_FORMAT_NODE_MAP || !node.u.list) return nullptr;
    const auto *list = node.u.list;
    for (int index = 0; index < list->num; ++index) {
        if (qstrcmp(list->keys[index], name) == 0) return &list->values[index];
    }
    return nullptr;
}

QString nodeString(const mpv_node *node) {
    return node && node->format == MPV_FORMAT_STRING ? QString::fromUtf8(node->u.string) : QString();
}

bool nodeFlag(const mpv_node *node) {
    return node && node->format == MPV_FORMAT_FLAG && node->u.flag != 0;
}
}

class MpvSession {
public:
    MpvSession();
    ~MpvSession();

    int command(std::initializer_list<QByteArray> args) const;
    QString errorText(int code) const;

    mpv_handle *handle = nullptr;
    QString error;

    decltype(&mpv_wait_event) waitEvent = nullptr;
    decltype(&mpv_get_property) getProperty = nullptr;
    decltype(&mpv_free_node_contents) freeNode = nullptr;
    decltype(&mpv_render_context_create) createRender = nullptr;
    decltype(&mpv_render_context_set_update_callback) setUpdate = nullptr;
    decltype(&mpv_render_context_update) renderUpdate = nullptr;
    decltype(&mpv_render_context_render) renderFrame = nullptr;
    decltype(&mpv_render_context_free) freeRender = nullptr;

private:
    template<typename Function>
    bool resolve(Function &function, const char *name) {
        function = reinterpret_cast<Function>(library_.resolve(name));
        if (function) return true;
        error = QStringLiteral("libmpv 缺少接口 %1").arg(QString::fromLatin1(name));
        return false;
    }

    QLibrary library_;
    decltype(&mpv_command) command_ = nullptr;
    decltype(&mpv_terminate_destroy) destroy_ = nullptr;
    decltype(&mpv_error_string) errorString_ = nullptr;
};

MpvSession::MpvSession() {
#ifdef Q_OS_WIN
    library_.setFileName(QDir(QCoreApplication::applicationDirPath()).filePath(QStringLiteral("libmpv-2.dll")));
#else
    library_.setFileNameAndVersion(QStringLiteral("mpv"), 2);
#endif
    if (!library_.load()) {
        error = QStringLiteral("无法载入 libmpv：%1").arg(library_.errorString());
        return;
    }

    decltype(&mpv_create) create = nullptr;
    decltype(&mpv_initialize) initialize = nullptr;
    decltype(&mpv_set_option_string) setOption = nullptr;
    decltype(&mpv_observe_property) observe = nullptr;
    if (!resolve(create, "mpv_create") || !resolve(initialize, "mpv_initialize") ||
        !resolve(setOption, "mpv_set_option_string") || !resolve(destroy_, "mpv_terminate_destroy") ||
        !resolve(command_, "mpv_command") || !resolve(observe, "mpv_observe_property") ||
        !resolve(errorString_, "mpv_error_string") || !resolve(waitEvent, "mpv_wait_event") ||
        !resolve(getProperty, "mpv_get_property") || !resolve(freeNode, "mpv_free_node_contents") ||
        !resolve(createRender, "mpv_render_context_create") ||
        !resolve(setUpdate, "mpv_render_context_set_update_callback") ||
        !resolve(renderUpdate, "mpv_render_context_update") ||
        !resolve(renderFrame, "mpv_render_context_render") || !resolve(freeRender, "mpv_render_context_free")) {
        return;
    }
    handle = create();
    if (!handle) {
        error = QStringLiteral("无法创建播放器");
        return;
    }
    const std::pair<const char *, const char *> options[] = {
        {"config", "no"}, {"load-scripts", "no"}, {"terminal", "no"},
        {"vo", "libmpv"}, {"hwdec", "auto-safe"}, {"idle", "yes"},
        {"keep-open", "no"}, {"ytdl", "no"}, {"autoload-files", "no"},
        {"sub-auto", "no"}, {"cache-on-disk", "no"}
    };
    for (const auto &[key, value] : options) {
        setOption(handle, key, value);
    }
    const int result = initialize(handle);
    if (result < 0) {
        error = QStringLiteral("无法初始化播放器：%1").arg(errorText(result));
        destroy_(handle);
        handle = nullptr;
        return;
    }
    observe(handle, 1, "time-pos", MPV_FORMAT_DOUBLE);
    observe(handle, 2, "duration", MPV_FORMAT_DOUBLE);
    observe(handle, 3, "pause", MPV_FORMAT_FLAG);
    observe(handle, 4, "speed", MPV_FORMAT_DOUBLE);
    observe(handle, 5, "sid", MPV_FORMAT_NODE);
    observe(handle, 6, "track-list", MPV_FORMAT_NODE);
}

MpvSession::~MpvSession() {
    if (handle) destroy_(handle);
}

int MpvSession::command(std::initializer_list<QByteArray> args) const {
    if (!handle) return MPV_ERROR_UNINITIALIZED;
    QList<const char *> items;
    items.reserve(qsizetype(args.size()) + 1);
    for (const auto &arg : args) items.append(arg.constData());
    items.append(nullptr);
    return command_(handle, items.data());
}

QString MpvSession::errorText(int code) const {
    return errorString_ ? QString::fromUtf8(errorString_(code)) : QString::number(code);
}

Player::Player(QObject *parent) : QObject(parent), session_(std::make_shared<MpvSession>()) {
    error_ = session_->error;
    timer_.setInterval(100);
    connect(&timer_, &QTimer::timeout, this, &Player::poll);
}

Player::~Player() = default;

void Player::setError(QString error) {
    if (error_ == error) return;
    error_ = std::move(error);
    emit errorChanged();
}

void Player::setReady(bool ready) {
    if (ready_ == ready) return;
    ready_ = ready;
    emit readyChanged();
}

void Player::updatePosition(double position) {
    if (!std::isfinite(position) || qFuzzyCompare(position_ + 1, position + 1)) return;
    position_ = position;
    emit positionChanged();
}

void Player::updateDuration(double duration) {
    if (!std::isfinite(duration) || qFuzzyCompare(duration_ + 1, duration + 1)) return;
    duration_ = duration;
    emit durationChanged();
}

bool Player::open(const QUrl &file, double resumePosition) {
    if (!session_->handle) {
        setError(session_->error);
        return false;
    }
    const auto path = localPath(file);
    if (path.isEmpty()) {
        setError(QStringLiteral("无法读取所选本地视频"));
        return false;
    }
    const int result = session_->command({"loadfile", path.toUtf8(), "replace"});
    if (result < 0) {
        setError(QStringLiteral("无法打开视频：%1").arg(session_->errorText(result)));
        return false;
    }
    setError({});
    ended_ = false;
    setReady(false);
    updatePosition(0);
    updateDuration(0);
    if (!subtitleTracks_.isEmpty()) {
        subtitleTracks_.clear();
        emit subtitleTracksChanged();
    }
    if (subtitleTrack_ != -1) {
        subtitleTrack_ = -1;
        emit subtitleTrackChanged();
    }
    entryId_ = -1;
    resumePosition_ = std::isfinite(resumePosition) ? std::max(0.0, resumePosition) : 0;
    if (!danmaku_.isEmpty()) {
        danmaku_.clear();
        emit danmakuChanged();
    }
    if (mediaPath_ != path) {
        mediaPath_ = path;
        emit mediaPathChanged();
    }
    timer_.start(33);
    setPaused(false);
    return true;
}

void Player::clearMedia() {
    timer_.stop();
    ended_ = false;
    setReady(false);
    if (!paused_) {
        paused_ = true;
        emit pausedChanged();
    }
    if (!mediaPath_.isEmpty()) {
        mediaPath_.clear();
        emit mediaPathChanged();
    }
    entryId_ = -1;
    updatePosition(0);
    updateDuration(0);
    if (!subtitleTracks_.isEmpty()) {
        subtitleTracks_.clear();
        emit subtitleTracksChanged();
    }
    if (subtitleTrack_ != -1) {
        subtitleTrack_ = -1;
        emit subtitleTrackChanged();
    }
    if (!danmaku_.isEmpty()) {
        danmaku_.clear();
        emit danmakuChanged();
    }
}

void Player::stop() {
    session_->command({"stop"});
    clearMedia();
}

void Player::setPaused(bool paused) {
    if (!paused && ended_) {
        open(QUrl::fromLocalFile(mediaPath_));
        return;
    }
    if (mediaPath_.isEmpty() || session_->command({"set", "pause", paused ? "yes" : "no"}) < 0) return;
    if (paused_ != paused) {
        paused_ = paused;
        emit pausedChanged();
    }
}

void Player::setSpeed(double speed) {
    if (!std::isfinite(speed)) return;
    speed = std::clamp(speed, 0.5, 2.0);
    if (session_->command({"set", "speed", QByteArray::number(speed, 'f', 3)}) < 0) return;
    if (!qFuzzyCompare(speed_, speed)) {
        speed_ = speed;
        emit speedChanged();
    }
}

void Player::seek(double seconds) {
    if ((!ready_ && !ended_) || !std::isfinite(seconds)) return;
    seconds = std::max(0.0, seconds);
    if (duration_ > 0) seconds = std::min(seconds, duration_);
    if (ended_) {
        open(QUrl::fromLocalFile(mediaPath_), seconds);
        return;
    }
    session_->command({"seek", QByteArray::number(seconds, 'f', 3), "absolute+exact"});
}

bool Player::loadSubtitle(const QUrl &file) {
    if (!ready_) return false;
    const auto path = localPath(file);
    if (path.isEmpty() || !subtitleFile(path)) {
        setError(QStringLiteral("请选择 ASS、SSA、SRT 或 WebVTT 字幕文件"));
        return false;
    }
    const int result = session_->command({"sub-add", path.toUtf8(), "select"});
    if (result < 0) {
        setError(QStringLiteral("无法加载字幕：%1").arg(session_->errorText(result)));
        return false;
    }
    setError({});
    return true;
}

void Player::setSubtitleTrack(int id) {
    if (!ready_) return;
    session_->command({"set", "sid", id < 0 ? QByteArray("no") : QByteArray::number(id)});
}

void Player::observeSubtitles() {
    mpv_node tracks{};
    if (session_->getProperty(session_->handle, "track-list", MPV_FORMAT_NODE, &tracks) < 0) return;
    QVariantList subtitles;
    if (tracks.format == MPV_FORMAT_NODE_ARRAY && tracks.u.list) {
        const auto *list = tracks.u.list;
        for (int index = 0; index < list->num; ++index) {
            const auto &item = list->values[index];
            if (nodeString(field(item, "type")) != QStringLiteral("sub")) continue;
            const auto *id = field(item, "id");
            if (!id || id->format != MPV_FORMAT_INT64) continue;
            const auto title = nodeString(field(item, "title"));
            const auto language = nodeString(field(item, "lang"));
            const auto label = title.isEmpty() ? language : title;
            subtitles.append(QVariantMap{
                {QStringLiteral("id"), int(id->u.int64)},
                {QStringLiteral("title"), label.isEmpty() ? QStringLiteral("字幕 %1").arg(id->u.int64) : label},
                {QStringLiteral("external"), nodeFlag(field(item, "external"))}
            });
        }
    }
    session_->freeNode(&tracks);
    if (subtitles != subtitleTracks_) {
        subtitleTracks_ = std::move(subtitles);
        emit subtitleTracksChanged();
    }
}

void Player::poll() {
    if (!session_->handle) return;
    for (;;) {
        const auto *event = session_->waitEvent(session_->handle, 0);
        if (!event || event->event_id == MPV_EVENT_NONE) return;
        if (event->event_id == MPV_EVENT_START_FILE && !mediaPath_.isEmpty()) {
            entryId_ = static_cast<const mpv_event_start_file *>(event->data)->playlist_entry_id;
        } else if (event->event_id == MPV_EVENT_FILE_LOADED && !mediaPath_.isEmpty()) {
            setReady(true);
            observeSubtitles();
            autoloadSubtitles();
            autoloadDanmaku();
            if (resumePosition_ > 0) seek(resumePosition_);
        } else if (event->event_id == MPV_EVENT_END_FILE && !mediaPath_.isEmpty()) {
            const auto *finished = static_cast<const mpv_event_end_file *>(event->data);
            if (finished->playlist_entry_id != entryId_) continue;
            if (finished->reason == MPV_END_FILE_REASON_EOF) {
                const auto endedPath = mediaPath_;
                ended_ = true;
                setReady(false);
                if (!paused_) {
                    paused_ = true;
                    emit pausedChanged();
                }
                timer_.stop();
                emit playbackEnded(endedPath);
                return;
            } else if (finished->reason == MPV_END_FILE_REASON_ERROR) {
                setError(QStringLiteral("播放失败：%1").arg(session_->errorText(finished->error)));
                clearMedia();
            }
        } else if (event->event_id == MPV_EVENT_PROPERTY_CHANGE && !mediaPath_.isEmpty()) {
            const auto *property = static_cast<const mpv_event_property *>(event->data);
            if (!property->data) continue;
            switch (event->reply_userdata) {
            case 1:
                if (ready_) updatePosition(*static_cast<const double *>(property->data));
                break;
            case 2:
                updateDuration(*static_cast<const double *>(property->data));
                break;
            case 3: {
                const bool paused = *static_cast<const int *>(property->data) != 0;
                if (paused_ != paused) {
                    paused_ = paused;
                    emit pausedChanged();
                }
                break;
            }
            case 4: {
                const double speed = *static_cast<const double *>(property->data);
                if (!qFuzzyCompare(speed_, speed)) {
                    speed_ = speed;
                    emit speedChanged();
                }
                break;
            }
            case 5: {
                const auto &sid = *static_cast<const mpv_node *>(property->data);
                const int id = sid.format == MPV_FORMAT_INT64 ? int(sid.u.int64) : -1;
                if (subtitleTrack_ != id) {
                    subtitleTrack_ = id;
                    emit subtitleTrackChanged();
                }
                break;
            }
            case 6:
                observeSubtitles();
                break;
            }
        }
    }
}

bool Player::loadDanmaku(const QUrl &file) {
    const auto path = localPath(file);
    QFile source(path);
    constexpr qint64 maximumBytes = 8 * 1024 * 1024;
    if (path.isEmpty() || !source.open(QIODevice::ReadOnly) || source.size() > maximumBytes) {
        setError(QStringLiteral("无法读取弹幕 XML，文件上限为 8 MiB"));
        return false;
    }
    const auto data = source.read(maximumBytes + 1);
    if (data.size() > maximumBytes) {
        setError(QStringLiteral("弹幕 XML 超过 8 MiB"));
        return false;
    }

    QXmlStreamReader xml(data);
    QList<Comment> result;
    while (!xml.atEnd()) {
        const auto token = xml.readNext();
        if (token == QXmlStreamReader::DTD) {
            xml.raiseError(QStringLiteral("弹幕 XML 不支持 DTD"));
            break;
        }
        if (!xml.isStartElement() || xml.name() != QStringLiteral("d")) continue;
        const auto fields = xml.attributes().value(QStringLiteral("p")).toString().split(u',');
        const auto caption = xml.readElementText().simplified().left(160);
        if (fields.size() < 4 || caption.isEmpty() || result.size() >= 50000) continue;
        bool timeOk = false;
        const double time = fields[0].toDouble(&timeOk);
        const int mode = fields[1].toInt();
        if (!timeOk || !std::isfinite(time) || time < 0 || mode < 1 || mode > 6) continue;
        bool colorOk = false;
        const auto color = fields[3].toUInt(&colorOk);
        result.append({time, mode, std::clamp(fields[2].toInt(), 12, 32), -1,
                       colorOk ? QColor::fromRgb(color & 0xffffff) : QColor(Qt::white), caption});
    }
    if (xml.hasError() || result.isEmpty()) {
        setError(QStringLiteral("弹幕 XML 中没有可用的普通弹幕"));
        return false;
    }
    std::stable_sort(result.begin(), result.end(), [](const auto &left, const auto &right) {
        return left.time < right.time;
    });
    std::array<double, commentLaneCount> available{};
    std::array<double, bottomLaneCount> bottomAvailable{};
    for (auto &comment : result) {
        auto assign = [&comment](auto &lanes) {
            const auto lane = std::find_if(lanes.begin(), lanes.end(), [&comment](double freeAt) {
                return freeAt <= comment.time;
            });
            if (lane == lanes.end()) return;
            comment.lane = int(lane - lanes.begin());
            *lane = comment.time + commentLifetime;
        };
        if (comment.mode == 4) assign(bottomAvailable);
        else assign(available);
    }
    danmaku_ = std::move(result);
    emit danmakuChanged();
    setError({});
    return true;
}

void Player::autoloadSubtitles() {
    const QFileInfo media(mediaPath_);
    const auto stem = media.completeBaseName();
    const auto files = media.dir().entryInfoList(QDir::Files | QDir::Readable, QDir::Name);
    QStringList exact;
    QStringList languageCompanions;
    for (const auto &file : files) {
        if (!subtitleFile(file.fileName())) continue;
        const auto suffix = file.completeBaseName();
        if (suffix.compare(stem, Qt::CaseInsensitive) == 0) {
            exact.append(file.absoluteFilePath());
        } else if (suffix.startsWith(stem + u'.', Qt::CaseInsensitive)) {
            languageCompanions.append(file.absoluteFilePath());
        }
    }
    exact.append(languageCompanions);
    bool first = true;
    for (const auto &subtitle : exact.sliced(0, std::min<qsizetype>(exact.size(), 12))) {
        const int result = session_->command({"sub-add", subtitle.toUtf8(), first ? "select" : "auto"});
        if (result >= 0) first = false;
    }
}

void Player::autoloadDanmaku() {
    const QFileInfo media(mediaPath_);
    const auto candidate = media.dir().filePath(media.completeBaseName() + QStringLiteral(".xml"));
    if (QFileInfo(candidate).isFile()) loadDanmaku(QUrl::fromLocalFile(candidate));
}

class MpvRenderer final : public QQuickFramebufferObject::Renderer {
public:
    explicit MpvRenderer(VideoSurface *surface)
        : notifier_(std::make_shared<Notifier>()) {
        notifier_->surface = surface;
    }

    ~MpvRenderer() override { free(); }

    void synchronize(QQuickFramebufferObject *object) override {
        auto *surface = static_cast<VideoSurface *>(object);
        Player *player = surface->player();
        const auto session = player ? player->session_ : nullptr;
        if (session_ != session) {
            free();
            session_ = session;
            attempted_ = false;
        }
        player_ = player;
    }

    QOpenGLFramebufferObject *createFramebufferObject(const QSize &size) override {
        return new QOpenGLFramebufferObject(size, QOpenGLFramebufferObject::NoAttachment);
    }

    void render() override {
        QQuickOpenGLUtils::resetOpenGLState();
        if (auto *gl = QOpenGLContext::currentContext()) {
            gl->functions()->glDisable(GL_SCISSOR_TEST);
        }
        if (session_ && session_->handle && !context_ && !attempted_) {
            attempted_ = true;
            mpv_opengl_init_params gl{getProcAddress, nullptr};
            mpv_render_param options[] = {
                {MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_OPENGL)},
                {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &gl},
                {MPV_RENDER_PARAM_INVALID, nullptr}
            };
            const int result = session_->createRender(&context_, session_->handle, options);
            if (result >= 0) {
                session_->setUpdate(context_, frameRequested, this);
            } else if (auto *application = QCoreApplication::instance()) {
                const auto player = player_;
                const auto error = QStringLiteral("无法创建 OpenGL 播放画面：%1").arg(session_->errorText(result));
                QMetaObject::invokeMethod(application, [player, error] {
                    if (player) player->setError(error);
                }, Qt::QueuedConnection);
            }
        }
        if (context_) {
            const auto *fbo = framebufferObject();
            const auto size = fbo->size();
            mpv_opengl_fbo target{int(fbo->handle()), size.width(), size.height(), 0};
            int flip = 0;
            int block = 0;
            mpv_render_param options[] = {
                {MPV_RENDER_PARAM_OPENGL_FBO, &target},
                {MPV_RENDER_PARAM_FLIP_Y, &flip},
                {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &block},
                {MPV_RENDER_PARAM_INVALID, nullptr}
            };
            session_->renderUpdate(context_);
            session_->renderFrame(context_, options);
        } else if (auto *gl = QOpenGLContext::currentContext()) {
            gl->functions()->glClearColor(0, 0, 0, 1);
            gl->functions()->glClear(GL_COLOR_BUFFER_BIT);
        }
        QQuickOpenGLUtils::resetOpenGLState();
    }

private:
    struct Notifier {
        QPointer<VideoSurface> surface;
        std::atomic<bool> queued{false};
    };

    static void frameRequested(void *opaque) {
        const auto *renderer = static_cast<const MpvRenderer *>(opaque);
        auto state = renderer->notifier_;
        auto *application = QCoreApplication::instance();
        if (!application || state->queued.exchange(true)) return;
        QMetaObject::invokeMethod(application, [state] {
            state->queued = false;
            if (state->surface) state->surface->update();
        }, Qt::QueuedConnection);
    }

    void free() {
        if (!context_) return;
        session_->setUpdate(context_, nullptr, nullptr);
        session_->freeRender(context_);
        context_ = nullptr;
    }

    std::shared_ptr<MpvSession> session_;
    std::shared_ptr<Notifier> notifier_;
    QPointer<Player> player_;
    mpv_render_context *context_ = nullptr;
    bool attempted_ = false;
};

VideoSurface::VideoSurface(QQuickItem *parent) : QQuickFramebufferObject(parent) {}
void VideoSurface::setPlayer(Player *player) {
    if (player_ == player) return;
    player_ = player;
    emit playerChanged();
    update();
}

QQuickFramebufferObject::Renderer *VideoSurface::createRenderer() const {
    return new MpvRenderer(const_cast<VideoSurface *>(this));
}

DanmakuOverlay::DanmakuOverlay(QQuickItem *parent) : QQuickPaintedItem(parent) {
    setAntialiasing(true);
}
void DanmakuOverlay::setPlayer(Player *player) {
    if (player_ == player) return;
    if (player_) disconnect(player_, nullptr, this, nullptr);
    player_ = player;
    if (player_) {
        connect(player_, &Player::positionChanged, this, [this] { update(); });
        connect(player_, &Player::danmakuChanged, this, [this] { update(); });
        connect(player_, &Player::readyChanged, this, [this] { update(); });
    }
    emit playerChanged();
    update();
}

void DanmakuOverlay::setTimeOffset(double seconds) {
    if (!std::isfinite(seconds) || qFuzzyCompare(timeOffset_ + 1, seconds + 1)) return;
    timeOffset_ = seconds;
    emit timeOffsetChanged();
    update();
}

void DanmakuOverlay::paint(QPainter *painter) {
    if (!player_ || !player_->ready_ || player_->danmaku_.isEmpty() || width() < 80 || height() < 90) return;
    constexpr int laneHeight = 34;
    const double time = player_->position_ - timeOffset_;
    const int lanes = std::clamp(int(height() * 0.56) / laneHeight, 1, commentLaneCount);
    const int bottomLanes = std::clamp(int(height() * 0.2) / laneHeight, 1, bottomLaneCount);
    const auto &items = player_->danmaku_;
    auto entry = std::lower_bound(items.cbegin(), items.cend(), time - commentLifetime,
                                  [](const auto &item, double start) { return item.time < start; });
    for (; entry != items.cend() && entry->time <= time; ++entry) {
        const bool bottom = entry->mode == 4;
        if (entry->lane < 0 || entry->lane >= (bottom ? bottomLanes : lanes)) continue;
        const double age = (time - entry->time) / commentLifetime;
        auto font = painter->font();
        font.setPixelSize(entry->size);
        font.setBold(true);
        const double textWidth = QFontMetricsF(font).horizontalAdvance(entry->text);
        qreal x = (width() - textWidth) / 2;
        if (entry->mode <= 3) x = width() - age * (width() + textWidth);
        if (entry->mode == 6) x = -textWidth + age * (width() + textWidth);
        const qreal y = bottom ? height() - 30 - entry->lane * laneHeight :
                                 8 + entry->lane * laneHeight + entry->size;
        QPainterPath path;
        path.addText(QPointF(x, y), font, entry->text);
        painter->strokePath(path, QPen(QColor(0, 0, 0, 215), 2.4, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        painter->fillPath(path, entry->color);
    }
}
