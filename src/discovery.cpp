#include "discovery.h"
#include "catalog.h"

#include <QCollator>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLocale>
#include <QRegularExpression>
#include <QSet>
#include <QUrl>
#include <algorithm>
#include <array>

namespace {
using namespace Qt::StringLiterals;
constexpr std::array<const char *, 3> formats{"tv", "movie", "ova"};
constexpr std::array<const char *, 2> regions{"japanese", "chinese"};
constexpr int include = 1;
constexpr int includeRegex = 3;
constexpr int excludeRegex = 4;

int selection(const QVariantMap &filters, const char *key) {
    return filters.value(QString::fromLatin1(key)).toInt();
}

template <size_t Count, typename Match>
bool acceptsDimension(const QVariantMap &filters, const std::array<const char *, Count> &keys,
                      Match matches) {
    bool selected = false;
    for (const auto *key : keys) {
        if (selection(filters, key) != include) continue;
        if (matches(QString::fromLatin1(key))) return true;
        selected = true;
    }
    return !selected;
}

QString canonicalFormat(const QString &platform) {
    const auto lower = platform.trimmed().toLower();
    if (lower == "tv"_L1 || lower == "tva"_L1) return u"tv"_s;
    if (lower == "movie"_L1 || lower == u"剧场版"_s || lower == u"劇場版"_s) return u"movie"_s;
    if (lower == "ova"_L1 || lower == "oad"_L1) return u"ova"_s;
    if (lower == "web"_L1 || lower == "ona"_L1) return u"web"_s;
    return lower.isEmpty() ? QString() : u"other"_s;
}

QStringList originRegions(const QJsonArray &tags) {
    QStringList result;
    static const QSet<QString> chinese{
        u"中国"_s, u"中國"_s, u"中国大陆"_s, u"中國大陸"_s, u"中国香港"_s, u"中國香港"_s,
        u"中国台湾"_s, u"中國臺灣"_s, u"中國台灣"_s, u"中国澳门"_s, u"中國澳門"_s
    };
    for (const auto &tag : tags) {
        const auto label = tag.toString().trimmed();
        if (label == u"日本"_s && !result.contains(u"japanese"_s)) result.append(u"japanese"_s);
        if (chinese.contains(label) && !result.contains(u"chinese"_s)) result.append(u"chinese"_s);
    }
    return result;
}

qint64 popularity(const QJsonObject &collection) {
    qint64 count = 0;
    for (const auto key : {"wish", "collect", "doing", "on_hold", "dropped"})
        count += qMax(0, collection.value(QLatin1StringView(key)).toInt());
    return count;
}

QDate scheduledDate(const QVariantMap &card, const QDate &monday) {
    const QVariant field = card.value(u"broadcastDate"_s);
    const auto explicitDate = field.metaType().id() == QMetaType::QDate
        ? field.toDate() : QDate::fromString(field.toString(), Qt::ISODate);
    if (explicitDate.isValid()) return explicitDate;
    const int weekday = card.value(u"weekday"_s).toInt();
    return weekday >= 1 && weekday <= 7 ? monday.addDays(weekday - 1) : QDate();
}

QString scheduleSection(const QDate &date) {
    if (!date.isValid()) return u"日期待定"_s;
    const QString weekdays = u"一二三四五六日"_s;
    return u"%1月%2日 · 周%3"_s.arg(date.month()).arg(date.day()).arg(weekdays.at(date.dayOfWeek() - 1));
}

QVariantMap decodeCard(const QJsonObject &subject, int weekday) {
    auto card = subjectCard(subject);
    const auto metadata = discoveryMetadata(subject);
    for (auto it = metadata.cbegin(); it != metadata.cend(); ++it) card.insert(it.key(), it.value());
    if (weekday > 0) card.insert(u"weekday"_s, weekday);
    QUrl image(card.value(u"image"_s).toString());
    if (image.host() == "lain.bgm.tv"_L1 && image.scheme() != "https"_L1) {
        image.setScheme(u"https"_s);
        card.insert(u"image"_s, image.toString());
    }
    return card;
}
}

QVariantMap discoveryMetadata(const QJsonObject &subject) {
    using namespace Qt::StringLiterals;
    QVariantMap result;
    if (subject.contains(u"name"_s)) result.insert(u"originalTitle"_s, subject.value(u"name"_s).toString());
    const auto localized = subject.value(u"name_cn"_s).toString().trimmed();
    if (!localized.isEmpty()) result.insert(u"localizedTitle"_s, localized);
    if (subject.contains(u"platform"_s)) {
        const auto platform = subject.value(u"platform"_s).toString();
        result.insert(u"platform"_s, platform);
        result.insert(u"format"_s, canonicalFormat(platform));
    }
    if (subject.contains(u"meta_tags"_s))
        result.insert(u"regions"_s, originRegions(subject.value(u"meta_tags"_s).toArray()));
    if (subject.contains(u"collection"_s))
        result.insert(u"popularity"_s, popularity(subject.value(u"collection"_s).toObject()));
    const auto rating = subject.value(u"rating"_s).toObject();
    const auto score = rating.value(u"score"_s);
    if (score.isDouble() && score.toDouble() >= 0 && score.toDouble() <= 10)
        result.insert(u"score"_s, score.toDouble());
    if (rating.contains(u"total"_s)) result.insert(u"ratingCount"_s, rating.value(u"total"_s).toInteger());
    if (rating.contains(u"rank"_s) || subject.contains(u"rank"_s))
        result.insert(u"rank"_s, rating.value(u"rank"_s).toInt(subject.value(u"rank"_s).toInt()));
    const auto date = subject.value(u"date"_s).toString(subject.value(u"air_date"_s).toString());
    if (!date.isEmpty()) result.insert(u"airDate"_s, date);
    const int weekday = subject.value(u"air_weekday"_s).toInt();
    if (weekday >= 1 && weekday <= 7) result.insert(u"weekday"_s, weekday);
    if (subject.contains(u"broadcastDate"_s)) result.insert(u"broadcastDate"_s, subject.value(u"broadcastDate"_s).toString());
    return result;
}

QVariantList decodeDiscoveryCards(const QByteArray &data, bool calendar) {
    using namespace Qt::StringLiterals;
    const auto document = QJsonDocument::fromJson(data);
    QVariantList cards;
    QSet<int> seen;
    auto append = [&](const QJsonArray &items, int weekday) {
        for (const auto &item : items) {
            const auto card = decodeCard(item.toObject(), weekday);
            const int id = card.value(u"id"_s).toInt();
            if (id <= 0 || seen.contains(id)) continue;
            seen.insert(id);
            cards.append(card);
        }
    };
    if (calendar) {
        for (const auto &value : document.array()) {
            const auto day = value.toObject();
            const auto weekday = day.value(u"weekday"_s).toObject().value(u"id"_s).toInt();
            append(day.value(u"items"_s).toArray(), weekday);
        }
    } else {
        append(document.object().value(u"data"_s).toArray(), 0);
    }
    return cards;
}

bool usesDiscoveryMetadata(const QVariantMap &filters) {
    auto active = [&](const char *key) { return selection(filters, key) == include; };
    return std::any_of(formats.begin(), formats.end(), active) ||
           std::any_of(regions.begin(), regions.end(), active);
}

QVariantMap normalizedDiscoveryFilters(const QVariantMap &filters) {
    QVariantMap result;
    for (const auto *key : formats) result.insert(QString::fromLatin1(key), int(selection(filters, key) == include));
    for (const auto *key : regions) result.insert(QString::fromLatin1(key), int(selection(filters, key) == include));
    result.insert(QStringLiteral("patternMode"), qBound(0, selection(filters, "patternMode"), excludeRegex));
    result.insert(QStringLiteral("pattern"), filters.value(QStringLiteral("pattern")).toString().left(128));
    return result;
}

QVariantList arrangeDiscovery(QVariantList cards, const QString &mode, const QString &sort,
                              const QVariantMap &filters, QString *filterError, QDate today) {
    using namespace Qt::StringLiterals;
    if (filterError) filterError->clear();
    const int patternMode = selection(filters, "patternMode");
    const auto pattern = filters.value(u"pattern"_s).toString();
    QRegularExpression expression;
    const bool regex = patternMode == includeRegex || patternMode == excludeRegex;
    const bool matchInclusion = patternMode == include || patternMode == includeRegex;
    bool hasPattern = !pattern.isEmpty() && patternMode >= include && patternMode <= excludeRegex;
    if (hasPattern && regex) {
        if (pattern.size() <= 256) {
            expression.setPattern(pattern);
            expression.setPatternOptions(QRegularExpression::CaseInsensitiveOption |
                                         QRegularExpression::UseUnicodePropertiesOption);
        }
        if (pattern.size() > 256 || !expression.isValid()) {
            if (filterError) *filterError = pattern.size() > 256 ? u"正则表达式不能超过 256 个字符"_s
                : u"正则表达式无效 · %1"_s.arg(expression.errorString());
            hasPattern = false;
        }
    }

    const bool schedule = mode == "schedule"_L1;
    const auto monday = today.addDays(1 - today.dayOfWeek());
    const auto matchesTitle = [&](const QString &title) {
        return regex ? expression.match(title).hasMatch() : title.contains(pattern, Qt::CaseInsensitive);
    };
    QVariantList visible;
    for (const auto &entry : cards) {
        auto card = entry.toMap();
        const auto format = card.value(u"format"_s).toString();
        const auto origin = card.value(u"regions"_s).toStringList();
        if (!acceptsDimension(filters, formats, [&](const QString &key) { return key == format; }) ||
            !acceptsDimension(filters, regions, [&](const QString &key) { return origin.contains(key); })) continue;
        if (hasPattern) {
            const bool matched = matchesTitle(card.value(u"title"_s).toString()) ||
                                 matchesTitle(card.value(u"originalTitle"_s).toString());
            if (matched != matchInclusion) continue;
        }
        if (schedule) {
            const auto date = scheduledDate(card, monday);
            card.insert(u"date"_s, date.toString(Qt::ISODate));
            card.insert(u"section"_s, scheduleSection(date));
        }
        visible.append(std::move(card));
    }

    QCollator collator(QLocale(QLocale::Chinese, QLocale::China));
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::stable_sort(visible.begin(), visible.end(), [&](const QVariant &first, const QVariant &second) {
        const auto left = first.toMap();
        const auto right = second.toMap();
        if (schedule) {
            const auto a = left.value(u"date"_s).toString();
            const auto b = right.value(u"date"_s).toString();
            if (a != b) return !a.isEmpty() && (b.isEmpty() || a < b);
        }
        if (sort == "popularity"_L1 || sort == "heat"_L1)
            return left.value(u"popularity"_s).toLongLong() > right.value(u"popularity"_s).toLongLong();
        if (sort == "score"_L1) return left.value(u"score"_s).toDouble() > right.value(u"score"_s).toDouble();
        if (sort == "title"_L1 || sort == "name"_L1)
            return collator.compare(left.value(u"title"_s).toString(), right.value(u"title"_s).toString()) < 0;
        if (sort == "date"_L1) {
            const auto a = left.value(u"airDate"_s).toString();
            const auto b = right.value(u"airDate"_s).toString();
            return !a.isEmpty() && (b.isEmpty() || a > b);
        }
        return false;
    });
    return visible;
}
