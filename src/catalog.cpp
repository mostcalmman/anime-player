#include "catalog.h"

#include <QCoreApplication>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonArray>
#include <QJsonObject>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSet>
#include <QUrlQuery>
#include <QXmlStreamReader>
#include <algorithm>
#include <memory>
#include <tuple>

namespace {
bool torrentUrl(const QUrl &url) {
    return url.scheme() == QStringLiteral("https") &&
           (url.host() == QStringLiteral("anibt.net") || url.host() == QStringLiteral("www.anibt.net")) &&
           url.path().startsWith(QStringLiteral("/api/torrent/")) &&
           url.path().endsWith(QStringLiteral(".torrent"));
}

int subtitleLanguage(const QString &value) {
    const auto upper = value.toUpper();
    static const QRegularExpression simplified(QStringLiteral(R"((?:\b(?:CHS|SC|ZHO-HANS)\b|简[中体繁日]|簡[中體繁日]))"));
    static const QRegularExpression traditional(QStringLiteral(R"((?:\b(?:CHT|TC|ZHO-HANT)\b|繁[中体體日]))"));
    if (upper.contains(simplified)) return 2;
    if (upper.contains(traditional)) return 1;
    return 0;
}

bool singleEpisode(const QString &key, int episode) {
    static const QRegularExpression single(QStringLiteral(R"(^(?:E|EP)?0*(\d+)$)"), QRegularExpression::CaseInsensitiveOption);
    const auto match = single.match(key.trimmed());
    return episode > 0 && match.hasMatch() && match.captured(1).toInt() == episode;
}

Release readItem(QXmlStreamReader &xml) {
    Release result;
    QString key, subtitle, languages;
    while (xml.readNextStartElement()) {
        const auto name = xml.name().toString();
        const auto ns = xml.namespaceUri();
        const bool structured = ns == QStringLiteral("https://anibt.net/xmlns/rss/1.0/");
        if (name == QStringLiteral("title") && ns.isEmpty()) {
            result.title = xml.readElementText().trimmed();
        } else if (name == QStringLiteral("pubDate") && ns.isEmpty()) {
            result.published = QDateTime::fromString(xml.readElementText(), Qt::RFC2822Date);
        } else if (name == QStringLiteral("enclosure") && ns.isEmpty()) {
            if (result.url.isEmpty()) result.url = QUrl(xml.attributes().value(QStringLiteral("url")).toString());
            xml.skipCurrentElement();
        } else if (structured && name == QStringLiteral("torrentUrl")) {
            result.url = QUrl(xml.readElementText().trimmed());
        } else if (structured && name == QStringLiteral("bgmId")) {
            result.subject = xml.readElementText().toInt();
        } else if (structured && name == QStringLiteral("episode")) {
            result.episode = xml.readElementText().toInt();
        } else if (structured && name == QStringLiteral("episodeKey")) {
            key = xml.readElementText();
        } else if (structured && name == QStringLiteral("resolution")) {
            auto height = xml.readElementText().toLower().remove(QStringLiteral("p"));
            result.height = height.toInt();
        } else if (structured && name == QStringLiteral("subtitle")) {
            subtitle = xml.readElementText().trimmed().toUpper();
        } else if (structured && (name == QStringLiteral("language") || name == QStringLiteral("languages"))) {
            languages += QStringLiteral(" ") + xml.readElementText(QXmlStreamReader::IncludeChildElements);
        } else {
            xml.skipCurrentElement();
        }
    }
    if (!singleEpisode(key, result.episode)) result.episode = 0;
    static const QRegularExpression raw(QStringLiteral(R"(\bRAW(?:S)?\b)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression leadingGroup(QStringLiteral(R"(^\s*\[[^\]]+\]\s*)"));
    auto releaseTitle = result.title;
    releaseTitle.remove(leadingGroup);
    if (subtitle != QStringLiteral("NONE") && subtitle != QStringLiteral("RAW") && !releaseTitle.contains(raw)) {
        result.language = subtitleLanguage(languages + QStringLiteral(" ") + subtitle + QStringLiteral(" ") + releaseTitle);
    }
    return result;
}

QUrl httpsUrl(const QString &host, const QString &path) {
    QUrl url;
    url.setScheme(QStringLiteral("https"));
    url.setHost(host);
    url.setPath(path);
    return url;
}

bool extensionIn(const QString &path, const QSet<QString> &extensions) {
    return extensions.contains(QFileInfo(path).suffix().toLower());
}
}

QList<Release> readFeed(const QByteArray &payload, int expectedSubject, QString *error, int *itemCount) {
    QXmlStreamReader xml(payload);
    QList<Release> entries;
    int count = 0;
    bool rss = false;
    bool channel = false;
    while (!xml.atEnd()) {
        const auto token = xml.readNext();
        if (token == QXmlStreamReader::DTD) {
            xml.raiseError(QStringLiteral("RSS DTD is not supported"));
            break;
        }
        if (!xml.isStartElement() || !xml.namespaceUri().isEmpty()) continue;
        if (xml.name() == QStringLiteral("rss")) rss = true;
        if (xml.name() == QStringLiteral("channel")) channel = true;
        if (xml.name() == QStringLiteral("item")) {
            ++count;
            auto item = readItem(xml);
            if (item.subject == expectedSubject && item.language > 0 && item.episode > 0 && torrentUrl(item.url))
                entries.append(std::move(item));
        }
    }
    if (itemCount) *itemCount = count;
    if (xml.hasError() || !rss || !channel) {
        if (error) *error = xml.hasError() ? xml.errorString() : QStringLiteral("无法识别 AniBT RSS");
        return {};
    }
    return entries;
}

std::optional<Release> bestRelease(const QList<Release> &entries, int episode) {
    std::optional<Release> winner;
    const auto rank = [](const Release &release) {
        const int resolution = release.height == 1080 ? 2 : release.height == 720 ? 1 : 0;
        return std::make_tuple(release.language, resolution, release.published, release.url.toString());
    };
    for (const auto &entry : entries) {
        if ((episode == 0 || episode == entry.episode) && (!winner || rank(*winner) < rank(entry)))
            winner = entry;
    }
    return winner;
}

QVariantMap subjectCard(const QJsonObject &subject) {
    const auto primary = subject.value(QStringLiteral("name_cn")).toString();
    const auto images = subject.value(QStringLiteral("images")).toObject();
    const auto image = images.value(QStringLiteral("large")).toString();
    const auto score = subject.value(QStringLiteral("rating")).toObject().value(QStringLiteral("score"));
    return {
        {QStringLiteral("id"), subject.value(QStringLiteral("id")).toInt()},
        {QStringLiteral("title"), primary.isEmpty() ? subject.value(QStringLiteral("name")).toString() : primary},
        {QStringLiteral("image"), image.isEmpty() ? images.value(QStringLiteral("medium")).toString() : image},
        {QStringLiteral("score"), score.toDouble()},
        {QStringLiteral("summary"), subject.value(QStringLiteral("summary")).toString()}
    };
}

bool isVideo(const QString &path) {
    static const QSet<QString> extensions{QStringLiteral("mkv"), QStringLiteral("mp4"), QStringLiteral("webm"),
                                           QStringLiteral("mov"), QStringLiteral("m4v"), QStringLiteral("ts"),
                                           QStringLiteral("avi"), QStringLiteral("mpg"), QStringLiteral("mpeg")};
    return extensionIn(path, extensions);
}

bool isSubtitle(const QString &path) {
    static const QSet<QString> extensions{QStringLiteral("ass"), QStringLiteral("ssa"),
                                           QStringLiteral("srt"), QStringLiteral("vtt")};
    return extensionIn(path, extensions);
}

Catalog::Catalog(QObject *parent) : QObject(parent), network_(this) {}
void Catalog::calendar(Reply callback) {
    request(httpsUrl(QStringLiteral("api.bgm.tv"), QStringLiteral("/calendar")), {}, 3 * 1024 * 1024, std::move(callback));
}
void Catalog::featured(Reply callback) {
    request(httpsUrl(QStringLiteral("bgm.tv"), QStringLiteral("/anime")), {}, 2 * 1024 * 1024, std::move(callback));
}
void Catalog::search(const QString &keyword, Reply callback) {
    auto url = httpsUrl(QStringLiteral("api.bgm.tv"), QStringLiteral("/v0/search/subjects"));
    url.setQuery(QStringLiteral("limit=24"));
    const QJsonObject requestBody{
        {QStringLiteral("keyword"), keyword},
        {QStringLiteral("filter"), QJsonObject{{QStringLiteral("type"), QJsonArray{2}}}}
    };
    request(url, QJsonDocument(requestBody).toJson(QJsonDocument::Compact), 3 * 1024 * 1024, std::move(callback));
}
void Catalog::episodes(int subject, Reply callback) {
    episodePage(subject, 0, {}, std::move(callback));
}
void Catalog::episodePage(int subject, int offset, QJsonArray episodes, Reply callback) {
    constexpr int batchSize = 100;
    constexpr int maxEpisodes = 5000;
    auto url = httpsUrl(QStringLiteral("api.bgm.tv"), QStringLiteral("/v0/episodes"));
    url.setQuery(QStringLiteral("subject_id=%1&type=0&limit=%2&offset=%3").arg(subject).arg(batchSize).arg(offset));
    request(url, {}, 1024 * 1024, [this, subject, offset, episodes = std::move(episodes), callback = std::move(callback)](
        QByteArray bytes, QString error) mutable {
        const auto page = QJsonDocument::fromJson(bytes).object();
        if (error.isEmpty() && !page.value("data").isArray()) error = QStringLiteral("无法识别分集数据");
        if (error.isEmpty() && page.value("offset").toInt(offset) != offset) error = QStringLiteral("分集分页异常");
        if (error.isEmpty()) {
            const auto current = page.value("data").toArray();
            for (const auto &entry : current) episodes.append(entry);
            const int next = offset + int(current.size());
            const int total = page.value("total").toInt(next);
            if (!current.isEmpty() && next < total && next < maxEpisodes) {
                episodePage(subject, next, std::move(episodes), std::move(callback));
                return;
            }
        }
        callback(QJsonDocument(QJsonObject{{"data", episodes}}).toJson(QJsonDocument::Compact), error);
    });
}
void Catalog::subject(int subject, Reply callback) {
    request(httpsUrl(QStringLiteral("api.bgm.tv"), QStringLiteral("/v0/subjects/%1").arg(subject)), {},
            1024 * 1024, std::move(callback));
}
void Catalog::feed(int subject, Reply callback, int episode) {
    auto url = httpsUrl(QStringLiteral("anibt.net"), QStringLiteral("/rss/anime.xml"));
    auto query = QStringLiteral("bgmId=%1").arg(subject);
    if (episode > 0) query += QStringLiteral("&episode=%1").arg(episode);
    url.setQuery(query);
    request(url, {}, 5 * 1024 * 1024, std::move(callback));
}
void Catalog::torrent(const QUrl &url, Reply callback) {
    if (!torrentUrl(url)) {
        callback({}, QStringLiteral("无效的种子地址"));
        return;
    }
    request(url, {}, 4 * 1024 * 1024, std::move(callback));
}

void Catalog::request(const QUrl &url, QByteArray post, qsizetype limit, Reply callback) {
    QNetworkRequest options(url);
    options.setTransferTimeout(15000);
    options.setMaximumRedirectsAllowed(3);
    options.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::SameOriginRedirectPolicy);
    options.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("AnimePlayer/%1 (mostcalmman; https://github.com/mostcalmman/anime-player)")
                      .arg(QCoreApplication::applicationVersion()));
    const QByteArray accept = url.host() == QStringLiteral("bgm.tv") ? QByteArray("text/html") :
        QByteArray("application/json, application/rss+xml, application/x-bittorrent, */*");
    options.setRawHeader("Accept", accept);
    QNetworkReply *reply = nullptr;
    if (post.isEmpty()) {
        reply = network_.get(options);
    } else {
        options.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
        reply = network_.post(options, post);
    }
    auto buffer = std::make_shared<QByteArray>();
    auto overflow = std::make_shared<bool>(false);
    connect(reply, &QIODevice::readyRead, this, [reply, buffer, overflow, limit] {
        if (*overflow) return;
        buffer->append(reply->read(limit - buffer->size() + 1));
        if (buffer->size() > limit) {
            *overflow = true;
            reply->abort();
        }
    });
    connect(reply, &QNetworkReply::finished, this, [reply, buffer, overflow, limit, callback = std::move(callback)] {
        const auto error = *overflow ? QStringLiteral("响应超过大小限制") :
                           reply->error() != QNetworkReply::NoError ? reply->errorString() : QString();
        if (error.isEmpty()) buffer->append(reply->read(limit - buffer->size() + 1));
        if (buffer->size() > limit) callback({}, QStringLiteral("响应超过大小限制"));
        else callback(error.isEmpty() ? std::move(*buffer) : QByteArray(), error);
        reply->deleteLater();
    });
}
