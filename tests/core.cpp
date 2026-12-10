#include "catalog.h"
#include "library.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <cstdio>

namespace {
bool assertThat(bool result, const char *context) {
    if (!result) std::fprintf(stderr, "%s\n", context);
    return result;
}
QByteArray row(int subject, int number, QByteArray key, QByteArray language,
               QByteArray subtitle = "SOFT", QByteArray resolution = "1080p") {
    return "<item><title>[Nix-Raws] " + language + " edition</title>"
           "<anibt:bgmId>" + QByteArray::number(subject) + "</anibt:bgmId>"
           "<anibt:episode>" + QByteArray::number(number) + "</anibt:episode>"
           "<anibt:episodeKey>" + key + "</anibt:episodeKey>"
           "<anibt:language>" + language + "</anibt:language>"
           "<anibt:subtitle>" + subtitle + "</anibt:subtitle>"
           "<anibt:resolution>" + resolution + "</anibt:resolution>"
           "<anibt:torrentUrl>https://anibt.net/api/torrent/sample.torrent</anibt:torrentUrl></item>";
}
bool feedTests() {
    const auto xml = QByteArray("<rss xmlns:anibt=\"https://anibt.net/xmlns/rss/1.0/\"><channel>") +
        row(42, 7, "7", "CHT") + row(42, 7, "07", "CHS", "SOFT", "720p") +
        row(42, 8, "8-10", "CHS") + row(42, 9, "9", "CHS", "NONE") +
        row(23, 7, "7", "CHS") + row(42, 10, "10", "ENG") + "</channel></rss>";
    QString error;
    int count = 0;
    const auto releases = readFeed(xml, 42, &error, &count);
    const auto best = bestRelease(releases, 7);
    bool success = assertThat(error.isEmpty() && releases.size() == 2 && count == 6,
                              "Count all source entries while keeping compatible releases");
    success &= assertThat(best && best->language == 2 && best->height == 720, "Simplified subtitles precede resolution");
    success &= assertThat(!bestRelease(releases, 8), "Reject batches");
    success &= assertThat(readFeed("<!DOCTYPE rss><rss></rss>", 42, &error).isEmpty() && !error.isEmpty(), "Reject RSS DTD");
    error.clear();
    success &= assertThat(readFeed("<html><body>Temporary outage</body></html>", 42, &error).isEmpty() && !error.isEmpty(),
                          "A non-RSS response must not be treated as missing episodes");
    return success;
}
bool writeVideo(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write("test-video") == 10;
}
bool libraryTests() {
    QTemporaryDir tmp;
    if (!assertThat(tmp.isValid(), "Create a temporary library")) return false;
    const auto dbPath = tmp.filePath(QStringLiteral("library.sqlite"));
    const auto file = tmp.filePath(QStringLiteral("episode.mkv"));
    const auto external = tmp.filePath(QStringLiteral("external.mp4"));
    if (!assertThat(writeVideo(file) && writeVideo(external), "Create test payloads")) return false;
    {
        Library db(dbPath);
        bool success = assertThat(db.error().isEmpty(), "Open SQLite schema");
        success &= assertThat(db.setFollowing({{"id", 42}, {"title", "Example"}}, true), "Store a follow");
        success &= assertThat(db.putTask(42, 7, QStringLiteral("Example"), QStringLiteral("h1")), "Add task");
        success &= assertThat(!db.putTask(42, 7, QStringLiteral("Example"), QStringLiteral("h2")), "Reject duplicate episode");
        success &= assertThat(db.imported(QStringLiteral("h1"), file) && db.pending().isEmpty(), "Import final file and mark task ready");
        success &= assertThat(db.setProgress(file, 123.5) && db.setKeep(file, true) && db.addExternal(external), "Save watched data");
        success &= assertThat(db.setWatched(file, true) && db.setWatched(external, true), "Mark both test files watched");
        success &= assertThat(db.cleanup(tmp.path(), 1, file) == 0 && QFile::exists(file) && QFile::exists(external),
                              "Preserve recent, playing, retained and foreign files");
        success &= assertThat(!db.putTask(42, 7, QStringLiteral("Example"), QStringLiteral("h2"), true) &&
                              db.taskFor(42, 7).value("hash").toString() == QStringLiteral("h1"),
                              "Do not replace a playable episode");
        const auto date = QDate(2026, 12, 10);
        success &= assertThat(db.reserveEpisode(43, 8, QStringLiteral("Not followed"), date) &&
                              db.reserveEpisode(43, 8, QStringLiteral("Not followed"), date) &&
                              db.reservations(43).size() == 1 && !db.isFollowing(43), "Reservations are independent and idempotent");
        success &= assertThat(db.reserveEpisode(43, 9, QStringLiteral("Not followed"), date) && db.cancelReservation(43, 9) &&
                              !db.hasReservation(43, 9), "Cancel a reservation without a task");
        success &= assertThat(!db.putTask(43, 8, QStringLiteral("Not followed"), QStringLiteral("h1")) &&
                              db.hasReservation(43, 8), "A conflicting task cannot consume a reservation");
        if (!success) return false;
    }
    Library reopened(dbPath);
    bool success = assertThat(reopened.following().size() == 1 && reopened.hasHash(QStringLiteral("h1")), "Reopen saved state");
    success &= assertThat(reopened.mediaByPath(file).value("position").toDouble() == 123.5, "Persist resume position");
    success &= assertThat(!reopened.options().value("enabled").toBool(), "Cleanup disabled by default");
    success &= assertThat(reopened.hasReservation(43, 8) && reopened.reservations().size() == 1,
                          "Unfollowed reservation survives restart and is included in polling");
    success &= assertThat(reopened.putTask(43, 8, QStringLiteral("Not followed"), QStringLiteral("h2")) &&
                          !reopened.hasReservation(43, 8), "Queueing a reserved episode consumes the reservation");
    success &= assertThat(QFile::remove(file), "Simulate the prior download being removed");
    success &= assertThat(!reopened.putTask(42, 7, QStringLiteral("Example"), QStringLiteral("h2"), true) &&
                          reopened.taskFor(42, 7).value("hash").toString() == QStringLiteral("h1"),
                          "A failed replacement keeps the original ready task");
    success &= assertThat(reopened.putTask(42, 7, QStringLiteral("Example"), QStringLiteral("h1"), true) &&
                          reopened.taskFor(42, 7).value("state").toString() == QStringLiteral("queued"),
                          "A cleaned episode can be downloaded again, even from the same torrent");
    return success;
}
bool portableStorageTests() {
    QTemporaryDir scratch;
    const auto original = scratch.filePath(QStringLiteral("Original Root/Local Data"));
    const auto renamed = scratch.filePath(QStringLiteral("Renamed Root/Local Data"));
    const auto folder = QStringLiteral("Example [42]");
    const auto destination = QStringLiteral("media/Example [42]");
    const auto relativeVideo = destination + QStringLiteral("/hash/episode.mp4");
    if (!QDir(original).mkpath(destination + QStringLiteral("/hash")) ||
        !writeVideo(QDir(original).filePath(relativeVideo))) return false;
    {
        Library db(QDir(original).filePath(QStringLiteral("library.sqlite")));
        bool success = assertThat(db.error().isEmpty() && db.storageOptions().value("cache_enabled").toBool() &&
                                  db.storageOptions().value("cache_days").toInt() == 7 &&
                                  !db.storageOptions().value("keep_torrents").toBool(), "Portable storage defaults");
        success &= assertThat(db.seriesFolder(42, folder) == folder &&
                              db.seriesFolder(42, QStringLiteral("Renamed title [42]")) == folder, "Stable series directory");
        success &= assertThat(db.setMediaDirectory(QDir(original).filePath(QStringLiteral("media"))) &&
                              db.putTask(42, 1, "Example", "hash", false, QDir(original).filePath(destination), folder) &&
                              db.imported("hash", QDir(original).filePath(relativeVideo)), "Import a portable managed download");
        db.cache("subject:42", QByteArray("remote"));
        db.cache("discovery:settings", QByteArray("persist"));
        db.cache("watch:@portable/media/episode.mp4:10:0", QByteArray("persist"));
        db.cache("subscription-floor:42", QByteArray("persist"));
        db.cleanCache(7);
        success &= assertThat(db.cacheBytes() == 6, "Fresh response is retained by automatic expiration");
        db.cleanCache(0);
        success &= assertThat(db.cacheBytes() == 0 && db.cached("subject:42").isEmpty() &&
                              db.cached("discovery:settings") == "persist" &&
                              db.cached("watch:@portable/media/episode.mp4:10:0") == "persist" &&
                              db.cached("subscription-floor:42") == "persist", "Clear only discardable caches");
        if (!success) return false;
    }
    if (!QDir(scratch.path()).rename(QStringLiteral("Original Root"), QStringLiteral("Renamed Root"))) return false;
    Library reopened(QDir(renamed).filePath(QStringLiteral("library.sqlite")));
    return assertThat(reopened.error().isEmpty() &&
                      reopened.mediaByPath(QDir(renamed).filePath(relativeVideo)).value("episode").toInt() == 1 &&
                      reopened.taskByHash("hash").value("destination").toString() == QDir(renamed).filePath(destination) &&
                      reopened.storageOptions().value("media_directory").toString() == QDir(renamed).filePath(QStringLiteral("media")),
                      "Resolve portable task, media, and settings after renaming the outer directory");
}
}

int main(int argc, char **argv) {
    QCoreApplication application(argc, argv);
    const bool feed = feedTests();
    const bool library = libraryTests();
    const bool portable = portableStorageTests();
    return feed && library && portable ? 0 : 1;
}
