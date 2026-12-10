#include "discovery.h"
#include "featured.h"

#include <QCoreApplication>
#include <cstdio>

namespace {
int failures = 0;

void require(bool condition, const char *description) {
    if (condition) return;
    std::fprintf(stderr, "%s\n", description);
    ++failures;
}

QList<int> ids(const QVariantList &cards) {
    QList<int> result;
    for (const auto &card : cards) result.append(card.toMap().value("id").toInt());
    return result;
}
}

int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    const auto date = QDate(2026, 12, 10);
    const auto search = decodeDiscoveryCards(R"JSON({
      "data": [
        {"id": 1, "name": "Demo 10", "name_cn": "动画 10", "platform": "TV", "meta_tags": ["日本"],
         "collection": {"wish": 14, "doing": 3, "collect": 2, "on_hold": 1, "dropped": 1},
         "rating": {"score": 7.9, "total": 100, "rank": 11}, "date": "2026-10-01"},
        {"id": 2, "name": "Demo 2", "name_cn": "动画 2", "platform": "剧场版", "meta_tags": ["中国"],
         "collection": {"doing": 35}, "rating": {"score": 8.5, "total": 52}},
        {"id": 3, "name": "Other", "platform": "OAD", "meta_tags": ["日本", "中国"],
         "collection": {"doing": 4}},
        {"id": 4, "name": "日本風 Demo [再放送]", "tags": [{"name":"日本","count":50}]},
        {"id": 2, "name": "Duplicate"}
      ]
    })JSON", false);
    require(ids(search) == QList<int>{1, 2, 3, 4}, "Search should keep source order and deduplicate by id");
    require(search[0].toMap().value("popularity").toLongLong() == 21, "Popularity should sum collection actions");
    require(search[0].toMap().value("ratingCount").toLongLong() == 100, "Rating count should remain separate");
    require(search[2].toMap().value("format") == "ova", "OAD should qualify in the OVA filter");
    require(search[3].toMap().value("regions").toStringList().isEmpty(),
            "Title and community tags alone do not determine origin");

    QString error;
    require(ids(arrangeDiscovery(search, "grid", "popularity", {}, &error, date)) == QList<int>{2, 1, 3, 4},
            "Popularity sorts in descending order");
    require(ids(arrangeDiscovery(search, "grid", "title", {}, &error, date)).indexOf(2) <
                ids(arrangeDiscovery(search, "grid", "title", {}, &error, date)).indexOf(1),
            "Title sort should compare numeric parts naturally");

    const QVariantMap filters{{"tv", 1}, {"movie", 1}, {"japanese", 1}, {"chinese", 1}};
    require(usesDiscoveryMetadata(filters) && !usesDiscoveryMetadata({{"patternMode", 1}, {"pattern", ".*"}}),
            "Only format and origin selectors require description metadata");
    require(ids(arrangeDiscovery(search, "grid", "source", filters, &error, date)) == QList<int>{1, 2},
            "Checked choices are OR within a dimension and AND across dimensions");
    require(ids(arrangeDiscovery(search, "grid", "source", {{"japanese", 1}}, &error, date)) == QList<int>{1, 3},
            "A single region includes compatible co-productions and excludes unknown origins");
    const auto upgraded = normalizedDiscoveryFilters({{"english", 1}, {"japanese", 1}, {"chinese", 2},
                                                      {"patternMode", 4}, {"pattern", "[a-z]"}});
    require(upgraded.value("japanese").toInt() == 1 && upgraded.value("chinese").toInt() == 0 &&
                upgraded.value("patternMode").toInt() == 4 && upgraded.value("pattern").toString() == "[a-z]",
            "Keep checked choices and the title filter when migrating old exclusion values");
    require(ids(arrangeDiscovery(search, "grid", "source", {{"chinese", 2}}, &error, date)) == QList<int>{1, 2, 3, 4},
            "A removed legacy exclusion behaves like no selected region");
    require(ids(arrangeDiscovery(search, "grid", "source", {{"patternMode", 1}, {"pattern", QStringLiteral("日本風")}}, &error, date)) == QList<int>{4},
            "Original Japanese title is searchable");
    require(ids(arrangeDiscovery(search, "grid", "source", {{"patternMode", 1}, {"pattern", "["}}, &error, date)) ==
                QList<int>{4} && error.isEmpty(), "Literal match should allow regex metacharacters as text");
    require(ids(arrangeDiscovery(search, "grid", "source", {{"patternMode", 3}, {"pattern", "^demo 2$"}}, &error, date)) ==
                QList<int>{2}, "Regex should match the original title case-insensitively");
    require(ids(arrangeDiscovery(search, "grid", "source", {{"patternMode", 4}, {"pattern", "^demo 2$"}}, &error, date)) ==
                QList<int>{1, 3, 4}, "Regex exclusion should remove matching subjects");
    const auto invalid = arrangeDiscovery(search, "grid", "source", {{"patternMode", 3}, {"pattern", "["}, {"tv", 1}},
                                          &error, date);
    require(!error.isEmpty() && ids(invalid) == QList<int>{1},
            "Invalid regex should disclose the problem and leave structured filters in effect");

    const auto calendar = decodeDiscoveryCards(R"JSON([
      {"weekday":{"id":4},"items":[{"id":11,"name":"Late", "air_date":"2020-01-01","collection":{"doing":10}},
                                    {"id":12,"name":"Airing", "collection":{"doing":15}}]},
      {"weekday":{"id":1},"items":[{"id":13,"name":"Early", "images":{"large":"http://lain.bgm.tv/cover.jpg"}}]},
      {"weekday":{"id":0},"items":[{"id":14,"name":"Date TBD"}]},
      {"weekday":{"id":3},"items":[{"id":15,"name":"Date override","broadcastDate":"2026-12-13"}]}
    ])JSON", true);
    const auto schedule = arrangeDiscovery(calendar, "schedule", "popularity", {}, &error, date);
    require(ids(schedule) == QList<int>{13, 12, 11, 15, 14}, "Schedule should sort by date, then popularity, unknown last");
    const auto selected = schedule[2].toMap();
    require(selected.value("date") == "2026-12-10" && selected.value("section") == QStringLiteral("12月10日 · 周四"),
            "A weekday must resolve to the current Monday-to-Sunday week");
    require(selected.value("airDate") == "2020-01-01", "First release metadata should not be overwritten");
    require(schedule[3].toMap().value("date") == "2026-12-13", "Explicit broadcast date should be used when present");
    require(schedule[0].toMap().value("image") == "https://lain.bgm.tv/cover.jpg", "Normalize the public Bangumi cover URL");
    require(error.isEmpty(), "Valid application should clear filter errors");

    const auto featured = parseFeaturedAnime(R"HTML(
      <ul class="featuredItems"><h2>其它条目</h2><a href="/subject/88" title="Wrong"></a></ul>
      <ul class="featuredItems" id="anime"><h2 class="title"><a href="/anime/browser/?sort=trends">注目动画</a></h2>
        <a href="/subject/22" title="Name &amp; Episode"><div style="background-image:url(//lain.bgm.tv/r/400/pic/cover/l/17/c7/22_xyz.jpg);"></div></a>
        <a href="/subject/22">Duplicate</a><small>1,245 人关注</small>
        <a title='Second' href='/subject/11'><div style="background-image:url(https://example.invalid/b.jpg);"></div></a>
      </ul>
      <ul class="featuredItems"><h2>下个栏目</h2><a href="/subject/99" title="Wrong"></a></ul>
    )HTML");
    require(ids(featured) == QList<int>{22, 11}, "Featured must retain only website section order");
    if (featured.size() == 2) {
        require(featured.at(0).toMap().value("title").toString() == "Name & Episode", "Decode title entities");
        require(featured.at(0).toMap().value("popularity").toLongLong() == 1245, "Read website collection count");
        require(featured.at(0).toMap().value("image").toString().startsWith("https://lain.bgm.tv/"), "Normalize safe cover");
        require(featured.at(1).toMap().value("image").toString().isEmpty(), "Ignore unknown hosts");
        const auto enriched = localizeFeaturedCard(featured.at(0).toMap(), discoveryMetadata(
            QJsonObject{{"name", QStringLiteral("作品名")}, {"name_cn", QStringLiteral("译名")},
                        {"rating", QJsonObject{{"score", 7.8}}}}));
        require(enriched.value("id").toInt() == 22 && enriched.value("title").toString() == QStringLiteral("译名") &&
                    enriched.value("originalTitle").toString() == QStringLiteral("作品名") &&
                    enriched.value("score").toDouble() == 7.8 && enriched.value("popularity").toLongLong() == 1245,
                "Enrich the official card with its localized title and rating, preserving its identity and rank inputs");
        require(localizeFeaturedCard(featured.at(1).toMap(), {}) == featured.at(1).toMap(),
                "No translated name or rating keeps the website fallback");
    }
    require(parseFeaturedAnime("<ul class='featuredItems'><h2>其他</h2></ul>").isEmpty(),
            "Absent featured panel should not be replaced with unrelated items");

    return failures ? 1 : 0;
}
