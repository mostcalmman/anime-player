#include "featured.h"

#include <QRegularExpression>
#include <QSet>
#include <QUrl>
#include <QXmlStreamReader>

namespace {
QString decodeTitle(QString value) {
    value.replace(QStringLiteral("&nbsp;"), QStringLiteral(" "));
    QXmlStreamReader xml(QStringLiteral("<title>") + value + QStringLiteral("</title>"));
    if (!xml.readNextStartElement()) return value.simplified();
    const auto decoded = xml.readElementText();
    return xml.hasError() ? value.simplified() : decoded.simplified();
}

QString attribute(const QString &tag, const QRegularExpression &pattern) {
    return pattern.match(tag).captured(2);
}
}

QVariantList parseFeaturedAnime(const QByteArray &html) {
    const auto text = QString::fromUtf8(html);
    using Re = QRegularExpression;
    static const Re listPattern(
        QStringLiteral(R"(<ul\b[^>]*\bclass\s*=\s*(["'])[^"']*\bfeaturedItems\b[^"']*\1[^>]*>(.*?)</ul\s*>)"),
        Re::CaseInsensitiveOption | Re::DotMatchesEverythingOption);
    static const Re sectionTitle(
        QStringLiteral(R"(<h[2-4]\b[^>]*>(?:(?!</h[2-4]>).)*注目动画(?:(?!</h[2-4]>).)*</h[2-4]>)"),
        Re::CaseInsensitiveOption | Re::DotMatchesEverythingOption);
    static const Re anchor(QStringLiteral(R"(<a\b[^>]*>)"), Re::CaseInsensitiveOption);
    static const Re href(QStringLiteral(R"(\s+href\s*=\s*(["'])/subject/(\d+)(?:[?#][^"']*)?\1)"),
                          Re::CaseInsensitiveOption);
    static const Re title(QStringLiteral(R"(\s+title\s*=\s*(["'])(.*?)\1)"), Re::CaseInsensitiveOption);
    static const Re cover(QStringLiteral(R"(url\(\s*['"]?((?:https?:)?//lain\.bgm\.tv/[^\s'")]+))"),
                         Re::CaseInsensitiveOption);
    static const Re count(QStringLiteral(R"(([0-9,]+)\s*人关注)"));

    auto lists = listPattern.globalMatch(text);
    while (lists.hasNext()) {
        const auto list = lists.next().captured(2);
        const auto heading = sectionTitle.match(list);
        if (!heading.hasMatch()) continue;
        const auto contents = list.mid(heading.capturedEnd());
        QList<QRegularExpressionMatch> links;
        auto matches = anchor.globalMatch(contents);
        while (matches.hasNext()) {
            const auto match = matches.next();
            if (href.match(match.captured()).hasMatch() && title.match(match.captured()).hasMatch()) links.append(match);
        }

        QSet<int> added;
        QVariantList cards;
        for (qsizetype i = 0; i < links.size(); ++i) {
            const auto &link = links.at(i);
            const int subject = attribute(link.captured(), href).toInt();
            const auto name = decodeTitle(attribute(link.captured(), title));
            if (subject <= 0 || name.isEmpty() || added.contains(subject)) continue;
            const auto next = i + 1 < links.size() ? links.at(i + 1).capturedStart() : contents.size();
            const auto details = contents.mid(link.capturedEnd(), next - link.capturedEnd());
            auto image = cover.match(details).captured(1);
            if (image.startsWith(QStringLiteral("//"))) image.prepend(QStringLiteral("https:"));
            QUrl imageUrl(image);
            if (imageUrl.host() == QStringLiteral("lain.bgm.tv")) imageUrl.setScheme(QStringLiteral("https"));
            auto followers = count.match(details).captured(1).remove(u',');
            cards.append(QVariantMap{
                {QStringLiteral("id"), subject}, {QStringLiteral("title"), name},
                {QStringLiteral("originalTitle"), name}, {QStringLiteral("image"), imageUrl.toString()},
                {QStringLiteral("popularity"), followers.toLongLong()}, {QStringLiteral("score"), 0.0}
            });
            added.insert(subject);
        }
        return cards;
    }
    return {};
}

QVariantMap localizeFeaturedCard(QVariantMap card, const QVariantMap &metadata) {
    const auto localized = metadata.value(QStringLiteral("localizedTitle")).toString();
    if (!localized.isEmpty()) card.insert(QStringLiteral("title"), localized);
    const auto original = metadata.value(QStringLiteral("originalTitle")).toString();
    if (!original.isEmpty()) card.insert(QStringLiteral("originalTitle"), original);
    if (metadata.contains(QStringLiteral("score")))
        card.insert(QStringLiteral("score"), metadata.value(QStringLiteral("score")));
    return card;
}
