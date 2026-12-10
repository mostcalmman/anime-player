#pragma once

#include <QDateTime>
#include <QList>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QObject>
#include <QUrl>
#include <QVariantList>
#include <functional>
#include <optional>

struct Episode {
    int id = 0;
    int number = 0;
    QString title;
    QDate airDate;
};

struct Release {
    int subject = 0;
    int episode = 0;
    int height = 0;
    int language = 0;
    QDateTime published;
    QUrl url;
    QString title;
};

QList<Release> readFeed(const QByteArray &xml, int expectedSubject, QString *error = nullptr, int *itemCount = nullptr);
std::optional<Release> bestRelease(const QList<Release> &entries, int episode);
QVariantMap subjectCard(const QJsonObject &subject);
bool isVideo(const QString &path);
bool isSubtitle(const QString &path);

class Catalog final : public QObject {
    Q_OBJECT
public:
    using Reply = std::function<void(QByteArray, QString)>;
    explicit Catalog(QObject *parent = nullptr);
    void calendar(Reply callback);
    void featured(Reply callback);
    void search(const QString &keyword, Reply callback);
    void subject(int subject, Reply callback);
    void episodes(int subject, Reply callback);
    void feed(int subject, Reply callback, int episode = 0);
    void torrent(const QUrl &url, Reply callback);
private:
    void episodePage(int subject, int totalOffset, QJsonArray episodes, Reply callback);
    void request(const QUrl &url, QByteArray post, qsizetype limit, Reply callback);
    QNetworkAccessManager network_;
};
