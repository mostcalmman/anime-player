#pragma once
#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QQueue>
#include <QThread>
#include <QTimer>
#include <memory>

namespace libtorrent { struct session; }

class Downloader final : public QObject {
    Q_OBJECT
public:
    enum class Network { Normal, Loopback };
    static constexpr int kMaxConcurrent = 8;
    explicit Downloader(QString stateDirectory, QString mediaDirectory, QObject *parent = nullptr,
                        Network network = Network::Normal);
    ~Downloader() override;
    static QString inspect(const QByteArray &data, QString *error);
    bool saveSeed(const QString &hash, const QByteArray &data, const QString &seedFolder = {});
    void removeSeed(const QString &hash, const QString &seedFolder);
    void enqueue(const QString &hash, const QString &destination = {}, const QString &seedFolder = {});
    void cancel(const QString &hash);
    void shutdown();
    bool busy() const;
    QString root() const { return mediaDirectory_; }
signals:
    void progress(QString hash, double percent, QString status);
    void completed(QString hash, QString path);
    void failed(QString hash, QString reason);
    void idle();
private:
    struct Job {
        QString hash;
        QString destination;
        QString seedFolder;
    };
    struct Work;
    void next();
    void tick();
    void closeSession();
    void settle(Work &work);
    void finishTask(const QString &hash);
    void failTask(const QString &hash, const QString &reason);
    QString stateFile(const QString &hash, const QString &extension, const QString &seedFolder = {}) const;
    QString stateDirectory_;
    QString mediaDirectory_;
    QQueue<Job> queue_;
    std::unique_ptr<libtorrent::session> session_;
    QHash<QString, std::shared_ptr<Work>> active_;
    QThread *closing_ = nullptr;
    QTimer timer_;
    bool starting_ = false;
    bool quitting_ = false;
    Network network_;
};
