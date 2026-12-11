pragma ComponentBehavior: Bound
import QtCore
import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Dialogs
import QtQuick.Effects
import Anime.Player 1.0

ApplicationWindow {
    id: shell

    width: Math.max(minimumWidth, Math.min(1320, Screen.desktopAvailableWidth - 48))
    height: Math.max(minimumHeight, Math.min(840, Screen.desktopAvailableHeight - 48))
    minimumWidth: 880
    minimumHeight: 620
    visible: true
    color: paletteCanvas
    title: "Anime Player"

    readonly property var themeModes: ["light", "dark", "system"]
    readonly property string themeMode: themeModes.includes(appearance.themeMode) ? appearance.themeMode : "system"
    readonly property bool darkTheme: themeMode === "dark" || (themeMode === "system" && Application.styleHints.colorScheme !== Qt.ColorScheme.Light)
    readonly property color paletteCanvas: darkTheme ? "#101018" : "#f7f6fc"
    readonly property color paletteSidebar: darkTheme ? "#161621" : "#ffffff"
    readonly property color palettePanel: darkTheme ? "#1d1d2b" : "#f1eff9"
    readonly property color paletteRaised: darkTheme ? "#262638" : "#eae5f8"
    readonly property color paletteStroke: darkTheme ? "#2c2c40" : "#ddd7ec"
    readonly property color paletteText: darkTheme ? "#f5f3ff" : "#221c33"
    readonly property color paletteMuted: darkTheme ? "#aaa7be" : "#59546b"
    readonly property color paletteFaint: darkTheme ? "#85819d" : "#746e88"
    readonly property color paletteAccent: darkTheme ? "#b6a4ff" : "#6246b5"
    readonly property color paletteOnAccent: darkTheme ? "#1f1736" : "#ffffff"
    readonly property color paletteSuccess: darkTheme ? "#9be3c8" : "#236b50"
    readonly property color paletteWarning: darkTheme ? "#f1c18d" : "#8f4c16"
    readonly property color paletteScore: darkTheme ? "#ebd08b" : "#8c5f14"
    readonly property color paletteSelected: darkTheme ? "#2b2442" : "#ece5ff"
    readonly property color paletteTrack: darkTheme ? "#414056" : "#d3cce3"

    font.family: "Microsoft YaHei UI"
    palette.window: paletteCanvas
    palette.windowText: paletteText
    palette.base: paletteSidebar
    palette.alternateBase: palettePanel
    palette.button: paletteRaised
    palette.buttonText: paletteText
    palette.text: paletteText
    palette.highlight: paletteAccent
    palette.highlightedText: paletteOnAccent
    palette.mid: paletteStroke
    palette.dark: paletteStroke
    palette.placeholderText: paletteFaint
    palette.link: paletteAccent

    Settings {
        id: appearance
        category: "Appearance"
        location: typeof appearanceSettingsUrl !== "undefined" ? appearanceSettingsUrl : ""
        property string themeMode: "system"
    }

    property string route: "discover"
    property string previousRoute: "discover"
    property string detailOrigin: "discover"
    property bool searchActive: false
    property string searchTerm: ""
    property bool showDanmaku: true
    property real danmakuOffset: 0
    property bool filtersOpen: false
    readonly property string versionLabel: (app.appVersion || Qt.application.version || "").length > 0
        ? "v" + (app.appVersion || Qt.application.version) : ""
    readonly property bool homeDiscovery: route === "discover" && !searchActive && app.isCalendar
    readonly property bool isFullscreen: visibility === Window.FullScreen
    readonly property var coverPalettes: [["#393150", "#20192d"], ["#2e3c56", "#181e32"], ["#394b4e", "#1a292d"], ["#4a3b52", "#2a1b30"], ["#4c3d4b", "#2f1e2d"]]
    readonly property var weekdays: ["", "周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    readonly property var sortValues: ["popularity", "score", "name"]
    readonly property var discoveryEntries: route !== "discover" ? [] : (app.catalog || [])
    readonly property bool scheduleView: homeDiscovery && app.discoveryMode === "schedule"

    function hexChannel(v) {
        const n = Math.max(0, Math.min(255, Math.round(v * 255)));
        return (n < 16 ? "0" : "") + n.toString(16);
    }

    function svgHex(col) {
        const c = Qt.color(col);
        return "%23" + hexChannel(c.r) + hexChannel(c.g) + hexChannel(c.b);
    }

    function iconDataUri(name, col) {
        const c = svgHex(col);
        let body = "";
        switch (name) {
        case "play":
            body = "<path fill='" + c + "' d='M8.1 5.45C7.17 4.9 6 5.57 6 6.65V17.35C6 18.43 7.17 19.1 8.1 18.55L17.45 13.2C18.38 12.66 18.38 11.34 17.45 10.8L8.1 5.45Z'/>";
            break;
        case "pause":
            body = "<rect x='6' y='5' width='4.2' height='14' rx='1.5' fill='" + c + "'/><rect x='13.8' y='5' width='4.2' height='14' rx='1.5' fill='" + c + "'/>";
            break;
        case "fullscreen":
            body = "<path fill='none' stroke='" + c + "' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' d='M4 9V5.5A1.5 1.5 0 0 1 5.5 4H9M15 4H18.5A1.5 1.5 0 0 1 20 5.5V9M20 15V18.5A1.5 1.5 0 0 1 18.5 20H15M9 20H5.5A1.5 1.5 0 0 1 4 18.5V15'/>";
            break;
        case "exit-fullscreen":
            body = "<path fill='none' stroke='" + c + "' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' d='M9 4V7.5A1.5 1.5 0 0 1 7.5 9H4M20 9H16.5A1.5 1.5 0 0 1 15 7.5V4M15 20V16.5A1.5 1.5 0 0 1 16.5 15H20M4 15H7.5A1.5 1.5 0 0 1 9 16.5V20'/>";
            break;
        case "subtitle":
            body = "<rect x='3' y='5' width='18' height='14' rx='3' fill='none' stroke='" + c + "' stroke-width='1.9'/><path stroke='" + c + "' stroke-width='1.9' stroke-linecap='round' d='M7 11.5H11.5M14.5 11.5H17M7 15H13.5M16 15H17'/>";
            break;
        case "danmaku-on":
            body = "<rect x='3' y='5' width='18' height='14' rx='3' fill='none' stroke='" + c + "' stroke-width='1.9'/><path stroke='" + c + "' stroke-width='1.9' stroke-linecap='round' d='M7 9.5H14M10 14.5H17M7 14.5H7.5M16.5 9.5H17'/>";
            break;
        case "danmaku-off":
            body = "<rect x='3' y='5' width='18' height='14' rx='3' fill='none' stroke='" + c + "' stroke-width='1.9' opacity='0.5'/><path stroke='" + c + "' stroke-width='1.9' stroke-linecap='round' d='M4.5 19.5L19.5 4.5'/>";
            break;
        case "more":
            body = "<circle cx='5.5' cy='12' r='1.7' fill='" + c + "'/><circle cx='12' cy='12' r='1.7' fill='" + c + "'/><circle cx='18.5' cy='12' r='1.7' fill='" + c + "'/>";
            break;
        case "discover":
            body = "<circle cx='12' cy='12' r='8.5' fill='none' stroke='" + c + "' stroke-width='1.9'/><path fill='" + c + "' d='M15.6 8.4L13.7 13.7L8.4 15.6L10.3 10.3Z'/>";
            break;
        case "following":
            body = "<path fill='none' stroke='" + c + "' stroke-width='1.9' stroke-linecap='round' stroke-linejoin='round' d='M6.5 4.5H17.5A1.5 1.5 0 0 1 19 6V19.5L12 15.5L5 19.5V6A1.5 1.5 0 0 1 6.5 4.5Z'/>";
            break;
        case "library":
            body = "<rect x='3.5' y='4.5' width='17' height='15' rx='2.8' fill='none' stroke='" + c + "' stroke-width='1.9'/><path fill='" + c + "' d='M10.4 9.1C9.8 8.75 9 9.18 9 9.88V14.12C9 14.82 9.8 15.25 10.4 14.9L14.2 12.78C14.8 12.43 14.8 11.57 14.2 11.22Z'/>";
            break;
        case "downloads":
            body = "<path fill='none' stroke='" + c + "' stroke-width='1.9' stroke-linecap='round' stroke-linejoin='round' d='M12 4.5V14.5M8 10.8L12 14.8L16 10.8M4.5 16.5V18A1.5 1.5 0 0 0 6 19.5H18A1.5 1.5 0 0 0 19.5 18V16.5'/>";
            break;
        case "settings":
            body = "<circle cx='12' cy='12' r='3.2' fill='none' stroke='" + c + "' stroke-width='1.9'/><path fill='none' stroke='" + c + "' stroke-width='1.9' stroke-linecap='round' d='M12 3.5V5.6M12 18.4V20.5M3.5 12H5.6M18.4 12H20.5M6 6L7.5 7.5M16.5 16.5L18 18M18 6L16.5 7.5M7.5 16.5L6 18'/>";
            break;
        case "search":
            body = "<circle cx='10.8' cy='10.8' r='6.2' fill='none' stroke='" + c + "' stroke-width='1.9'/><path stroke='" + c + "' stroke-width='1.9' stroke-linecap='round' d='M15.6 15.6L20 20'/>";
            break;
        case "clear":
            body = "<path stroke='" + c + "' stroke-width='2' stroke-linecap='round' d='M7 7L17 17M17 7L7 17'/>";
            break;
        case "back":
            body = "<path fill='none' stroke='" + c + "' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' d='M14.5 5.5L8 12L14.5 18.5'/>";
            break;
        case "refresh":
            body = "<path fill='none' stroke='" + c + "' stroke-width='1.9' stroke-linecap='round' stroke-linejoin='round' d='M19.2 12A7.2 7.2 0 1 1 17 6.8M19.5 4.5V8.3H15.7'/>";
            break;
        case "filter":
            body = "<path fill='none' stroke='" + c + "' stroke-width='1.9' stroke-linecap='round' d='M4 6.5H20M7 12H17M10 17.5H14'/>";
            break;
        case "chevron-down":
            body = "<path fill='none' stroke='" + c + "' stroke-width='2' stroke-linecap='round' stroke-linejoin='round' d='M6.5 9.5L12 15L17.5 9.5'/>";
            break;
        case "check":
            body = "<path fill='none' stroke='" + c + "' stroke-width='2.3' stroke-linecap='round' stroke-linejoin='round' d='M5.5 12.5L10 17L18.5 7.5'/>";
            break;
        case "import":
            body = "<path fill='none' stroke='" + c + "' stroke-width='1.9' stroke-linecap='round' stroke-linejoin='round' d='M12 15V5M8.5 8.5L12 5L15.5 8.5M4.5 15.5V18A1.5 1.5 0 0 0 6 19.5H18A1.5 1.5 0 0 0 19.5 18V15.5'/>";
            break;
        case "grid":
            body = "<rect x='4' y='4' width='6.5' height='6.5' rx='1.5' fill='none' stroke='" + c + "' stroke-width='1.9'/><rect x='13.5' y='4' width='6.5' height='6.5' rx='1.5' fill='none' stroke='" + c + "' stroke-width='1.9'/><rect x='4' y='13.5' width='6.5' height='6.5' rx='1.5' fill='none' stroke='" + c + "' stroke-width='1.9'/><rect x='13.5' y='13.5' width='6.5' height='6.5' rx='1.5' fill='none' stroke='" + c + "' stroke-width='1.9'/>";
            break;
        case "calendar":
            body = "<rect x='4' y='5.5' width='16' height='14.5' rx='2.5' fill='none' stroke='" + c + "' stroke-width='1.9'/><path stroke='" + c + "' stroke-width='1.9' stroke-linecap='round' d='M8 3.5V6.5M16 3.5V6.5M4 10H20'/>";
            break;
        case "star":
            body = "<path fill='" + c + "' d='M12 3.5L14.55 8.66L20.25 9.49L16.12 13.51L17.1 19.19L12 16.51L6.9 19.19L7.88 13.51L3.75 9.49L9.45 8.66Z'/>";
            break;
        case "reserve":
            body = "<circle cx='12' cy='12' r='8.5' fill='none' stroke='" + c + "' stroke-width='1.9'/><path fill='none' stroke='" + c + "' stroke-width='1.9' stroke-linecap='round' stroke-linejoin='round' d='M12 7.5V12L15 14'/>";
            break;
        default:
            return "";
        }
        return "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'>" + body + "</svg>";
    }

    function coverUrl(artwork, prefetch) {
        const prefix = "image://covers/";
        if (artwork && artwork.startsWith(prefix)) {
            const id = artwork.slice(prefix.length).replace(/^near\//, "");
            return prefix + (prefetch ? "near/" : "") + id;
        }
        if (/^https?:\/\//i.test(artwork))
            return prefix + (prefetch ? "near/" : "") + encodeURIComponent(artwork);
        return "";
    }

    function weekdayLabel(entry) {
        const weekday = Number(entry.weekday);
        return weekday >= 1 && weekday <= 7 ? weekdays[weekday] : (entry.weekday || entry.day || "");
    }

    function scheduleGroups(cards) {
        const groupList = [];
        const indices = Object.create(null);
        for (const card of cards) {
            const name = card.section || card.date || weekdayLabel(card) || "待定";
            if (indices[name] === undefined) {
                indices[name] = groupList.length;
                groupList.push({
                    title: name,
                    entries: []
                });
            }
            groupList[indices[name]].entries.push(card);
        }
        return groupList;
    }

    function filterValues() {
        const options = app.discoveryFilters || ({});
        return {
            tv: Number(options.tv || 0),
            movie: Number(options.movie || 0),
            ova: Number(options.ova || 0),
            japanese: Number(options.japanese || 0),
            chinese: Number(options.chinese || 0),
            patternMode: Number(options.patternMode || 0),
            pattern: options.pattern || ""
        };
    }

    function setFacet(key, checked) {
        const options = filterValues();
        options[key] = checked ? 1 : 0;
        app.setDiscoveryFilters(options);
    }

    function applyTitleFilter(mode, pattern) {
        const options = filterValues();
        options.patternMode = mode;
        options.pattern = pattern;
        app.setDiscoveryFilters(options);
    }

    function activeFilterCount() {
        const options = filterValues();
        return [options.tv, options.movie, options.ova, options.japanese, options.chinese].filter(function (value) {
            return value > 0;
        }).length + (options.patternMode > 0 && options.pattern.length > 0 ? 1 : 0);
    }

    onClosing: function (close) {
        close.accepted = !app.suspendWindow();
    }

    Component.onCompleted: {
        if (!smokeMode) {
            contentRevealAnim.restart();
            if ((!app.catalog || app.catalog.length === 0) && !app.loading)
                app.showCalendar();
        }
    }

    NumberAnimation {
        id: contentRevealAnim
        target: rootSurface
        property: "opacity"
        from: 0
        to: 1
        duration: 160
        easing.type: Easing.OutCubic
    }

    Connections {
        target: app
        function onWindowRevealed() {
            if (!smokeMode)
                contentRevealAnim.restart();
            else
                rootSurface.opacity = 1;
        }
    }

    Connections {
        target: playback
        function onMediaPathChanged() {
            if (playback.mediaPath) {
                shell.danmakuOffset = 0;
                shell.loadPlayingSubject(playback.mediaPath);
                shell.enterPlayer();
            }
        }
    }

    function mediaEntry(path) {
        if (!path)
            return null;
        return (app.media || []).find(function (entry) { return entry.path === path; }) || null;
    }

    function loadPlayingSubject(path) {
        const entry = mediaEntry(path);
        if (!entry || !entry.subject || Number((app.detail || {}).id) === Number(entry.subject))
            return;
        const subject = (app.catalog || []).concat(app.follows || []).find(function (card) {
            return Number(card.id) === Number(entry.subject);
        });
        app.openSubject(subject || { id: entry.subject, title: entry.title });
    }

    function animeGroups(items) {
        const groups = [];
        const byKey = Object.create(null);
        for (const item of (items || [])) {
            const subjectId = Number(item.subject) || 0;
            const key = subjectId > 0 ? ("s:" + subjectId) : ("p:" + (item.path || item.title || ""));
            if (byKey[key] === undefined) {
                byKey[key] = groups.length;
                groups.push({
                    subject: subjectId,
                    title: item.title || "未命名",
                    entries: []
                });
            }
            groups[byKey[key]].entries.push(item);
        }
        return groups;
    }

    function episodeNumber(number) {
        return String(number).padStart(2, "0");
    }

    function go(routeName) {
        if (routeName === route)
            return;
        if (route === "player") {
            playback.paused = true;
            if (isFullscreen)
                showNormal();
        }
        route = routeName;
        if (routeName === "discover" && !searchActive && !smokeMode)
            app.showCalendar(false);
    }

    function subject(data) {
        if (!data || !data.id)
            return;
        if (route === "discover" || route === "following" || route === "library" || route === "reservations")
            detailOrigin = route;
        app.openSubject(data);
        go("detail");
    }

    function enterPlayer() {
        if (route !== "player") {
            previousRoute = route;
            route = "player";
        }
    }

    function openVideo(path) {
        if (path) {
            enterPlayer();
            app.playPath(path);
        }
    }

    function performSearch() {
        const term = searchField.text.trim();
        searchTerm = term;
        searchActive = term.length > 0;
        go("discover");
        if (searchActive)
            app.search(term);
        else
            app.showCalendar(false);
        searchField.focus = false;
    }

    function resetSearch() {
        searchField.clear();
        searchTerm = "";
        searchActive = false;
        app.showCalendar(false);
    }

    function setFullscreenMode(enter) {
        if (enter && route !== "player")
            return;
        if (enter === isFullscreen)
            return;
        if (enter)
            showFullScreen();
        else
            showNormal();
    }

    function toggleFullscreen() {
        if (route !== "player")
            return;
        setFullscreenMode(!isFullscreen);
    }

    function timeLabel(seconds) {
        const total = Math.max(0, Math.floor(seconds || 0));
        const hours = Math.floor(total / 3600);
        const mins = Math.floor((total % 3600) / 60);
        const secs = total % 60;
        return (hours ? hours + ":" : "") + (mins < 10 ? "0" : "") + mins + ":" + (secs < 10 ? "0" : "") + secs;
    }

    function stateLabel(code) {
        switch (code) {
        case "queued":
            return "排队中";
        case "running":
        case "downloading":
        case "active":
            return "下载中";
        case "ready":
        case "completed":
        case "complete":
        case "available":
            return "可播放";
        case "failed":
        case "error":
            return "下载失败";
        case "canceled":
        case "cancelled":
            return "已取消";
        case "waiting":
            return "等待资源";
        case "missing":
        case "unavailable":
            return "暂无资源";
        case "deleted":
        case "cleaned":
            return "已清理";
        default:
            return code || "";
        }
    }

    function episodeActionLabel(action) {
        switch (action) {
        case "play": return "播放";
        case "download": return "下载";
        case "reserve": return "预约";
        case "reserved": return "取消预约";
        case "retry": return "重试";
        case "pending": return "下载中";
        case "checking": return "查找中";
        default: return "";
        }
    }

    function nativePath(path) {
        const name = (path || "").replace(/\\/g, "/").split("/").pop();
        return name || "";
    }

    component VectorIcon: Item {
        id: vecIcon
        property string name: ""
        property color tint: shell.paletteText
        property real iconSize: 18
        implicitWidth: iconSize
        implicitHeight: iconSize
        width: iconSize
        height: iconSize
        Image {
            anchors.fill: parent
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
            sourceSize.width: Math.max(16, Math.round(vecIcon.iconSize * Screen.devicePixelRatio * 2))
            sourceSize.height: Math.max(16, Math.round(vecIcon.iconSize * Screen.devicePixelRatio * 2))
            source: vecIcon.name ? shell.iconDataUri(vecIcon.name, vecIcon.tint) : ""
        }
    }

    component RoutePane: Item {
        id: routePane
        property bool active: false
        property bool enableSlide: true
        anchors.fill: parent
        visible: active
        enabled: active
        opacity: 1
        property real slideY: 0
        transform: Translate { y: routePane.slideY }
        onActiveChanged: {
            if (active && !smokeMode) {
                enterAnim.restart();
            } else {
                enterAnim.stop();
                opacity = 1;
                slideY = 0;
            }
        }
        ParallelAnimation {
            id: enterAnim
            NumberAnimation {
                target: routePane
                property: "opacity"
                from: 0
                to: 1
                duration: 145
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: routePane
                property: "slideY"
                from: routePane.enableSlide ? 5 : 0
                to: 0
                duration: 155
                easing.type: Easing.OutCubic
            }
        }
    }

    component FastWheel: WheelHandler {
        required property ScrollView targetView
        property real stepPx: 200
        acceptedDevices: PointerDevice.Mouse
        onWheel: function (event) {
            const flick = targetView ? targetView.contentItem : null;
            if (!flick || event.angleDelta.y === 0)
                return;
            const maxY = Math.max(0, flick.contentHeight - flick.height);
            if (maxY <= 0)
                return;
            const delta = -(event.angleDelta.y / 120.0) * stepPx;
            flick.contentY = Math.max(0, Math.min(maxY, flick.contentY + delta));
            event.accepted = true;
        }
    }

    component Caption: Label {
        color: shell.paletteMuted
        font.pixelSize: 12
        elide: Text.ElideRight
    }

    component ModernSwitch: Switch {
        id: sw
        implicitWidth: 44
        implicitHeight: 24
        indicator: Rectangle {
            implicitWidth: 44
            implicitHeight: 24
            x: sw.leftPadding
            y: parent.height / 2 - height / 2
            radius: 12
            color: sw.checked ? shell.paletteAccent : shell.paletteTrack
            border.color: sw.activeFocus ? shell.paletteAccent : "transparent"
            border.width: 1
            Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Rectangle {
                x: sw.checked ? parent.width - width - 3 : 3
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 18
                radius: 9
                color: sw.checked ? shell.paletteOnAccent : "#ffffff"
                Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            }
        }
    }

    component ModernSpinBox: SpinBox {
        id: spin
        implicitWidth: 112
        implicitHeight: 34
        font.pixelSize: 13
        opacity: enabled ? 1 : 0.45
        contentItem: TextInput {
            text: spin.textFromValue(spin.value, spin.locale)
            font: spin.font
            color: shell.paletteText
            selectionColor: shell.paletteAccent
            selectedTextColor: shell.paletteOnAccent
            horizontalAlignment: Qt.AlignHCenter
            verticalAlignment: Qt.AlignVCenter
            readOnly: !spin.editable
            validator: spin.validator
            inputMethodHints: Qt.ImhFormattedNumbersOnly
        }
        up.indicator: Rectangle {
            x: spin.mirrored ? 0 : parent.width - width
            height: parent.height
            width: 30
            radius: 7
            color: spin.up.pressed ? shell.paletteSelected : spin.up.hovered ? shell.paletteRaised : "transparent"
            Behavior on color { ColorAnimation { duration: 110 } }
            Text {
                anchors.centerIn: parent
                text: "+"
                font.pixelSize: 15
                color: shell.paletteText
            }
        }
        down.indicator: Rectangle {
            x: spin.mirrored ? parent.width - width : 0
            height: parent.height
            width: 30
            radius: 7
            color: spin.down.pressed ? shell.paletteSelected : spin.down.hovered ? shell.paletteRaised : "transparent"
            Behavior on color { ColorAnimation { duration: 110 } }
            Text {
                anchors.centerIn: parent
                text: "−"
                font.pixelSize: 15
                color: shell.paletteText
            }
        }
        background: Rectangle {
            radius: 8
            color: shell.palettePanel
            border.color: spin.activeFocus ? shell.paletteAccent : shell.paletteStroke
            border.width: 1
            Behavior on border.color { ColorAnimation { duration: 130 } }
        }
    }

    component ScoreStars: RowLayout {
        id: ratingStars
        required property real score
        readonly property bool hasScore: score > 0
        readonly property int halfStars: Math.min(10, Math.max(0, Math.round(score)))
        spacing: 8
        Accessible.role: Accessible.StaticText
        Accessible.name: hasScore ? "Bangumi 评分 " + score.toFixed(1) + "，满分 10" : "暂无评分"

        Row {
            visible: ratingStars.hasScore
            spacing: 2
            Accessible.ignored: true

            Repeater {
                model: 5
                delegate: Item {
                    id: star
                    required property int index
                    readonly property real fill: Math.min(1, Math.max(0, (ratingStars.halfStars - index * 2) / 2))
                    width: 17
                    height: 17

                    VectorIcon {
                        anchors.fill: parent
                        name: "star"
                        tint: shell.paletteTrack
                        iconSize: 17
                    }
                    Item {
                        width: star.width * star.fill
                        height: star.height
                        clip: true
                        VectorIcon {
                            width: star.width
                            height: star.height
                            name: "star"
                            tint: shell.paletteScore
                            iconSize: 17
                        }
                    }
                }
            }
        }
        Caption {
            text: ratingStars.hasScore ? ratingStars.score.toFixed(1) : "暂无评分"
            color: ratingStars.hasScore ? shell.paletteScore : shell.paletteFaint
            font.pixelSize: 14
            font.bold: ratingStars.hasScore
            Accessible.ignored: true
        }
    }

    component Action: Button {
        id: control
        property bool primary: false
        property bool quiet: false
        property string iconName: ""
        property real iconSize: 15
        implicitHeight: 36
        leftPadding: 13
        rightPadding: 13
        focusPolicy: Qt.TabFocus
        font.pixelSize: 13
        font.bold: primary
        opacity: enabled ? 1 : 0.42
        Behavior on opacity { NumberAnimation { duration: 130 } }
        contentItem: Item {
            implicitWidth: actionContentRow.implicitWidth
            implicitHeight: actionContentRow.implicitHeight
            Row {
                id: actionContentRow
                spacing: control.iconName.length > 0 && control.text.length > 0 ? 6 : 0
                anchors.centerIn: parent
                VectorIcon {
                    visible: control.iconName.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    name: control.iconName
                    tint: control.primary ? shell.paletteOnAccent : shell.paletteText
                    iconSize: control.iconSize
                }
                Text {
                    visible: control.text.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: control.text
                    color: control.primary ? shell.paletteOnAccent : shell.paletteText
                    font: control.font
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
            }
        }
        background: Rectangle {
            radius: 8
            color: control.primary
                ? (control.down ? Qt.darker(shell.paletteAccent, 1.12) : control.hovered ? Qt.lighter(shell.paletteAccent, 1.08) : shell.paletteAccent)
                : (control.down ? shell.paletteSelected : control.hovered ? shell.paletteRaised : control.quiet ? "transparent" : shell.palettePanel)
            border.color: control.activeFocus ? shell.paletteAccent : control.primary || control.quiet ? "transparent" : shell.paletteStroke
            border.width: 1
            Behavior on color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: 130 } }
        }
    }

    component DiscoverySelect: ComboBox {
        id: selector
        implicitHeight: 36
        font.pixelSize: 12
        contentItem: Text {
            leftPadding: 11
            rightPadding: 28
            text: selector.displayText
            color: selector.enabled ? shell.paletteText : shell.paletteFaint
            font: selector.font
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        indicator: VectorIcon {
            x: selector.width - width - 9
            y: (selector.height - height) / 2
            name: "chevron-down"
            tint: selector.activeFocus || selector.popup.visible ? shell.paletteAccent : shell.paletteMuted
            iconSize: 14
            rotation: selector.popup.visible ? 180 : 0
            Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        }
        background: Rectangle {
            radius: 8
            color: selector.hovered || selector.popup.visible ? shell.paletteRaised : shell.palettePanel
            border.color: selector.activeFocus || selector.popup.visible ? shell.paletteAccent : shell.paletteStroke
            border.width: 1
            Behavior on color { ColorAnimation { duration: 130 } }
            Behavior on border.color { ColorAnimation { duration: 130 } }
        }
        delegate: ItemDelegate {
            id: comboOption
            required property var modelData
            required property int index
            width: selector.width - 8
            height: 34
            highlighted: selector.highlightedIndex === index
            contentItem: RowLayout {
                spacing: 6
                Text {
                    Layout.fillWidth: true
                    text: comboOption.modelData
                    color: selector.currentIndex === comboOption.index ? shell.paletteAccent : shell.paletteText
                    font.pixelSize: 12
                    font.bold: selector.currentIndex === comboOption.index
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
                VectorIcon {
                    visible: selector.currentIndex === comboOption.index
                    name: "check"
                    tint: shell.paletteAccent
                    iconSize: 13
                }
            }
            background: Rectangle {
                radius: 6
                color: comboOption.highlighted || comboOption.hovered ? shell.paletteRaised : "transparent"
                Behavior on color { ColorAnimation { duration: 100 } }
            }
        }
        popup: Popup {
            y: selector.height + 4
            width: selector.width
            implicitHeight: contentItem.implicitHeight + 8
            padding: 4
            enter: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140; easing.type: Easing.OutCubic }
                    NumberAnimation { property: "y"; from: selector.height - 2; to: selector.height + 4; duration: 150; easing.type: Easing.OutCubic }
                }
            }
            exit: Transition {
                NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 100; easing.type: Easing.InCubic }
            }
            contentItem: ListView {
                clip: true
                implicitHeight: contentHeight
                model: selector.popup.visible ? selector.delegateModel : null
                currentIndex: selector.highlightedIndex
                spacing: 2
            }
            background: Rectangle {
                radius: 9
                color: shell.paletteSidebar
                border.color: shell.paletteStroke
                border.width: 1
            }
        }
    }

    component FacetSelect: CheckBox {
        id: facetChoice
        required property string facetKey
        required property string facetName
        objectName: "discoveryFacet-" + facetKey
        text: facetName
        checked: shell.filterValues()[facetKey] === 1
        Accessible.name: facetName + "筛选"
        padding: 4
        spacing: 7
        indicator: Rectangle {
            implicitWidth: 18
            implicitHeight: 18
            x: facetChoice.leftPadding
            y: parent.height / 2 - height / 2
            radius: 5
            color: facetChoice.checked ? shell.paletteAccent : facetChoice.hovered ? shell.paletteRaised : shell.palettePanel
            border.color: facetChoice.checked || facetChoice.activeFocus ? shell.paletteAccent : shell.paletteStroke
            border.width: 1
            Behavior on color { ColorAnimation { duration: 130 } }
            Behavior on border.color { ColorAnimation { duration: 130 } }
            VectorIcon {
                anchors.centerIn: parent
                name: "check"
                tint: shell.paletteOnAccent
                iconSize: 12
                opacity: facetChoice.checked ? 1 : 0
                scale: facetChoice.checked ? 1 : 0.6
                Behavior on opacity { NumberAnimation { duration: 120 } }
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
            }
        }
        contentItem: Text {
            text: facetChoice.text
            font.pixelSize: 13
            color: facetChoice.checked ? shell.paletteText : shell.paletteMuted
            verticalAlignment: Text.AlignVCenter
            leftPadding: facetChoice.indicator.width + facetChoice.spacing
        }
        onToggled: shell.setFacet(facetKey, checked)
    }

    component NavigationItem: Button {
        id: nav
        required property string iconName
        required property string routeName
        readonly property bool selected: shell.route === routeName || (shell.route === "detail" && shell.detailOrigin === routeName)
        implicitHeight: 42
        leftPadding: 13
        rightPadding: 10
        focusPolicy: Qt.TabFocus
        background: Rectangle {
            color: nav.selected ? shell.paletteSelected : nav.hovered ? shell.paletteRaised : "transparent"
            radius: 9
            border.color: nav.activeFocus ? shell.paletteAccent : "transparent"
            Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Rectangle {
                width: 3
                height: nav.selected ? 18 : 0
                radius: 2
                anchors.left: parent.left
                anchors.leftMargin: 2
                anchors.verticalCenter: parent.verticalCenter
                color: shell.paletteAccent
                opacity: nav.selected ? 1 : 0
                Behavior on height { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 150 } }
            }
        }
        contentItem: RowLayout {
            spacing: 11
            VectorIcon {
                Layout.preferredWidth: 18
                Layout.preferredHeight: 18
                name: nav.iconName
                tint: nav.selected ? shell.paletteAccent : nav.hovered ? shell.paletteText : shell.paletteFaint
                iconSize: 18
            }
            Label {
                Layout.fillWidth: true
                text: nav.text
                font.pixelSize: 14
                font.bold: nav.selected
                color: nav.selected ? shell.paletteText : nav.hovered ? shell.paletteText : shell.paletteMuted
                Behavior on color { ColorAnimation { duration: 130 } }
            }
        }
        onClicked: shell.go(routeName)
    }

    component Poster: Rectangle {
        id: poster
        property string artwork: ""
        property string caption: ""
        property bool visibleFrame: true
        property bool prefetchArtwork: false
        readonly property bool maskArtwork: GraphicsInfo.api !== GraphicsInfo.Software
        readonly property int coverTone: caption.length > 0 ? (caption.length + caption.charCodeAt(0)) % shell.coverPalettes.length : 0
        radius: 9
        color: "#252237"
        border.width: visibleFrame ? 1 : 0
        border.color: shell.paletteStroke
        clip: true
        gradient: Gradient {
            GradientStop {
                position: 0
                color: shell.coverPalettes[poster.coverTone][0]
            }
            GradientStop {
                position: 1
                color: shell.coverPalettes[poster.coverTone][1]
            }
        }
        Label {
            visible: cover.status !== Image.Ready
            width: parent.width - 20
            anchors.centerIn: parent
            text: poster.caption || "Anime"
            textFormat: Text.PlainText
            color: "#b8aed0"
            font.pixelSize: parent.width < 100 ? 11 : 15
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WrapAnywhere
            maximumLineCount: 3
            elide: Text.ElideRight
        }
        Image {
            id: cover
            anchors.fill: parent
            anchors.margins: poster.visibleFrame ? 1 : 0
            source: shell.coverUrl(poster.artwork, poster.prefetchArtwork)
            asynchronous: true
            retainWhileLoading: true
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: Math.round(width * Screen.devicePixelRatio)
            visible: status === Image.Ready && !poster.maskArtwork
        }
        MultiEffect {
            anchors.fill: cover
            visible: cover.status === Image.Ready && poster.maskArtwork
            source: cover
            maskEnabled: true
            maskSource: posterMask
        }
    }

    Rectangle {
        id: posterMask
        width: 160
        height: 218
        radius: 9
        color: "#ffffff"
        visible: false
        layer.enabled: true
    }

    component PosterCard: Button {
        id: card
        required property var entry
        property bool loadArtwork: true
        property bool prefetchArtwork: false
        property bool compact: false
        property string secondaryText: entry.state || shell.weekdayLabel(entry)
        implicitHeight: Math.round(width * 1.36) + (compact ? 36 : 62)
        padding: 0
        focusPolicy: Qt.TabFocus
        Accessible.name: entry.title || "番剧详情"
        background: Rectangle {
            radius: 10
            color: card.down ? shell.paletteSelected : card.hovered ? shell.paletteRaised : "transparent"
            border.width: 1
            border.color: card.activeFocus ? shell.paletteAccent : card.hovered ? shell.paletteStroke : "transparent"
            Behavior on color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: 130 } }
        }
        contentItem: ColumnLayout {
            spacing: 0
            Poster {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.round(card.width * 1.36)
                artwork: card.loadArtwork ? card.entry.image || "" : ""
                caption: card.entry.title || ""
                prefetchArtwork: card.prefetchArtwork
                Rectangle {
                    visible: Number(card.entry.score) > 0
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: 8
                    width: scorePillRow.implicitWidth + 12
                    height: 23
                    color: "#dc151323"
                    radius: 6
                    border.width: 1
                    border.color: "#28ffffff"
                    Row {
                        id: scorePillRow
                        anchors.centerIn: parent
                        spacing: 3
                        VectorIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "star"
                            tint: "#f4d47c"
                            iconSize: 11
                        }
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Number(card.entry.score).toFixed(1)
                            color: "#fff5cf"
                            font.pixelSize: 11
                            font.bold: true
                        }
                    }
                }
            }
            Item {
                Layout.preferredHeight: 8
            }
            Label {
                Layout.fillWidth: true
                Layout.leftMargin: 4
                Layout.rightMargin: 4
                text: card.entry.title || "未命名作品"
                textFormat: Text.PlainText
                color: shell.paletteText
                font.pixelSize: card.compact ? 12 : 14
                font.bold: true
                elide: Text.ElideRight
            }
            Caption {
                Layout.fillWidth: true
                Layout.leftMargin: 4
                Layout.rightMargin: 4
                text: card.secondaryText
                visible: text.length > 0
            }
            Item {
                Layout.fillHeight: true
            }
        }
        onClicked: shell.subject(entry)
    }

    component CatalogShelf: GridLayout {
        id: grid
        required property var entries
        required property real shelfWidth
        required property real topOnPage
        required property real viewportTop
        required property real viewportHeight
        property bool showWeekday: true
        columnSpacing: 15
        rowSpacing: 10
        columns: Math.min(7, Math.max(2, Math.floor((shelfWidth + columnSpacing) / 158)))
        readonly property real cardWidth: Math.floor((shelfWidth - (columns - 1) * columnSpacing) / columns)
        Repeater {
            model: grid.entries
            delegate: PosterCard {
                required property var modelData
                required property int index
                readonly property real rowY: grid.topOnPage + Math.floor(index / grid.columns) * (implicitHeight + grid.rowSpacing)
                readonly property bool visibleRow: rowY + implicitHeight >= grid.viewportTop && rowY <= grid.viewportTop + grid.viewportHeight
                readonly property bool nearRow: rowY > grid.viewportTop + grid.viewportHeight && rowY <= grid.viewportTop + grid.viewportHeight + implicitHeight + grid.rowSpacing
                Layout.preferredWidth: grid.cardWidth
                Layout.minimumWidth: grid.cardWidth
                Layout.maximumWidth: grid.cardWidth
                entry: modelData
                secondaryText: entry.state || (grid.showWeekday ? shell.weekdayLabel(entry) : "")
                loadArtwork: visibleRow || nearRow
                prefetchArtwork: nearRow
            }
        }
    }

    component EmptyState: Rectangle {
        id: emptyState
        property string heading: ""
        property string message: ""
        property string iconName: "discover"
        radius: 12
        implicitHeight: 220
        color: shell.paletteSidebar
        border.color: shell.paletteStroke
        ColumnLayout {
            anchors.centerIn: parent
            width: Math.min(parent.width - 30, 430)
            spacing: 10
            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                width: 52
                height: 52
                radius: 14
                color: shell.paletteSelected
                VectorIcon {
                    anchors.centerIn: parent
                    name: emptyState.iconName
                    tint: shell.paletteAccent
                    iconSize: 24
                }
            }
            Label {
                Layout.fillWidth: true
                text: emptyState.heading
                color: shell.paletteText
                font.pixelSize: 18
                font.bold: true
                horizontalAlignment: Text.AlignHCenter
            }
            Caption {
                Layout.fillWidth: true
                text: emptyState.message
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                visible: text.length > 0
            }
        }
    }

    component VideoControl: Button {
        id: overlayButton
        property string iconName: ""
        property real iconSize: 18
        property bool activeHighlight: false
        property color contentTint: activeHighlight ? "#c8b8ff" : "#ffffff"
        implicitHeight: 34
        implicitWidth: text.length === 0 ? 36 : implicitContentWidth + leftPadding + rightPadding
        leftPadding: text.length === 0 ? 8 : 10
        rightPadding: text.length === 0 ? 8 : 10
        font.pixelSize: 13
        font.weight: activeHighlight ? Font.DemiBold : Font.Medium
        opacity: enabled ? 1 : 0.45
        scale: down ? 0.92 : 1.0
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 130 } }
        contentItem: Row {
            spacing: overlayButton.iconName.length > 0 && overlayButton.text.length > 0 ? 5 : 0
            anchors.centerIn: parent
            VectorIcon {
                visible: overlayButton.iconName.length > 0
                anchors.verticalCenter: parent.verticalCenter
                name: overlayButton.iconName
                tint: overlayButton.contentTint
                iconSize: overlayButton.iconSize
            }
            Text {
                visible: overlayButton.text.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: overlayButton.text
                font: overlayButton.font
                color: overlayButton.contentTint
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }
        background: Rectangle {
            radius: 8
            color: overlayButton.down
                ? "#48ffffff"
                : overlayButton.hovered || overlayButton.activeFocus
                    ? "#29ffffff"
                    : overlayButton.activeHighlight ? "#1cb6a4ff" : "transparent"
            Behavior on color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
        }
    }

    component ProgressSlider: Slider {
        id: rail
        property real hoverX: -1
        readonly property bool railHovered: railHoverHandler.hovered
        readonly property bool validHover: railHovered && hoverX >= 0
        readonly property bool expanded: railHovered || pressed
        readonly property real hoverFraction: rail.availableWidth > 0 && hoverX >= 0
            ? Math.max(0, Math.min(1, (hoverX - rail.leftPadding) / rail.availableWidth))
            : 0
        implicitHeight: 28
        leftPadding: 0
        rightPadding: 0
        Accessible.name: "播放进度"

        HoverHandler {
            id: railHoverHandler
            onPointChanged: {
                if (hovered)
                    rail.hoverX = point.position.x;
            }
            onHoveredChanged: {
                if (!hovered)
                    rail.hoverX = -1;
            }
        }

        Rectangle {
            id: hoverTooltip
            visible: opacity > 0.01
            opacity: rail.enabled && (rail.validHover || rail.pressed) ? 1 : 0
            y: -height - 4
            x: Math.round(Math.max(0, Math.min(rail.width - width,
                (rail.pressed ? rail.visualPosition : rail.hoverFraction) * rail.width - width / 2)))
            width: hoverTimeText.implicitWidth + 14
            height: 24
            radius: 6
            color: "#e6171624"
            border.width: 1
            border.color: "#2bffffff"
            Behavior on opacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
            Text {
                id: hoverTimeText
                anchors.centerIn: parent
                color: "#ffffff"
                font.pixelSize: 11
                font.weight: Font.Medium
                text: shell.timeLabel((rail.pressed ? rail.visualPosition : rail.hoverFraction) * rail.to)
            }
        }

        background: Rectangle {
            x: rail.leftPadding
            y: Math.round(rail.topPadding + (rail.availableHeight - height) / 2)
            width: rail.availableWidth
            height: rail.expanded ? 6 : 4
            radius: height / 2
            color: "#4dffffff"
            Rectangle {
                visible: rail.enabled && rail.validHover && !rail.pressed
                width: Math.round(rail.hoverFraction * parent.width)
                height: parent.height
                radius: parent.radius
                color: "#38ffffff"
            }
            Rectangle {
                width: rail.visualPosition * parent.width
                height: parent.height
                radius: parent.radius
                color: "#b6a4ff"
            }
        }
        handle: Item {
            x: Math.round(rail.leftPadding + rail.visualPosition * (rail.availableWidth - width))
            y: Math.round(rail.topPadding + (rail.availableHeight - height) / 2)
            width: 16
            height: 16
            Rectangle {
                anchors.centerIn: parent
                width: 16
                height: 16
                radius: 8
                color: "#45b6a4ff"
                opacity: rail.expanded ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            }
            Rectangle {
                anchors.centerIn: parent
                width: rail.expanded ? 12 : 10
                height: width
                radius: width / 2
                color: "#ffffff"
                border.width: rail.activeFocus ? 1.5 : 0
                border.color: "#b6a4ff"
            }
        }
    }

    FileDialog {
        id: subtitleDialog
        title: "选择外挂字幕"
        nameFilters: ["字幕 (*.ass *.ssa *.srt *.vtt)", "全部文件 (*)"]
        onAccepted: playback.loadSubtitle(selectedFile)
    }

    FileDialog {
        id: danmakuDialog
        title: "导入本地弹幕"
        nameFilters: ["弹幕 XML (*.xml)"]
        onAccepted: {
            shell.showDanmaku = true;
            playback.loadDanmaku(selectedFile);
        }
    }

    Shortcut {
        sequence: "Ctrl+F"
        enabled: !shell.isFullscreen
        onActivated: {
            searchField.forceActiveFocus();
            searchField.selectAll();
        }
    }
    Shortcut {
        sequence: "Space"
        enabled: shell.route === "player" && !searchField.activeFocus
        onActivated: {
            playback.togglePause();
            screen.triggerPlaybackPulse();
        }
    }
    Shortcut {
        sequence: "Left"
        enabled: shell.route === "player" && playback.duration > 0 && !searchField.activeFocus
        onActivated: playback.seek(Math.max(0, playback.position - 5))
    }
    Shortcut {
        sequence: "Right"
        enabled: shell.route === "player" && playback.duration > 0 && !searchField.activeFocus
        onActivated: playback.seek(Math.min(playback.duration, playback.position + 5))
    }
    Shortcut {
        sequence: "F11"
        enabled: shell.route === "player"
        onActivated: shell.toggleFullscreen()
    }
    Shortcut {
        sequence: "Escape"
        enabled: shell.isFullscreen
        onActivated: shell.setFullscreenMode(false)
    }

    Rectangle {
        id: rootSurface
        objectName: "animePlayerSurface"
        anchors.fill: parent
        color: shell.paletteCanvas
        transformOrigin: Item.Center
        RowLayout {
            anchors.fill: parent
            spacing: 0

            Rectangle {
                id: sidebar
                Layout.preferredWidth: 196
                Layout.fillHeight: true
                visible: !shell.isFullscreen
                color: shell.paletteSidebar

                Rectangle {
                    anchors.right: parent.right
                    width: 1
                    height: parent.height
                    color: shell.paletteStroke
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.topMargin: 24
                    anchors.bottomMargin: 18
                    anchors.leftMargin: 13
                    anchors.rightMargin: 13
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 6
                        Layout.bottomMargin: 26
                        spacing: 10
                        Rectangle {
                            implicitWidth: 36
                            implicitHeight: 36
                            radius: 10
                            color: shell.paletteAccent
                            VectorIcon {
                                anchors.centerIn: parent
                                name: "play"
                                tint: shell.paletteOnAccent
                                iconSize: 18
                            }
                        }
                        Label {
                            text: "Anime Player"
                            color: shell.paletteText
                            font.pixelSize: 15
                            font.bold: true
                        }
                    }
                    NavigationItem {
                        Layout.fillWidth: true
                        text: "发现"
                        iconName: "discover"
                        routeName: "discover"
                    }
                    NavigationItem {
                        Layout.fillWidth: true
                        text: "追番"
                        iconName: "following"
                        routeName: "following"
                    }
                    NavigationItem {
                        Layout.fillWidth: true
                        text: "片库"
                        iconName: "library"
                        routeName: "library"
                    }
                    NavigationItem {
                        Layout.fillWidth: true
                        text: "下载"
                        iconName: "downloads"
                        routeName: "downloads"
                    }
                    NavigationItem {
                        Layout.fillWidth: true
                        text: "预约"
                        iconName: "reserve"
                        routeName: "reservations"
                    }
                    Item {
                        Layout.fillHeight: true
                    }
                    NavigationItem {
                        Layout.fillWidth: true
                        text: "设置"
                        iconName: "settings"
                        routeName: "settings"
                    }
                    Label {
                        objectName: "sidebarVersion"
                        visible: shell.versionLabel.length > 0
                        Layout.fillWidth: true
                        Layout.topMargin: 6
                        Layout.leftMargin: 13
                        text: shell.versionLabel
                        color: shell.paletteFaint
                        font.pixelSize: 11
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 66
                    color: shell.paletteCanvas
                    visible: !shell.isFullscreen
                    Rectangle {
                        anchors.bottom: parent.bottom
                        height: 1
                        width: parent.width
                        color: shell.paletteStroke
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 30
                        anchors.rightMargin: 30
                        spacing: 10

                        TextField {
                            id: searchField
                            Layout.preferredWidth: Math.min(440, parent.width * 0.72)
                            implicitHeight: 39
                            placeholderText: "搜索番剧"
                            placeholderTextColor: shell.paletteFaint
                            color: shell.paletteText
                            font.pixelSize: 13
                            leftPadding: 38
                            rightPadding: searchField.text.length > 0 ? 34 : 14
                            selectByMouse: true
                            onAccepted: shell.performSearch()
                            VectorIcon {
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                name: "search"
                                tint: searchField.activeFocus ? shell.paletteAccent : shell.paletteFaint
                                iconSize: 16
                            }
                            Button {
                                id: clearSearchBtn
                                visible: searchField.text.length > 0
                                anchors.right: parent.right
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                width: 24
                                height: 24
                                focusPolicy: Qt.NoFocus
                                Accessible.name: "清空搜索"
                                contentItem: VectorIcon {
                                    anchors.centerIn: parent
                                    name: "clear"
                                    tint: shell.paletteMuted
                                    iconSize: 13
                                }
                                background: Rectangle {
                                    radius: 12
                                    color: clearSearchBtn.hovered ? shell.paletteRaised : "transparent"
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                }
                                onClicked: {
                                    searchField.clear();
                                    if (shell.searchActive)
                                        shell.resetSearch();
                                }
                            }
                            background: Rectangle {
                                color: shell.paletteSidebar
                                border.color: searchField.activeFocus ? shell.paletteAccent : shell.paletteStroke
                                border.width: 1
                                radius: 9
                                Behavior on border.color { ColorAnimation { duration: 140 } }
                            }
                        }

                        Action {
                            text: "搜索"
                            iconName: "search"
                            iconSize: 14
                            onClicked: shell.performSearch()
                        }
                        Item {
                            Layout.fillWidth: true
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    RoutePane {
                        id: browsePane
                        active: shell.route === "discover" || shell.route === "following"
                        property string lastSubRoute: "discover"

                        Connections {
                            target: shell
                            function onRouteChanged() {
                                if (shell.route === "discover" || shell.route === "following") {
                                    if (!smokeMode && browsePane.visible && browsePane.lastSubRoute !== shell.route)
                                        browseTabPulse.restart();
                                    browsePane.lastSubRoute = shell.route;
                                }
                            }
                        }

                        NumberAnimation {
                            id: browseTabPulse
                            target: browseColumn
                            property: "opacity"
                            from: 0.45
                            to: 1
                            duration: 140
                            easing.type: Easing.OutCubic
                        }

                        ScrollView {
                            id: browseScroll
                            anchors.fill: parent
                            clip: true
                            contentWidth: availableWidth
                            contentHeight: browseColumn.implicitHeight
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                            FastWheel { targetView: browseScroll; stepPx: 220 }
                            readonly property real viewportTop: contentItem ? contentItem.contentY || 0 : 0
                            readonly property real shelfWidth: Math.max(260, availableWidth - 60)
                            readonly property var followed: browsePane.visible && shell.route === "following" ? app.follows : []
                            readonly property var featuredCards: browsePane.visible && shell.homeDiscovery ? app.featured || [] : []

                            ColumnLayout {
                                id: browseColumn
                                width: browseScroll.availableWidth
                                spacing: 14

                                Item {
                                    Layout.preferredHeight: 11
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    Label {
                                        Layout.fillWidth: true
                                        text: shell.route === "following" ? "我的追番" : shell.searchActive ? "搜索结果" : "发现"
                                        color: shell.paletteText
                                        font.bold: true
                                        font.pixelSize: 26
                                    }
                                    Action {
                                        visible: shell.route === "discover" && shell.searchActive
                                        text: "返回新番"
                                        iconName: "back"
                                        iconSize: 14
                                        quiet: true
                                        onClicked: shell.resetSearch()
                                    }
                                    Action {
                                        visible: shell.route === "following" || !shell.searchActive
                                        text: shell.route === "following" ? "检查更新" : "刷新"
                                        iconName: "refresh"
                                        iconSize: 14
                                        onClicked: {
                                            if (shell.route === "following")
                                                app.refresh();
                                            else
                                                app.showCalendar(true);
                                        }
                                    }
                                }

                                Rectangle {
                                    id: featuredPanel
                                    objectName: "discoveryFeatured"
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    Layout.preferredHeight: featuredContent.implicitHeight + 26
                                    visible: shell.homeDiscovery
                                    radius: 12
                                    color: shell.darkTheme ? "#1d1a2a" : shell.palettePanel
                                    border.color: shell.darkTheme ? "#352e48" : shell.paletteStroke

                                    ColumnLayout {
                                        id: featuredContent
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.leftMargin: 14
                                        anchors.rightMargin: 14
                                        anchors.topMargin: 13
                                        spacing: 8
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 5
                                            Label {
                                                Layout.fillWidth: true
                                                text: "注目动画"
                                                color: shell.paletteText
                                                font.bold: true
                                                font.pixelSize: 17
                                            }
                                            Action {
                                                visible: recommendations.contentWidth > recommendations.width
                                                text: "‹"
                                                quiet: true
                                                implicitWidth: 32
                                                leftPadding: 0
                                                rightPadding: 0
                                                enabled: recommendations.contentX > 0
                                                Accessible.name: "上一组注目动画"
                                                onClicked: recommendations.contentX = Math.max(0, recommendations.contentX - recommendations.width * 0.65)
                                            }
                                            Action {
                                                visible: recommendations.contentWidth > recommendations.width
                                                text: "›"
                                                quiet: true
                                                implicitWidth: 32
                                                leftPadding: 0
                                                rightPadding: 0
                                                enabled: recommendations.contentX + recommendations.width < recommendations.contentWidth - 1
                                                Accessible.name: "下一组注目动画"
                                                onClicked: recommendations.contentX = Math.min(recommendations.contentWidth - recommendations.width, recommendations.contentX + recommendations.width * 0.65)
                                            }
                                        }
                                        Caption {
                                            Layout.fillWidth: true
                                            text: app.featuredStatus || (recommendations.count === 0 ? "暂无推荐" : "")
                                            visible: text.length > 0
                                        }
                                        ListView {
                                            id: recommendations
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 188
                                            visible: count > 0
                                            orientation: ListView.Horizontal
                                            boundsBehavior: Flickable.StopAtBounds
                                            clip: true
                                            spacing: 11
                                            cacheBuffer: 122
                                            model: browseScroll.featuredCards
                                            Behavior on contentX {
                                                enabled: !smokeMode
                                                NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
                                            }
                                            delegate: PosterCard {
                                                id: recommended
                                                required property var modelData
                                                required property int index
                                                readonly property real tileX: index * (width + recommendations.spacing)
                                                readonly property real topInPage: featuredPanel.y + featuredContent.y + recommendations.y
                                                readonly property real viewRight: recommendations.contentX + recommendations.width
                                                readonly property bool panelVisible: topInPage + height >= browseScroll.viewportTop && topInPage <= browseScroll.viewportTop + browseScroll.height
                                                readonly property bool panelNear: topInPage > browseScroll.viewportTop + browseScroll.height && topInPage <= browseScroll.viewportTop + browseScroll.height + height
                                                readonly property bool horizontalVisible: tileX + width >= recommendations.contentX && tileX <= viewRight
                                                readonly property bool horizontalNear: tileX > viewRight && tileX <= viewRight + width + recommendations.spacing
                                                width: 110
                                                height: implicitHeight
                                                compact: true
                                                secondaryText: ""
                                                entry: modelData
                                                loadArtwork: (panelVisible && (horizontalVisible || horizontalNear)) || (panelNear && horizontalVisible)
                                                prefetchArtwork: !panelVisible || !horizontalVisible
                                            }
                                        }
                                    }
                                }

                                Label {
                                    visible: shell.homeDiscovery
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    text: "本周新番"
                                    color: shell.paletteText
                                    font.bold: true
                                    font.pixelSize: 20
                                }

                                RowLayout {
                                    visible: shell.route === "discover"
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    spacing: 8

                                    Rectangle {
                                        visible: shell.homeDiscovery
                                        implicitWidth: modeSwitch.implicitWidth + 8
                                        implicitHeight: modeSwitch.implicitHeight + 8
                                        radius: 10
                                        border.color: shell.paletteStroke
                                        color: shell.paletteSidebar
                                        RowLayout {
                                            id: modeSwitch
                                            anchors.centerIn: parent
                                            spacing: 3
                                            Action {
                                                objectName: "discoveryGridMode"
                                                text: "网格模式"
                                                iconName: "grid"
                                                iconSize: 14
                                                primary: app.discoveryMode !== "schedule"
                                                quiet: true
                                                onClicked: app.setDiscoveryMode("grid")
                                            }
                                            Action {
                                                objectName: "discoveryScheduleMode"
                                                text: "追番模式"
                                                iconName: "calendar"
                                                iconSize: 14
                                                primary: app.discoveryMode === "schedule"
                                                quiet: true
                                                onClicked: app.setDiscoveryMode("schedule")
                                            }
                                        }
                                    }

                                    DiscoverySelect {
                                        objectName: "discoverySort"
                                        Layout.preferredWidth: 118
                                        model: ["按热度", "按评分", "按名称"]
                                        currentIndex: Math.max(0, shell.sortValues.indexOf(app.sortMode))
                                        Accessible.name: "番剧排序"
                                        onActivated: function (index) {
                                            app.setSortMode(shell.sortValues[index]);
                                        }
                                    }

                                    Action {
                                        objectName: "discoveryShowFilters"
                                        readonly property int count: shell.activeFilterCount()
                                        text: count > 0 ? "筛选 · " + count : "筛选"
                                        iconName: "filter"
                                        iconSize: 14
                                        primary: shell.filtersOpen
                                        onClicked: shell.filtersOpen = !shell.filtersOpen
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                    }
                                }

                                Rectangle {
                                    id: optionsPanel
                                    readonly property bool shown: shell.route === "discover" && shell.filtersOpen
                                    visible: shown || opacity > 0.01
                                    opacity: shown ? 1 : 0
                                    clip: true
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    Layout.preferredHeight: shown ? filterInputs.implicitHeight + 26 : 0
                                    radius: 10
                                    color: shell.paletteSidebar
                                    border.color: shell.paletteStroke
                                    Behavior on Layout.preferredHeight {
                                        enabled: !smokeMode
                                        NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on opacity {
                                        enabled: !smokeMode
                                        NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
                                    }

                                    ColumnLayout {
                                        id: filterInputs
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.margins: 13
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Caption {
                                                Layout.preferredWidth: 55
                                                text: "类型"
                                            }
                                            Repeater {
                                                model: [
                                                    { key: "tv", name: "TV" },
                                                    { key: "movie", name: "剧场版" },
                                                    { key: "ova", name: "OVA" }
                                                ]
                                                delegate: FacetSelect {
                                                    required property var modelData
                                                    facetKey: modelData.key
                                                    facetName: modelData.name
                                                }
                                            }
                                            Item { Layout.fillWidth: true }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Caption {
                                                Layout.preferredWidth: 55
                                                text: "地区"
                                            }
                                            Repeater {
                                                model: [
                                                    { key: "japanese", name: "日本" },
                                                    { key: "chinese", name: "中国" }
                                                ]
                                                delegate: FacetSelect {
                                                    required property var modelData
                                                    facetKey: modelData.key
                                                    facetName: modelData.name
                                                }
                                            }
                                            Item { Layout.fillWidth: true }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Caption {
                                                Layout.preferredWidth: 55
                                                text: "标题筛选"
                                            }
                                            DiscoverySelect {
                                                id: patternMode
                                                objectName: "discoveryPatternMode"
                                                Layout.preferredWidth: 108
                                                model: ["不限", "包含文字", "排除文字", "包含正则", "排除正则"]
                                                currentIndex: shell.filterValues().patternMode
                                                Accessible.name: "标题匹配方式"
                                                onActivated: function (index) {
                                                    if (index === 0)
                                                        shell.applyTitleFilter(0, "");
                                                    else
                                                        patternField.forceActiveFocus();
                                                }
                                            }
                                            TextField {
                                                id: patternField
                                                objectName: "discoveryPattern"
                                                Layout.fillWidth: true
                                                implicitHeight: 36
                                                leftPadding: 11
                                                rightPadding: 11
                                                color: shell.paletteText
                                                placeholderTextColor: shell.paletteFaint
                                                text: shell.filterValues().pattern
                                                placeholderText: patternMode.currentIndex >= 3 ? "例如 剧场版|总集篇" : "输入标题中的文字"
                                                selectByMouse: true
                                                enabled: patternMode.currentIndex > 0
                                                maximumLength: 128
                                                onAccepted: shell.applyTitleFilter(patternMode.currentIndex, text)
                                                background: Rectangle {
                                                    radius: 8
                                                    color: shell.palettePanel
                                                    border.color: patternField.activeFocus ? shell.paletteAccent : shell.paletteStroke
                                                    border.width: 1
                                                    Behavior on border.color { ColorAnimation { duration: 130 } }
                                                }
                                            }
                                            Action {
                                                text: "应用"
                                                enabled: patternMode.currentIndex > 0
                                                onClicked: shell.applyTitleFilter(patternMode.currentIndex, patternField.text)
                                            }
                                            Action {
                                                text: "重置"
                                                quiet: true
                                                onClicked: {
                                                    patternField.clear();
                                                    app.setDiscoveryFilters({
                                                        tv: 0,
                                                        movie: 0,
                                                        ova: 0,
                                                        japanese: 0,
                                                        chinese: 0,
                                                        patternMode: 0,
                                                        pattern: ""
                                                    });
                                                }
                                            }
                                        }

                                        Caption {
                                            Layout.fillWidth: true
                                            text: app.filterError || ""
                                            visible: text.length > 0
                                            elide: Text.ElideNone
                                            wrapMode: Text.Wrap
                                            color: shell.paletteWarning
                                        }
                                    }
                                }

                                Caption {
                                    visible: shell.route === "discover" && app.discoveryEnriching
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    horizontalAlignment: Text.AlignRight
                                    text: "正在补全番剧分类"
                                }

                                EmptyState {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    visible: shell.route === "following" ? browseScroll.followed.length === 0 : shell.discoveryEntries.length === 0
                                    iconName: shell.route === "following" ? "following" : "discover"
                                    heading: shell.route === "following" ? "暂无追番" : app.loading ? "正在加载" : app.discoveryEnriching ? "正在补全番剧分类" : shell.searchActive ? "未找到番剧" : "暂无符合条件的番剧"
                                    message: shell.route === "following" ? "在番剧详情添加追番。" : app.loading || app.discoveryEnriching ? "" : shell.activeFilterCount() > 0 ? "可调整筛选条件。" : shell.searchActive ? "试试作品原名或简称。" : "可以刷新列表或直接搜索作品。"
                                }

                                CatalogShelf {
                                    id: cardGrid
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    visible: !shell.scheduleView && entries.length > 0
                                    opacity: visible ? 1 : 0
                                    Behavior on opacity { enabled: !smokeMode; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    entries: !browsePane.visible || shell.scheduleView ? [] : shell.route === "following" ? browseScroll.followed : shell.discoveryEntries
                                    shelfWidth: browseScroll.shelfWidth
                                    topOnPage: y
                                    viewportTop: browseScroll.viewportTop
                                    viewportHeight: browseScroll.height
                                }

                                ColumnLayout {
                                    id: grouped
                                    objectName: "discoverySchedule"
                                    visible: shell.scheduleView
                                    opacity: visible ? 1 : 0
                                    Behavior on opacity { enabled: !smokeMode; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    spacing: 12

                                    Repeater {
                                        model: shell.scheduleView ? shell.scheduleGroups(shell.discoveryEntries) : []
                                        delegate: ColumnLayout {
                                            id: section
                                            required property var modelData
                                            Layout.fillWidth: true
                                            spacing: 8
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 12
                                                Label {
                                                    text: section.modelData.title
                                                    color: shell.paletteAccent
                                                    font.bold: true
                                                    font.pixelSize: 15
                                                }
                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    implicitHeight: 1
                                                    color: shell.paletteStroke
                                                }
                                            }

                                            CatalogShelf {
                                                id: sectionGrid
                                                Layout.fillWidth: true
                                                entries: section.modelData.entries
                                                shelfWidth: browseScroll.shelfWidth
                                                topOnPage: grouped.y + section.y + y
                                                viewportTop: browseScroll.viewportTop
                                                viewportHeight: browseScroll.height
                                                showWeekday: false
                                            }
                                        }
                                    }
                                }

                                Item {
                                    Layout.preferredHeight: 14
                                }
                            }
                        }
                    }

                    RoutePane {
                        id: detailPane
                        active: shell.route === "detail"

                        ScrollView {
                            id: detailsScroll
                            anchors.fill: parent
                            clip: true
                            contentWidth: availableWidth
                            contentHeight: detailColumn.implicitHeight
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                            FastWheel { targetView: detailsScroll; stepPx: 185 }

                            ColumnLayout {
                                id: detailColumn
                                width: detailsScroll.availableWidth
                                spacing: 17
                                Item {
                                    Layout.preferredHeight: 10
                                }

                                Action {
                                    Layout.leftMargin: 30
                                    text: "返回"
                                    iconName: "back"
                                    iconSize: 14
                                    quiet: true
                                    onClicked: shell.go(shell.detailOrigin)
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    spacing: 24

                                    Poster {
                                        Layout.preferredWidth: 156
                                        Layout.preferredHeight: 215
                                        Layout.alignment: Qt.AlignTop
                                        artwork: app.detail.image || ""
                                        caption: app.detail.title || ""
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignTop
                                        spacing: 11
                                        Label {
                                            Layout.fillWidth: true
                                            text: app.detail.title || "番剧详情"
                                            textFormat: Text.PlainText
                                            font.pixelSize: 27
                                            font.bold: true
                                            color: shell.paletteText
                                            wrapMode: Text.Wrap
                                            maximumLineCount: 2
                                            elide: Text.ElideRight
                                        }
                                        ScoreStars {
                                            objectName: "subjectScoreStars"
                                            score: Number(app.detail.score) || 0
                                        }
                                        Label {
                                            Layout.fillWidth: true
                                            text: app.detail.summary || "暂无简介"
                                            textFormat: Text.PlainText
                                            color: shell.paletteMuted
                                            font.pixelSize: 14
                                            wrapMode: Text.Wrap
                                        }
                                        RowLayout {
                                            spacing: 9
                                            Action {
                                                text: app.isFollowing ? "已追番 · 取消" : "追番"
                                                iconName: "following"
                                                iconSize: 14
                                                primary: !app.isFollowing
                                                enabled: !!app.detail.id
                                                onClicked: app.toggleFollow()
                                            }
                                            Action {
                                                text: "检查更新"
                                                iconName: "refresh"
                                                iconSize: 14
                                                enabled: !!app.detail.id
                                                quiet: true
                                                onClicked: app.refresh()
                                            }
                                        }
                                    }
                                }

                                Label {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    text: "分集"
                                    color: shell.paletteText
                                    font.bold: true
                                    font.pixelSize: 20
                                }

                                Caption {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    text: app.loading ? "正在获取分集" : "暂无分集信息"
                                    visible: !app.episodes || app.episodes.length === 0
                                }

                                Repeater {
                                    model: detailPane.visible ? app.episodes : []
                                    delegate: Rectangle {
                                        id: episodeRow
                                        required property var modelData
                                        readonly property string episodePath: modelData.path || ""
                                        readonly property string episodeAction: modelData.action || (episodePath ? "play" : "")
                                        readonly property string actionLabel: shell.episodeActionLabel(episodeAction)
                                        readonly property string stateText: shell.stateLabel(modelData.state)
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 30
                                        Layout.rightMargin: 30
                                        implicitHeight: 56
                                        radius: 9
                                        color: detailRowHover.hovered ? shell.paletteRaised : shell.paletteSidebar
                                        border.color: detailRowHover.hovered ? shell.paletteAccent : shell.paletteStroke
                                        Behavior on color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                        Behavior on border.color { ColorAnimation { duration: 130 } }

                                        HoverHandler { id: detailRowHover }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 14
                                            anchors.rightMargin: 10
                                            spacing: 11
                                            Label {
                                                Layout.preferredWidth: 86
                                                text: "第 " + episodeRow.modelData.number + " 集"
                                                color: shell.paletteText
                                                font.bold: true
                                                font.pixelSize: 13
                                            }
                                            Caption {
                                                Layout.fillWidth: true
                                                text: episodeRow.modelData.title || ""
                                                textFormat: Text.PlainText
                                            }
                                            Caption {
                                                objectName: "episodeState-" + episodeRow.modelData.number
                                                Layout.maximumWidth: 230
                                                text: episodeRow.stateText
                                                visible: text.length > 0 && text !== episodeRow.actionLabel
                                                color: episodeRow.episodePath ? shell.paletteSuccess : shell.paletteMuted
                                            }
                                            Action {
                                                objectName: "episodeAction-" + episodeRow.modelData.number
                                                visible: episodeRow.actionLabel.length > 0
                                                enabled: !["checking", "pending"].includes(episodeRow.episodeAction)
                                                Layout.preferredWidth: 84
                                                text: episodeRow.actionLabel
                                                Accessible.name: "第 " + episodeRow.modelData.number + " 集" + text
                                                primary: episodeRow.episodeAction === "play" || episodeRow.episodeAction === "download"
                                                quiet: episodeRow.episodeAction === "reserved"
                                                onClicked: {
                                                    if (episodeRow.episodeAction === "play")
                                                        shell.openVideo(episodeRow.episodePath);
                                                    else if (episodeRow.episodeAction === "reserved")
                                                        app.cancelReservation(episodeRow.modelData.number);
                                                    else
                                                        app.requestEpisode(episodeRow.modelData.number);
                                                }
                                            }
                                        }
                                    }
                                }
                                Item {
                                    Layout.preferredHeight: 14
                                }
                            }
                        }
                    }

                    RoutePane {
                        id: collectionPane
                        active: shell.route === "library" || shell.route === "downloads" || shell.route === "reservations"
                        property string lastSubRoute: "library"
                        readonly property bool groupedMode: shell.route === "library" || shell.route === "reservations"
                        readonly property var groupedEntries: !visible || !groupedMode ? []
                            : shell.animeGroups(shell.route === "library" ? app.media : app.reservations)

                        ListModel {
                            id: downloadTasksModel
                        }

                        function syncDownloadTasks() {
                            if (!collectionPane.visible || shell.route !== "downloads") {
                                if (downloadTasksModel.count > 0)
                                    downloadTasksModel.clear();
                                return;
                            }
                            const source = app.tasks || [];
                            const incomingHashes = Object.create(null);
                            for (const row of source)
                                incomingHashes[String(row.hash || "")] = true;
                            for (let i = downloadTasksModel.count - 1; i >= 0; --i) {
                                if (!incomingHashes[downloadTasksModel.get(i).hash])
                                    downloadTasksModel.remove(i);
                            }
                            for (let idx = 0; idx < source.length; ++idx) {
                                const item = source[idx];
                                const itemHash = String(item.hash || "");
                                const nextBp = Math.max(0, Math.min(10000, Math.round((Number(item.percent) || 0) * 100)));
                                const record = {
                                    hash: itemHash,
                                    title: String(item.title || "未命名"),
                                    episode: Number(item.episode) || 0,
                                    state: String(item.state || ""),
                                    detail: String(item.detail || ""),
                                    percentBp: nextBp
                                };
                                let existingIdx = -1;
                                for (let j = idx; j < downloadTasksModel.count; ++j) {
                                    if (downloadTasksModel.get(j).hash === itemHash) {
                                        existingIdx = j;
                                        break;
                                    }
                                }
                                if (existingIdx === -1) {
                                    downloadTasksModel.insert(idx, record);
                                } else {
                                    if (existingIdx !== idx)
                                        downloadTasksModel.move(existingIdx, idx, 1);
                                    const cur = downloadTasksModel.get(idx);
                                    if (cur.title !== record.title)
                                        downloadTasksModel.setProperty(idx, "title", record.title);
                                    if (cur.episode !== record.episode)
                                        downloadTasksModel.setProperty(idx, "episode", record.episode);
                                    if (cur.state !== record.state)
                                        downloadTasksModel.setProperty(idx, "state", record.state);
                                    if (cur.detail !== record.detail)
                                        downloadTasksModel.setProperty(idx, "detail", record.detail);
                                    if (cur.percentBp !== record.percentBp)
                                        downloadTasksModel.setProperty(idx, "percentBp", record.percentBp);
                                }
                            }
                        }

                        Component.onCompleted: syncDownloadTasks()
                        onVisibleChanged: syncDownloadTasks()

                        Connections {
                            target: app
                            ignoreUnknownSignals: true
                            function onTasksChanged() { collectionPane.syncDownloadTasks(); }
                            function onLibraryChanged() { collectionPane.syncDownloadTasks(); }
                        }

                        Connections {
                            target: shell
                            function onRouteChanged() {
                                collectionPane.syncDownloadTasks();
                                if (shell.route === "library" || shell.route === "downloads" || shell.route === "reservations") {
                                    if (!smokeMode && collectionPane.visible && collectionPane.lastSubRoute !== shell.route)
                                        collectionTabPulse.restart();
                                    collectionPane.lastSubRoute = shell.route;
                                }
                            }
                        }

                        NumberAnimation {
                            id: collectionTabPulse
                            target: collectionColumn
                            property: "opacity"
                            from: 0.45
                            to: 1
                            duration: 140
                            easing.type: Easing.OutCubic
                        }

                        ScrollView {
                            id: collectionScroll
                            anchors.fill: parent
                            clip: true
                            contentWidth: availableWidth
                            contentHeight: collectionColumn.implicitHeight
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                            FastWheel { targetView: collectionScroll; stepPx: 185 }

                            ColumnLayout {
                                id: collectionColumn
                                width: collectionScroll.availableWidth
                                spacing: 12
                                Item {
                                    Layout.preferredHeight: 17
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    Layout.bottomMargin: 4
                                    Label {
                                        Layout.fillWidth: true
                                        text: shell.route === "library" ? "本地片库" : shell.route === "reservations" ? "预约" : "下载"
                                        color: shell.paletteText
                                        font.pixelSize: 26
                                        font.bold: true
                                    }
                                    Action {
                                        visible: shell.route === "downloads" || shell.route === "reservations"
                                        text: "检查更新"
                                        iconName: "refresh"
                                        iconSize: 14
                                        onClicked: app.refresh()
                                    }
                                }

                                EmptyState {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    visible: collectionPane.groupedMode
                                        ? collectionPane.groupedEntries.length === 0
                                        : downloadTasksModel.count === 0
                                    heading: shell.route === "library" ? "片库为空" : shell.route === "reservations" ? "暂无预约分集" : "暂无下载任务"
                                    iconName: shell.route === "library" ? "library" : shell.route === "reservations" ? "reserve" : "downloads"
                                    message: shell.route === "library"
                                        ? "在发现页追番或下载分集后将自动入库。"
                                        : shell.route === "reservations"
                                            ? "在番剧详情预约尚未出资源的集数，或追番后自动预约后续集数。"
                                            : "符合选种条件的新集会自动加入这里。"
                                }

                                // Grouped anime cards for 本地片库 & 预约 (ordered A2, A1, B1 by latest activity)
                                Repeater {
                                    id: groupedCollectionRepeater
                                    model: collectionPane.groupedEntries
                                    delegate: Rectangle {
                                        id: animeGroupCard
                                        required property var modelData
                                        required property int index
                                        objectName: (shell.route === "reservations" ? "reservationGroup-" : "libraryGroup-") + animeGroupCard.index
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 30
                                        Layout.rightMargin: 30
                                        implicitHeight: groupInnerColumn.implicitHeight + 20
                                        radius: 11
                                        color: shell.paletteSidebar
                                        border.color: shell.paletteStroke
                                        border.width: 1

                                        ColumnLayout {
                                            id: groupInnerColumn
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: 10
                                            spacing: 6

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.leftMargin: 4
                                                Layout.rightMargin: 4
                                                spacing: 10

                                                Rectangle {
                                                    Layout.preferredWidth: 32
                                                    Layout.preferredHeight: 32
                                                    radius: 8
                                                    color: shell.paletteSelected
                                                    VectorIcon {
                                                        anchors.centerIn: parent
                                                        name: shell.route === "reservations" ? "reserve" : "library"
                                                        tint: shell.paletteAccent
                                                        iconSize: 16
                                                    }
                                                }

                                                Label {
                                                    Layout.fillWidth: true
                                                    text: animeGroupCard.modelData.title || "未命名"
                                                    textFormat: Text.PlainText
                                                    color: shell.paletteText
                                                    font.pixelSize: 15
                                                    font.bold: true
                                                    elide: Text.ElideRight
                                                }

                                                Rectangle {
                                                    implicitWidth: countBadgeText.implicitWidth + 14
                                                    implicitHeight: 22
                                                    radius: 11
                                                    color: shell.palettePanel
                                                    Caption {
                                                        id: countBadgeText
                                                        anchors.centerIn: parent
                                                        text: animeGroupCard.modelData.entries.length + " 集"
                                                        font.pixelSize: 11
                                                    }
                                                }

                                                Action {
                                                    visible: Number(animeGroupCard.modelData.subject) > 0
                                                    text: "查看详情"
                                                    implicitHeight: 30
                                                    leftPadding: 10
                                                    rightPadding: 10
                                                    font.pixelSize: 12
                                                    quiet: true
                                                    onClicked: shell.subject({
                                                        id: animeGroupCard.modelData.subject,
                                                        title: animeGroupCard.modelData.title
                                                    })
                                                }
                                            }

                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: 1
                                                color: shell.paletteStroke
                                            }

                                            Repeater {
                                                model: animeGroupCard.modelData.entries
                                                delegate: Rectangle {
                                                    id: groupedRow
                                                    required property var modelData
                                                    readonly property bool isLibrary: shell.route === "library"
                                                    readonly property bool canPlay: isLibrary && !!modelData.path && !modelData.deleted && modelData.available !== false
                                                    objectName: (isLibrary ? "libraryItem-" : "reservationItem-")
                                                        + (modelData.subject || 0) + "-" + (modelData.episode || 0)
                                                    Layout.fillWidth: true
                                                    implicitHeight: 52
                                                    radius: 8
                                                    color: groupedRowHover.hovered ? shell.paletteRaised : "transparent"
                                                    Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }

                                                    HoverHandler { id: groupedRowHover }

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 10
                                                        anchors.rightMargin: 8
                                                        spacing: 10

                                                        Label {
                                                            Layout.preferredWidth: 74
                                                            text: Number(groupedRow.modelData.episode) > 0
                                                                ? "第 " + groupedRow.modelData.episode + " 集"
                                                                : "本地视频"
                                                            color: shell.paletteText
                                                            font.pixelSize: 13
                                                            font.bold: true
                                                        }

                                                        Caption {
                                                            Layout.fillWidth: true
                                                            text: {
                                                                const item = groupedRow.modelData;
                                                                if (groupedRow.isLibrary) {
                                                                    return item.deleted ? "已清理"
                                                                        : !groupedRow.canPlay ? "文件缺失"
                                                                        : item.watched ? "已看"
                                                                        : "可播放";
                                                                }
                                                                const epTitle = item.episode_title || "";
                                                                const air = item.air_date || "";
                                                                if (epTitle && air) return epTitle + "  ·  " + air + " 更新";
                                                                if (epTitle) return epTitle;
                                                                if (air) return air + " 更新";
                                                                return "等待中文字幕资源";
                                                            }
                                                            textFormat: Text.PlainText
                                                            color: groupedRow.isLibrary && groupedRow.canPlay && !groupedRow.modelData.watched
                                                                ? shell.paletteSuccess : shell.paletteMuted
                                                        }

                                                        Action {
                                                            visible: groupedRow.isLibrary && groupedRow.canPlay
                                                            text: groupedRow.modelData.watched ? "标为未看" : "标为已看"
                                                            implicitHeight: 32
                                                            quiet: true
                                                            onClicked: app.markWatched(groupedRow.modelData.path, !groupedRow.modelData.watched)
                                                        }
                                                        Action {
                                                            visible: groupedRow.isLibrary && groupedRow.canPlay && !!groupedRow.modelData.managed
                                                            text: groupedRow.modelData.keep ? "取消保留" : "保留"
                                                            implicitHeight: 32
                                                            quiet: true
                                                            onClicked: app.keepEpisode(groupedRow.modelData.path, !groupedRow.modelData.keep)
                                                        }
                                                        Action {
                                                            visible: groupedRow.isLibrary && groupedRow.canPlay
                                                            text: "播放"
                                                            iconName: "play"
                                                            iconSize: 13
                                                            implicitHeight: 32
                                                            primary: true
                                                            onClicked: shell.openVideo(groupedRow.modelData.path)
                                                        }
                                                        Action {
                                                            objectName: "cancelReservation-" + (groupedRow.modelData.subject || 0) + "-" + (groupedRow.modelData.episode || 0)
                                                            visible: !groupedRow.isLibrary
                                                            text: "取消预约"
                                                            implicitHeight: 32
                                                            quiet: true
                                                            onClicked: app.cancelSubjectReservation(groupedRow.modelData.subject, groupedRow.modelData.episode)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Download tasks list (in-place model updates so delegates & progress bars never reset)
                                Repeater {
                                    id: downloadTaskRepeater
                                    objectName: "downloadTaskRepeater"
                                    model: downloadTasksModel
                                    delegate: Rectangle {
                                        id: collectionCard
                                        required property string hash
                                        required property string title
                                        required property int episode
                                        required property string state
                                        required property string detail
                                        required property int percentBp
                                        property bool readyForAnim: false
                                        Component.onCompleted: readyForAnim = true
                                        objectName: "downloadCard-" + hash
                                        readonly property bool failed: state === "failed" || state === "canceled" || state === "cancelled" || state === "error"
                                        readonly property bool transferable: state === "running" || state === "downloading" || state === "active" || state === "queued" || state === "waiting"
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 30
                                        Layout.rightMargin: 30
                                        implicitHeight: 90
                                        color: colCardHover.hovered ? shell.paletteRaised : shell.paletteSidebar
                                        radius: 10
                                        border.color: colCardHover.hovered ? shell.paletteAccent : shell.paletteStroke
                                        Behavior on color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                        Behavior on border.color { ColorAnimation { duration: 130 } }

                                        HoverHandler { id: colCardHover }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 14
                                            anchors.rightMargin: 12
                                            spacing: 10

                                            Rectangle {
                                                Layout.preferredWidth: 40
                                                Layout.preferredHeight: 40
                                                radius: 9
                                                color: shell.paletteSelected
                                                VectorIcon {
                                                    anchors.centerIn: parent
                                                    name: "downloads"
                                                    tint: shell.paletteAccent
                                                    iconSize: 18
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.leftMargin: 4
                                                spacing: 5
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: collectionCard.title || "未命名"
                                                    textFormat: Text.PlainText
                                                    color: shell.paletteText
                                                    font.pixelSize: 14
                                                    font.bold: true
                                                    elide: Text.ElideRight
                                                }
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    Caption {
                                                        objectName: "downloadMeta-" + collectionCard.hash
                                                        Layout.fillWidth: true
                                                        text: {
                                                            const ep = collectionCard.episode > 0 ? "第 " + collectionCard.episode + " 集  ·  " : "";
                                                            const stateText = shell.stateLabel(collectionCard.state);
                                                            const cleanDetail = (collectionCard.detail || "").replace(/^下载中\s*·\s*/, "");
                                                            if (cleanDetail && cleanDetail !== stateText)
                                                                return ep + stateText + "  ·  " + cleanDetail;
                                                            return ep + stateText;
                                                        }
                                                        color: collectionCard.failed ? shell.paletteWarning : shell.paletteMuted
                                                    }
                                                    Caption {
                                                        objectName: "downloadPercent-" + collectionCard.hash
                                                        visible: collectionCard.transferable
                                                        text: (collectionCard.percentBp / 100.0).toFixed(1) + "%"
                                                        color: shell.paletteMuted
                                                        font.bold: true
                                                    }
                                                }
                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 5
                                                    visible: collectionCard.transferable
                                                    color: shell.paletteTrack
                                                    radius: 2.5
                                                    Rectangle {
                                                        id: taskProgressFill
                                                        objectName: "downloadProgressFill-" + collectionCard.hash
                                                        height: parent.height
                                                        readonly property real targetRatio: Math.max(0, Math.min(1, collectionCard.percentBp / 10000.0))
                                                        property real displayRatio: targetRatio
                                                        Behavior on displayRatio {
                                                            enabled: !smokeMode && collectionCard.readyForAnim
                                                            NumberAnimation { duration: 160; easing.type: Easing.OutQuad }
                                                        }
                                                        width: parent.width * displayRatio
                                                        color: shell.paletteAccent
                                                        radius: 2.5
                                                    }
                                                }
                                            }

                                            Action {
                                                visible: collectionCard.failed
                                                text: "重试"
                                                onClicked: app.retry(collectionCard.hash)
                                            }
                                            Action {
                                                visible: collectionCard.transferable
                                                text: "取消"
                                                quiet: true
                                                onClicked: app.cancel(collectionCard.hash)
                                            }
                                        }
                                    }
                                }
                                Item {
                                    Layout.preferredHeight: 14
                                }
                            }
                        }
                    }

                    RoutePane {
                        id: settingsPane
                        active: shell.route === "settings"

                        ScrollView {
                            id: settingsScroll
                            anchors.fill: parent
                            clip: true
                            contentWidth: availableWidth
                            contentHeight: settingsColumn.implicitHeight
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                            FastWheel { targetView: settingsScroll; stepPx: 185 }

                            ColumnLayout {
                                id: settingsColumn
                                width: settingsScroll.availableWidth
                                spacing: 14
                                FolderDialog {
                                    id: mediaFolderDialog
                                    title: "选择视频存放位置"
                                    onAccepted: app.setMediaDirectory(selectedFolder)
                                }
                                Item {
                                    Layout.preferredHeight: 12
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    Label {
                                        Layout.fillWidth: true
                                        text: "设置"
                                        color: shell.paletteText
                                        font.pixelSize: 26
                                        font.bold: true
                                    }
                                    Rectangle {
                                        objectName: "settingsVersionBadge"
                                        visible: shell.versionLabel.length > 0
                                        implicitWidth: settingsVersionLabel.implicitWidth + 18
                                        implicitHeight: 26
                                        radius: 13
                                        color: shell.palettePanel
                                        border.color: shell.paletteStroke
                                        border.width: 1
                                        Label {
                                            id: settingsVersionLabel
                                            anchors.centerIn: parent
                                            text: "Anime Player " + shell.versionLabel
                                            color: shell.paletteMuted
                                            font.pixelSize: 12
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    Layout.preferredHeight: 68
                                    radius: 11
                                    color: shell.paletteSidebar
                                    border.color: shell.paletteStroke

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 16
                                        anchors.rightMargin: 16
                                        spacing: 12

                                        Label {
                                            Layout.fillWidth: true
                                            text: "界面主题"
                                            color: shell.paletteText
                                            font.bold: true
                                            font.pixelSize: 16
                                        }

                                        Rectangle {
                                            implicitWidth: themeRow.implicitWidth + 8
                                            implicitHeight: themeRow.implicitHeight + 8
                                            radius: 10
                                            color: shell.palettePanel
                                            border.color: shell.paletteStroke
                                            RowLayout {
                                                id: themeRow
                                                anchors.centerIn: parent
                                                spacing: 3

                                                Repeater {
                                                    model: ["明亮", "黑暗", "跟随系统"]
                                                    delegate: Action {
                                                        required property int index
                                                        required property string modelData
                                                        readonly property string mode: shell.themeModes[index]
                                                        objectName: "theme-" + mode
                                                        text: modelData
                                                        primary: shell.themeMode === mode
                                                        quiet: true
                                                        Accessible.name: "界面主题 " + text
                                                        onClicked: {
                                                            appearance.themeMode = mode;
                                                            appearance.sync();
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    Layout.preferredHeight: 150
                                    radius: 11
                                    color: shell.paletteSidebar
                                    border.color: shell.paletteStroke
                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 16
                                        spacing: 9
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label {
                                                Layout.fillWidth: true
                                                text: "清理已看片源"
                                                color: shell.paletteText
                                                font.bold: true
                                                font.pixelSize: 16
                                            }
                                            ModernSwitch {
                                                id: cleanupSwitch
                                                checked: app.cleanupEnabled
                                                Accessible.name: "清理已看片源"
                                                onToggled: app.setCleanup(checked, days.value)
                                            }
                                        }
                                        Caption {
                                            Layout.fillWidth: true
                                            text: "仅处理本应用下载的片源，移至系统回收站。"
                                            wrapMode: Text.Wrap
                                        }
                                        RowLayout {
                                            spacing: 8
                                            Caption {
                                                text: "保留天数"
                                            }
                                            ModernSpinBox {
                                                id: days
                                                from: 1
                                                to: 365
                                                editable: true
                                                value: app.keepDays
                                                enabled: cleanupSwitch.checked
                                                onValueModified: app.setCleanup(cleanupSwitch.checked, value)
                                            }
                                            Action {
                                                text: "清理到期片源"
                                                quiet: true
                                                enabled: cleanupSwitch.checked
                                                onClicked: app.cleanNow()
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    Layout.preferredHeight: storageColumn.implicitHeight + 32
                                    radius: 11
                                    color: shell.paletteSidebar
                                    border.color: shell.paletteStroke

                                    ColumnLayout {
                                        id: storageColumn
                                        anchors.fill: parent
                                        anchors.margins: 16
                                        spacing: 9
                                        Label {
                                            text: "存储位置"
                                            color: shell.paletteText
                                            font.bold: true
                                            font.pixelSize: 16
                                        }
                                        Caption {
                                            Layout.fillWidth: true
                                            text: "应用数据 · " + app.dataDirectory
                                            wrapMode: Text.WrapAnywhere
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Caption {
                                                Layout.fillWidth: true
                                                text: "视频 · " + app.mediaDirectory
                                                wrapMode: Text.WrapAnywhere
                                            }
                                            Action {
                                                text: "选择目录"
                                                onClicked: mediaFolderDialog.open()
                                            }
                                            Action {
                                                text: "恢复默认"
                                                quiet: true
                                                onClicked: app.resetMediaDirectory()
                                            }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Caption {
                                                Layout.fillWidth: true
                                                text: "下载完成后保留种子文件"
                                            }
                                            ModernSwitch {
                                                checked: app.keepTorrents
                                                Accessible.name: "下载完成后保留种子文件"
                                                onToggled: app.setKeepTorrents(checked)
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    Layout.preferredHeight: cacheColumn.implicitHeight + 32
                                    radius: 11
                                    color: shell.paletteSidebar
                                    border.color: shell.paletteStroke

                                    ColumnLayout {
                                        id: cacheColumn
                                        anchors.fill: parent
                                        anchors.margins: 16
                                        spacing: 9
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Label {
                                                Layout.fillWidth: true
                                                text: "缓存"
                                                color: shell.paletteText
                                                font.bold: true
                                                font.pixelSize: 16
                                            }
                                            Caption {
                                                readonly property real bytes: Number(app.cacheBytes) || 0
                                                text: bytes >= 1048576 ? (bytes / 1048576).toFixed(1) + " MiB"
                                                      : bytes >= 1024 ? (bytes / 1024).toFixed(1) + " KiB" : bytes + " B"
                                            }
                                            Action {
                                                text: "清理缓存"
                                                quiet: true
                                                onClicked: app.cleanCache()
                                            }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Caption {
                                                Layout.fillWidth: true
                                                text: "自动清理过期缓存"
                                            }
                                            Caption { text: "保留天数" }
                                            ModernSpinBox {
                                                id: cacheDays
                                                from: 1
                                                to: 365
                                                editable: true
                                                value: app.cacheKeepDays
                                                enabled: cacheCleanupSwitch.checked
                                                Accessible.name: "缓存保留天数"
                                                onValueModified: app.setCacheCleanup(cacheCleanupSwitch.checked, value)
                                            }
                                            ModernSwitch {
                                                id: cacheCleanupSwitch
                                                checked: app.cacheCleanupEnabled
                                                Accessible.name: "自动清理过期缓存"
                                                onToggled: app.setCacheCleanup(checked, cacheDays.value)
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    Caption {
                                        Layout.fillWidth: true
                                        text: "关闭窗口后，托盘会继续检查追番和已预约分集。"
                                        wrapMode: Text.Wrap
                                    }
                                    Action {
                                        text: "退出 Anime Player"
                                        onClicked: app.quit()
                                    }
                                }
                                Item {
                                    Layout.preferredHeight: 16
                                }
                            }
                        }
                    }

                    RoutePane {
                        id: playingPane
                        active: shell.route === "player"
                        enableSlide: false

                        ColumnLayout {
                            id: playing
                            anchors.fill: parent
                            anchors.margins: shell.isFullscreen ? 0 : 20
                            spacing: shell.isFullscreen ? 0 : 10
                            readonly property var currentEntry: shell.mediaEntry(playback.mediaPath)
                            readonly property bool hasEpisodeContext: !!currentEntry && Number(currentEntry.subject) > 0
                                && Number(currentEntry.subject) === Number((app.detail || {}).id)

                            Connections {
                                target: playingPane
                                function onActiveChanged() {
                                    if (playingPane.active) {
                                        screen.revealControls();
                                    } else {
                                        controlsTimeout.stop();
                                        screen.closePopovers();
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                visible: !shell.isFullscreen
                                spacing: 10
                                Action {
                                    text: "返回"
                                    iconName: "back"
                                    iconSize: 14
                                    quiet: true
                                    onClicked: shell.go(shell.previousRoute)
                                }
                                Label {
                                    objectName: "playerTitle"
                                    Layout.fillWidth: true
                                    color: shell.paletteText
                                    font.pixelSize: 16
                                    font.bold: true
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    text: playing.currentEntry && playing.currentEntry.episode > 0
                                          ? (playing.hasEpisodeContext ? app.detail.title : playing.currentEntry.title)
                                            + " " + shell.episodeNumber(playing.currentEntry.episode)
                                          : shell.nativePath(playback.mediaPath) || "播放"
                                }
                                Action {
                                    objectName: "playerMarkWatched"
                                    visible: !!playing.currentEntry && !!playing.currentEntry.path && !playing.currentEntry.deleted
                                    text: playing.currentEntry && playing.currentEntry.watched ? "已看" : "标为已看"
                                    iconName: "check"
                                    iconSize: 14
                                    primary: !!(playing.currentEntry && playing.currentEntry.watched)
                                    quiet: !(playing.currentEntry && playing.currentEntry.watched)
                                    Accessible.name: playing.currentEntry && playing.currentEntry.watched ? "标为未看" : "标为已看"
                                    onClicked: app.markWatched(playing.currentEntry.path, !(playing.currentEntry && playing.currentEntry.watched))
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: shell.isFullscreen ? 0 : 12

                                Rectangle {
                                    id: screen
                                    objectName: "videoScreen"
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    color: "#07070c"
                                    radius: shell.isFullscreen ? 0 : 10
                                    border.color: shell.isFullscreen ? "transparent" : shell.paletteStroke
                                    border.width: shell.isFullscreen ? 0 : 1
                                    clip: true

                                    property bool recentlyActive: true
                                    property real pendingSeek: -1
                                    property bool speedOpen: false
                                    property bool subtitleOpen: false
                                    property bool danmakuMoreOpen: false
                                    readonly property bool anyPopoverOpen: speedOpen || subtitleOpen || danmakuMoreOpen
                                    readonly property bool hudLocked: anyPopoverOpen || playbackRail.dragging
                                    readonly property bool controlsVisible: recentlyActive || playbackRail.dragging || anyPopoverOpen
                                    onAnyPopoverOpenChanged: {
                                        if (!anyPopoverOpen) {
                                            if (screenHover.hovered)
                                                screen.revealControls();
                                            else if (!playbackRail.dragging)
                                                screenLeaveTimer.restart();
                                        }
                                    }
                                    readonly property real displayPosition: playbackRail.dragging ? playbackRail.value
                                        : pendingSeek >= 0 ? pendingSeek : playback.position

                                    function closePopovers() {
                                        speedOpenTimer.stop();
                                        subtitleOpenTimer.stop();
                                        danmakuOpenTimer.stop();
                                        speedOpen = false;
                                        subtitleOpen = false;
                                        danmakuMoreOpen = false;
                                    }
                                    function openPopover(which) {
                                        speedOpenTimer.stop();
                                        subtitleOpenTimer.stop();
                                        danmakuOpenTimer.stop();
                                        speedOpen = which === "speed";
                                        subtitleOpen = which === "subtitle";
                                        danmakuMoreOpen = which === "danmaku";
                                    }
                                    function revealControls() {
                                        screenLeaveTimer.stop();
                                        recentlyActive = true;
                                        if (playingPane.active)
                                            controlsTimeout.restart();
                                    }
                                    function triggerPlaybackPulse() {
                                        if (!smokeMode && playback.mediaPath)
                                            centerFeedbackAnim.restart();
                                    }
                                    function seekTo(seconds) {
                                        if (!playbackRail.enabled)
                                            return;
                                        pendingSeek = Math.max(0, Math.min(playback.duration, seconds));
                                        seekTimeout.restart();
                                        playback.seek(pendingSeek);
                                    }

                                    Timer {
                                        id: screenLeaveTimer
                                        interval: 80
                                        onTriggered: {
                                            if (!screenHover.hovered && !playbackRail.dragging && !screen.anyPopoverOpen) {
                                                screen.recentlyActive = false;
                                                controlsTimeout.stop();
                                                screen.closePopovers();
                                            }
                                        }
                                    }
                                    Timer {
                                        id: controlsTimeout
                                        objectName: "playbackControlsTimeout"
                                        interval: 2600
                                        onTriggered: {
                                            if (!screen.hudLocked) {
                                                screen.recentlyActive = false;
                                                screen.closePopovers();
                                            }
                                        }
                                    }
                                    Timer {
                                        id: seekTimeout
                                        interval: 1500
                                        onTriggered: screen.pendingSeek = -1
                                    }
                                    Timer {
                                        id: speedOpenTimer
                                        interval: 90
                                        onTriggered: {
                                            if (speedBtnHover.hovered)
                                                screen.openPopover("speed");
                                        }
                                    }
                                    Timer {
                                        id: subtitleOpenTimer
                                        interval: 90
                                        onTriggered: {
                                            if (subtitleBtnHover.hovered)
                                                screen.openPopover("subtitle");
                                        }
                                    }
                                    Timer {
                                        id: danmakuOpenTimer
                                        interval: 90
                                        onTriggered: {
                                            if (danmakuMoreBtnHover.hovered)
                                                screen.openPopover("danmaku");
                                        }
                                    }
                                    Timer {
                                        id: speedCloseTimer
                                        interval: 140
                                        onTriggered: {
                                            if (!speedBtnHover.hovered && !speedPanelHover.hovered)
                                                screen.speedOpen = false;
                                        }
                                    }
                                    Timer {
                                        id: subtitleCloseTimer
                                        interval: 140
                                        onTriggered: {
                                            if (!subtitleBtnHover.hovered && !subtitlePanelHover.hovered)
                                                screen.subtitleOpen = false;
                                        }
                                    }
                                    Timer {
                                        id: danmakuCloseTimer
                                        interval: 140
                                        onTriggered: {
                                            if (!danmakuMoreBtnHover.hovered && !danmakuPanelHover.hovered)
                                                screen.danmakuMoreOpen = false;
                                        }
                                    }
                                    Connections {
                                        target: playback
                                        function onPositionChanged() {
                                            if (screen.pendingSeek >= 0 && Math.abs(playback.position - screen.pendingSeek) < 0.8) {
                                                screen.pendingSeek = -1;
                                                seekTimeout.stop();
                                            }
                                        }
                                        function onMediaPathChanged() {
                                            screen.pendingSeek = -1;
                                            seekTimeout.stop();
                                            screen.closePopovers();
                                            screen.revealControls();
                                        }
                                    }

                                    VideoSurface {
                                        anchors.fill: parent
                                        player: playback
                                        visible: !!playback.mediaPath
                                    }
                                    DanmakuOverlay {
                                        anchors.fill: parent
                                        player: playback
                                        timeOffset: shell.danmakuOffset
                                        visible: shell.showDanmaku && !!playback.mediaPath
                                    }
                                    Rectangle {
                                        id: fullscreenSettle
                                        anchors.fill: parent
                                        z: 30
                                        color: "#07070c"
                                        opacity: 0
                                        visible: opacity > 0.01
                                        Connections {
                                            target: shell
                                            function onIsFullscreenChanged() {
                                                if (!smokeMode && playingPane.active)
                                                    fullscreenSettleAnim.restart();
                                            }
                                        }
                                        NumberAnimation {
                                            id: fullscreenSettleAnim
                                            target: fullscreenSettle
                                            property: "opacity"
                                            from: 0.24
                                            to: 0
                                            duration: 160
                                            easing.type: Easing.OutCubic
                                        }
                                    }
                                    Label {
                                        width: Math.min(parent.width - 30, 530)
                                        anchors.centerIn: parent
                                        color: playback.error ? "#f1c18d" : "#d2cede"
                                        font.pixelSize: 14
                                        text: playback.error || (playback.mediaPath ? "" : "从片库或番剧详情选择剧集开始播放")
                                        visible: text.length > 0
                                        wrapMode: Text.Wrap
                                        horizontalAlignment: Text.AlignHCenter
                                    }

                                    Rectangle {
                                        id: centerFeedback
                                        anchors.centerIn: parent
                                        width: 60
                                        height: 60
                                        radius: 30
                                        color: "#9912111c"
                                        border.width: 1
                                        border.color: "#33ffffff"
                                        opacity: 0
                                        scale: 0.85
                                        visible: opacity > 0.01
                                        z: 8
                                        VectorIcon {
                                            anchors.centerIn: parent
                                            name: playback.paused ? "pause" : "play"
                                            tint: "#ffffff"
                                            iconSize: 24
                                        }
                                        ParallelAnimation {
                                            id: centerFeedbackAnim
                                            SequentialAnimation {
                                                NumberAnimation { target: centerFeedback; property: "opacity"; from: 0; to: 0.92; duration: 90; easing.type: Easing.OutCubic }
                                                PauseAnimation { duration: 120 }
                                                NumberAnimation { target: centerFeedback; property: "opacity"; to: 0; duration: 220; easing.type: Easing.OutQuad }
                                            }
                                            NumberAnimation { target: centerFeedback; property: "scale"; from: 0.82; to: 1.15; duration: 430; easing.type: Easing.OutCubic }
                                        }
                                    }

                                    DropArea {
                                        anchors.fill: parent
                                        onDropped: function (drop) {
                                            if (drop.hasUrls && drop.urls.length > 0) {
                                                app.openLocal(drop.urls[0]);
                                                shell.enterPlayer();
                                                drop.acceptProposedAction();
                                            }
                                        }
                                    }

                                    HoverHandler {
                                        id: screenHover
                                        property point lastPosition: Qt.point(-1, -1)
                                        onPointChanged: {
                                            if (Math.abs(point.position.x - lastPosition.x) > 0.5 || Math.abs(point.position.y - lastPosition.y) > 0.5) {
                                                lastPosition = point.position;
                                                screen.revealControls();
                                            }
                                        }
                                        onHoveredChanged: {
                                            if (hovered) {
                                                screen.revealControls();
                                            } else if (!playbackRail.dragging) {
                                                screenLeaveTimer.restart();
                                            }
                                        }
                                    }
                                    MouseArea {
                                        objectName: "videoClickArea"
                                        anchors.fill: parent
                                        acceptedButtons: Qt.LeftButton
                                        cursorShape: (shell.isFullscreen && !screen.controlsVisible) ? Qt.BlankCursor : Qt.ArrowCursor
                                        onClicked: {
                                            screen.closePopovers();
                                            screen.revealControls();
                                            if (playback.mediaPath) {
                                                playback.togglePause();
                                                screen.triggerPlaybackPulse();
                                            }
                                        }
                                        onDoubleClicked: {
                                            if (playback.mediaPath)
                                                shell.toggleFullscreen();
                                        }
                                    }

                                    Item {
                                        id: playbackHud
                                        objectName: "playbackHud"
                                        z: 10
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: 104
                                        clip: false
                                        visible: opacity > 0.005
                                        enabled: opacity > 0.05
                                        opacity: screen.controlsVisible ? 1 : 0
                                        Behavior on opacity {
                                            enabled: !smokeMode
                                            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            gradient: Gradient {
                                                GradientStop { position: 0; color: "#00000000" }
                                                GradientStop { position: 0.42; color: "#990a0912" }
                                                GradientStop { position: 1; color: "#e80a0912" }
                                            }
                                        }

                                        // Keep buttons and timeline gestures from toggling the video behind the HUD.
                                        MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton }

                                        ColumnLayout {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            anchors.leftMargin: 16
                                            anchors.rightMargin: 16
                                            anchors.bottomMargin: 10
                                            spacing: 4

                                            ProgressSlider {
                                                id: playbackRail
                                                objectName: "playbackRail"
                                                property bool dragging: false
                                                Layout.fillWidth: true
                                                from: 0
                                                to: Math.max(1, playback.duration)
                                                enabled: playback.duration > 0 && !!playback.mediaPath
                                                onRailHoveredChanged: {
                                                    if (railHovered && hoverX < 0 && screenHover.hovered) {
                                                        hoverX = playbackRail.mapFromItem(screen, screenHover.point.position.x, 0).x;
                                                    }
                                                }
                                                Binding on value {
                                                    when: !playbackRail.dragging
                                                    value: screen.pendingSeek >= 0 ? screen.pendingSeek : playback.position
                                                    restoreMode: Binding.RestoreNone
                                                }
                                                onPressedChanged: {
                                                    if (pressed) {
                                                        dragging = true;
                                                        screen.revealControls();
                                                    } else if (dragging) {
                                                        Qt.callLater(function () {
                                                            if (!playbackRail.pressed && playbackRail.dragging) {
                                                                screen.seekTo(playbackRail.value);
                                                                playbackRail.dragging = false;
                                                                if (screenHover.hovered)
                                                                    screen.revealControls();
                                                                else
                                                                    screen.recentlyActive = false;
                                                            }
                                                        });
                                                    }
                                                }
                                                onMoved: {
                                                    if (!pressed && !dragging)
                                                        screen.seekTo(value);
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6

                                                VideoControl {
                                                    id: playPauseBtn
                                                    objectName: "videoPlayPause"
                                                    iconName: playback.paused ? "play" : "pause"
                                                    iconSize: 20
                                                    Accessible.name: playback.paused ? "播放" : "暂停"
                                                    enabled: !!playback.mediaPath
                                                    onClicked: playback.togglePause()
                                                }

                                                Row {
                                                    spacing: 5
                                                    Layout.leftMargin: 4
                                                    Label {
                                                        color: "#ffffff"
                                                        font.pixelSize: 12
                                                        font.weight: Font.Medium
                                                        text: shell.timeLabel(screen.displayPosition)
                                                    }
                                                    Label {
                                                        color: "#80ffffff"
                                                        font.pixelSize: 12
                                                        text: "/"
                                                    }
                                                    Label {
                                                        color: "#b8ffffff"
                                                        font.pixelSize: 12
                                                        text: shell.timeLabel(playback.duration)
                                                    }
                                                }

                                                Item { Layout.fillWidth: true }

                                                // Speed hover button & floating popover
                                                Item {
                                                    id: speedControlWrap
                                                    implicitWidth: speedButton.implicitWidth
                                                    implicitHeight: speedButton.implicitHeight
                                                    z: 20

                                                    HoverHandler {
                                                        id: speedBtnHover
                                                        enabled: !!playback.mediaPath
                                                        onHoveredChanged: {
                                                            if (hovered) {
                                                                speedCloseTimer.stop();
                                                                if (smokeMode)
                                                                    screen.openPopover("speed");
                                                                else
                                                                    speedOpenTimer.restart();
                                                            } else {
                                                                speedOpenTimer.stop();
                                                                speedCloseTimer.restart();
                                                            }
                                                        }
                                                    }

                                                    VideoControl {
                                                        id: speedButton
                                                        objectName: "videoSpeedButton"
                                                        text: playback.speed === 1 ? "倍速" : playback.speed + "×"
                                                        activeHighlight: playback.speed !== 1 || screen.speedOpen
                                                        Accessible.name: "播放倍速"
                                                        enabled: !!playback.mediaPath
                                                        onClicked: screen.openPopover(screen.speedOpen ? "" : "speed")
                                                    }

                                                    Item {
                                                        id: speedPopoverBridge
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        anchors.bottom: parent.top
                                                        anchors.bottomMargin: -2
                                                        width: speedPanel.width
                                                        height: speedPanel.height + 36
                                                        visible: speedPanel.opacity > 0.01
                                                        enabled: screen.speedOpen

                                                        HoverHandler {
                                                            id: speedPanelHover
                                                            enabled: screen.speedOpen
                                                            onHoveredChanged: {
                                                                if (hovered) {
                                                                    speedCloseTimer.stop();
                                                                    screen.recentlyActive = true;
                                                                } else {
                                                                    speedCloseTimer.restart();
                                                                }
                                                            }
                                                        }

                                                        Rectangle {
                                                            id: speedPanel
                                                            objectName: "videoSpeedPanel"
                                                            anchors.top: parent.top
                                                            anchors.horizontalCenter: parent.horizontalCenter
                                                            width: 86
                                                            height: speedOptionsColumn.implicitHeight + 12
                                                            radius: 10
                                                            color: "#ed151422"
                                                            border.width: 1
                                                            border.color: "#2effffff"
                                                            opacity: screen.speedOpen ? 1 : 0
                                                            property real popY: screen.speedOpen ? 0 : 8
                                                            transform: Translate { y: speedPanel.popY }
                                                            Behavior on opacity {
                                                                enabled: !smokeMode
                                                                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                                                            }
                                                            Behavior on popY {
                                                                enabled: !smokeMode
                                                                NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
                                                            }

                                                            Column {
                                                                id: speedOptionsColumn
                                                                anchors.left: parent.left
                                                                anchors.right: parent.right
                                                                anchors.top: parent.top
                                                                anchors.margins: 6
                                                                spacing: 2

                                                                Repeater {
                                                                    model: [2.0, 1.5, 1.25, 1.0, 0.75, 0.5]
                                                                    delegate: Button {
                                                                        id: speedOption
                                                                        required property real modelData
                                                                        readonly property bool currentSpeed: Math.abs(playback.speed - modelData) < 0.01
                                                                        width: speedOptionsColumn.width
                                                                        height: 30
                                                                        Accessible.name: modelData + " 倍速"
                                                                        contentItem: Text {
                                                                            text: speedOption.modelData.toFixed(speedOption.modelData % 1 === 0 ? 1 : (speedOption.modelData * 10 % 1 === 0 ? 1 : 2)) + "×"
                                                                            color: speedOption.currentSpeed ? "#c8b8ff" : "#f2f0ff"
                                                                            font.pixelSize: 12
                                                                            font.bold: speedOption.currentSpeed
                                                                            horizontalAlignment: Text.AlignHCenter
                                                                            verticalAlignment: Text.AlignVCenter
                                                                        }
                                                                        background: Rectangle {
                                                                            radius: 6
                                                                            color: speedOption.hovered ? "#2cffffff" : speedOption.currentSpeed ? "#26b6a4ff" : "transparent"
                                                                            Behavior on color { ColorAnimation { duration: 110 } }
                                                                        }
                                                                        onClicked: {
                                                                            playback.speed = speedOption.modelData;
                                                                            screen.speedOpen = false;
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }

                                                // Subtitle hover/click button & floating popover
                                                Item {
                                                    id: subtitleControlWrap
                                                    implicitWidth: subtitleButton.implicitWidth
                                                    implicitHeight: subtitleButton.implicitHeight
                                                    z: 20

                                                    HoverHandler {
                                                        id: subtitleBtnHover
                                                        enabled: !!playback.mediaPath
                                                        onHoveredChanged: {
                                                            if (hovered) {
                                                                subtitleCloseTimer.stop();
                                                                if (smokeMode)
                                                                    screen.openPopover("subtitle");
                                                                else
                                                                    subtitleOpenTimer.restart();
                                                            } else {
                                                                subtitleOpenTimer.stop();
                                                                subtitleCloseTimer.restart();
                                                            }
                                                        }
                                                    }

                                                    VideoControl {
                                                        id: subtitleButton
                                                        objectName: "videoSubtitleButton"
                                                        iconName: "subtitle"
                                                        iconSize: 17
                                                        text: "字幕"
                                                        activeHighlight: playback.subtitleTrack !== -1 || screen.subtitleOpen
                                                        Accessible.name: "字幕设置"
                                                        enabled: !!playback.mediaPath
                                                        onClicked: screen.openPopover(screen.subtitleOpen ? "" : "subtitle")
                                                    }

                                                    Item {
                                                        id: subtitlePopoverBridge
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        anchors.bottom: parent.top
                                                        anchors.bottomMargin: -2
                                                        width: subtitlePanel.width
                                                        height: subtitlePanel.height + 36
                                                        visible: subtitlePanel.opacity > 0.01
                                                        enabled: screen.subtitleOpen

                                                        HoverHandler {
                                                            id: subtitlePanelHover
                                                            enabled: screen.subtitleOpen
                                                            onHoveredChanged: {
                                                                if (hovered) {
                                                                    subtitleCloseTimer.stop();
                                                                    screen.recentlyActive = true;
                                                                } else {
                                                                    subtitleCloseTimer.restart();
                                                                }
                                                            }
                                                        }

                                                        Rectangle {
                                                            id: subtitlePanel
                                                            objectName: "videoSubtitlePanel"
                                                            anchors.top: parent.top
                                                            anchors.horizontalCenter: parent.horizontalCenter
                                                            width: 196
                                                            height: Math.min(240, subtitleOptionsColumn.implicitHeight + 14)
                                                            radius: 10
                                                            color: "#ed151422"
                                                            border.width: 1
                                                            border.color: "#2effffff"
                                                            opacity: screen.subtitleOpen ? 1 : 0
                                                            property real popY: screen.subtitleOpen ? 0 : 8
                                                            transform: Translate { y: subtitlePanel.popY }
                                                            Behavior on opacity {
                                                                enabled: !smokeMode
                                                                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                                                            }
                                                            Behavior on popY {
                                                                enabled: !smokeMode
                                                                NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
                                                            }

                                                            Column {
                                                                id: subtitleOptionsColumn
                                                                anchors.left: parent.left
                                                                anchors.right: parent.right
                                                                anchors.top: parent.top
                                                                anchors.margins: 7
                                                                spacing: 3

                                                                Button {
                                                                    id: loadSubBtn
                                                                    width: subtitleOptionsColumn.width
                                                                    height: 32
                                                                    contentItem: RowLayout {
                                                                        spacing: 7
                                                                        VectorIcon {
                                                                            name: "import"
                                                                            tint: "#c8b8ff"
                                                                            iconSize: 15
                                                                        }
                                                                        Text {
                                                                            Layout.fillWidth: true
                                                                            text: "加载外挂字幕"
                                                                            color: "#ffffff"
                                                                            font.pixelSize: 12
                                                                            elide: Text.ElideRight
                                                                        }
                                                                    }
                                                                    background: Rectangle {
                                                                        radius: 6
                                                                        color: loadSubBtn.hovered ? "#2cffffff" : "transparent"
                                                                        Behavior on color { ColorAnimation { duration: 110 } }
                                                                    }
                                                                    onClicked: {
                                                                        screen.subtitleOpen = false;
                                                                        subtitleDialog.open();
                                                                    }
                                                                }

                                                                Rectangle {
                                                                    width: subtitleOptionsColumn.width
                                                                    height: 1
                                                                    color: "#24ffffff"
                                                                }

                                                                Button {
                                                                    id: offSubBtn
                                                                    width: subtitleOptionsColumn.width
                                                                    height: 30
                                                                    contentItem: RowLayout {
                                                                        spacing: 6
                                                                        Text {
                                                                            Layout.fillWidth: true
                                                                            text: "关闭字幕"
                                                                            color: playback.subtitleTrack === -1 ? "#c8b8ff" : "#e5e3f5"
                                                                            font.pixelSize: 12
                                                                            font.bold: playback.subtitleTrack === -1
                                                                        }
                                                                        VectorIcon {
                                                                            visible: playback.subtitleTrack === -1
                                                                            name: "check"
                                                                            tint: "#c8b8ff"
                                                                            iconSize: 13
                                                                        }
                                                                    }
                                                                    background: Rectangle {
                                                                        radius: 6
                                                                        color: offSubBtn.hovered ? "#2cffffff" : playback.subtitleTrack === -1 ? "#24b6a4ff" : "transparent"
                                                                        Behavior on color { ColorAnimation { duration: 110 } }
                                                                    }
                                                                    onClicked: {
                                                                        playback.subtitleTrack = -1;
                                                                        screen.subtitleOpen = false;
                                                                    }
                                                                }

                                                                Repeater {
                                                                    model: playback.subtitleTracks || []
                                                                    delegate: Button {
                                                                        id: subTrackOption
                                                                        required property var modelData
                                                                        readonly property bool activeTrack: playback.subtitleTrack === modelData.id
                                                                        width: subtitleOptionsColumn.width
                                                                        height: 30
                                                                        contentItem: RowLayout {
                                                                            spacing: 6
                                                                            Text {
                                                                                Layout.fillWidth: true
                                                                                text: subTrackOption.modelData.title
                                                                                color: subTrackOption.activeTrack ? "#c8b8ff" : "#e5e3f5"
                                                                                font.pixelSize: 12
                                                                                font.bold: subTrackOption.activeTrack
                                                                                elide: Text.ElideRight
                                                                            }
                                                                            VectorIcon {
                                                                                visible: subTrackOption.activeTrack
                                                                                name: "check"
                                                                                tint: "#c8b8ff"
                                                                                iconSize: 13
                                                                            }
                                                                        }
                                                                        background: Rectangle {
                                                                            radius: 6
                                                                            color: subTrackOption.hovered ? "#2cffffff" : subTrackOption.activeTrack ? "#24b6a4ff" : "transparent"
                                                                            Behavior on color { ColorAnimation { duration: 110 } }
                                                                        }
                                                                        onClicked: {
                                                                            playback.subtitleTrack = subTrackOption.modelData.id;
                                                                            screen.subtitleOpen = false;
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }

                                                // Split Danmaku toggle button + three-dots hover popover
                                                Item {
                                                    id: danmakuControlWrap
                                                    implicitWidth: danmakuGroup.implicitWidth
                                                    implicitHeight: danmakuGroup.implicitHeight
                                                    z: 20

                                                    Rectangle {
                                                        id: danmakuGroup
                                                        implicitWidth: danmakuRow.implicitWidth
                                                        implicitHeight: 34
                                                        radius: 8
                                                        color: shell.showDanmaku ? "#22b6a4ff" : "#18ffffff"
                                                        border.width: 1
                                                        border.color: shell.showDanmaku ? "#4cb6a4ff" : "#22ffffff"
                                                        Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                                        Behavior on border.color { ColorAnimation { duration: 150 } }

                                                        Row {
                                                            id: danmakuRow
                                                            anchors.fill: parent
                                                            spacing: 0

                                                            Button {
                                                                id: danmakuToggleBtn
                                                                objectName: "videoDanmakuToggle"
                                                                height: 34
                                                                leftPadding: 10
                                                                rightPadding: 8
                                                                enabled: !!playback.mediaPath
                                                                opacity: enabled ? 1 : 0.45
                                                                Accessible.name: shell.showDanmaku ? "关闭弹幕" : "开启弹幕"
                                                                scale: down ? 0.94 : 1.0
                                                                Behavior on scale { NumberAnimation { duration: 85 } }
                                                                contentItem: Row {
                                                                    spacing: 5
                                                                    anchors.centerIn: parent
                                                                    VectorIcon {
                                                                        anchors.verticalCenter: parent.verticalCenter
                                                                        name: shell.showDanmaku ? "danmaku-on" : "danmaku-off"
                                                                        tint: shell.showDanmaku ? "#d2c4ff" : "#c0bdd4"
                                                                        iconSize: 17
                                                                    }
                                                                    Text {
                                                                        anchors.verticalCenter: parent.verticalCenter
                                                                        text: "弹幕"
                                                                        font.pixelSize: 13
                                                                        font.weight: shell.showDanmaku ? Font.DemiBold : Font.Medium
                                                                        color: shell.showDanmaku ? "#ffffff" : "#c0bdd4"
                                                                    }
                                                                }
                                                                background: Rectangle {
                                                                    radius: 7
                                                                    color: danmakuToggleBtn.down ? "#42ffffff" : danmakuToggleBtn.hovered ? "#24ffffff" : "transparent"
                                                                    Behavior on color { ColorAnimation { duration: 120 } }
                                                                }
                                                                onClicked: shell.showDanmaku = !shell.showDanmaku
                                                            }

                                                            Rectangle {
                                                                width: 1
                                                                height: 16
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                color: "#33ffffff"
                                                            }

                                                            Button {
                                                                id: danmakuMoreBtn
                                                                objectName: "videoDanmakuMore"
                                                                width: 30
                                                                height: 34
                                                                enabled: !!playback.mediaPath
                                                                opacity: enabled ? 1 : 0.45
                                                                Accessible.name: "弹幕更多选项"
                                                                HoverHandler {
                                                                    id: danmakuMoreBtnHover
                                                                    enabled: !!playback.mediaPath
                                                                    onHoveredChanged: {
                                                                        if (hovered) {
                                                                            danmakuCloseTimer.stop();
                                                                            if (smokeMode)
                                                                                screen.openPopover("danmaku");
                                                                            else
                                                                                danmakuOpenTimer.restart();
                                                                        } else {
                                                                            danmakuOpenTimer.stop();
                                                                            danmakuCloseTimer.restart();
                                                                        }
                                                                    }
                                                                }
                                                                contentItem: VectorIcon {
                                                                    anchors.centerIn: parent
                                                                    name: "more"
                                                                    tint: screen.danmakuMoreOpen ? "#d2c4ff" : "#ffffff"
                                                                    iconSize: 16
                                                                }
                                                                background: Rectangle {
                                                                    radius: 7
                                                                    color: danmakuMoreBtn.down ? "#42ffffff" : danmakuMoreBtn.hovered || screen.danmakuMoreOpen ? "#26ffffff" : "transparent"
                                                                    Behavior on color { ColorAnimation { duration: 120 } }
                                                                }
                                                                onClicked: screen.openPopover(screen.danmakuMoreOpen ? "" : "danmaku")
                                                            }
                                                        }
                                                    }

                                                    Item {
                                                        id: danmakuPopoverBridge
                                                        anchors.right: parent.right
                                                        anchors.rightMargin: -8
                                                        anchors.bottom: parent.top
                                                        anchors.bottomMargin: -2
                                                        width: danmakuPanel.width
                                                        height: danmakuPanel.height + 36
                                                        visible: danmakuPanel.opacity > 0.01
                                                        enabled: screen.danmakuMoreOpen

                                                        HoverHandler {
                                                            id: danmakuPanelHover
                                                            enabled: screen.danmakuMoreOpen
                                                            onHoveredChanged: {
                                                                if (hovered) {
                                                                    danmakuCloseTimer.stop();
                                                                    screen.recentlyActive = true;
                                                                } else {
                                                                    danmakuCloseTimer.restart();
                                                                }
                                                            }
                                                        }

                                                        Rectangle {
                                                            id: danmakuPanel
                                                            objectName: "videoDanmakuPanel"
                                                            anchors.top: parent.top
                                                            anchors.right: parent.right
                                                            width: 218
                                                            height: danmakuPanelColumn.implicitHeight + 16
                                                            radius: 11
                                                            color: "#ed151422"
                                                            border.width: 1
                                                            border.color: "#2effffff"
                                                            opacity: screen.danmakuMoreOpen ? 1 : 0
                                                            property real popY: screen.danmakuMoreOpen ? 0 : 8
                                                            transform: Translate { y: danmakuPanel.popY }
                                                            Behavior on opacity {
                                                                enabled: !smokeMode
                                                                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                                                            }
                                                            Behavior on popY {
                                                                enabled: !smokeMode
                                                                NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
                                                            }

                                                            Column {
                                                                id: danmakuPanelColumn
                                                                anchors.left: parent.left
                                                                anchors.right: parent.right
                                                                anchors.top: parent.top
                                                                anchors.margins: 8
                                                                spacing: 8

                                                                Button {
                                                                    id: importDanmakuBtn
                                                                    objectName: "videoDanmakuImport"
                                                                    width: danmakuPanelColumn.width
                                                                    height: 34
                                                                    contentItem: RowLayout {
                                                                        spacing: 7
                                                                        VectorIcon {
                                                                            name: "import"
                                                                            tint: "#c8b8ff"
                                                                            iconSize: 15
                                                                        }
                                                                        Text {
                                                                            Layout.fillWidth: true
                                                                            text: "导入本地弹幕"
                                                                            color: "#ffffff"
                                                                            font.pixelSize: 12
                                                                        }
                                                                        Text {
                                                                            visible: playback.hasDanmaku
                                                                            text: "已加载"
                                                                            color: "#9be3c8"
                                                                            font.pixelSize: 11
                                                                        }
                                                                    }
                                                                    background: Rectangle {
                                                                        radius: 7
                                                                        color: importDanmakuBtn.hovered ? "#2cffffff" : "#14ffffff"
                                                                        Behavior on color { ColorAnimation { duration: 110 } }
                                                                    }
                                                                    onClicked: {
                                                                        screen.danmakuMoreOpen = false;
                                                                        danmakuDialog.open();
                                                                    }
                                                                }

                                                                Rectangle {
                                                                    width: danmakuPanelColumn.width
                                                                    height: 1
                                                                    color: "#24ffffff"
                                                                }

                                                                RowLayout {
                                                                    width: danmakuPanelColumn.width
                                                                    spacing: 6
                                                                    Text {
                                                                        Layout.fillWidth: true
                                                                        text: "时间偏移"
                                                                        color: "#d4d1e8"
                                                                        font.pixelSize: 12
                                                                    }
                                                                    Button {
                                                                        id: resetOffsetBtn
                                                                        objectName: "videoDanmakuOffsetReset"
                                                                        visible: Math.abs(shell.danmakuOffset) > 0.01
                                                                        enabled: playback.hasDanmaku
                                                                        implicitHeight: 22
                                                                        leftPadding: 7
                                                                        rightPadding: 7
                                                                        contentItem: Text {
                                                                            text: "重置"
                                                                            color: "#c8b8ff"
                                                                            font.pixelSize: 11
                                                                        }
                                                                        background: Rectangle {
                                                                            radius: 5
                                                                            color: resetOffsetBtn.hovered ? "#2cffffff" : "transparent"
                                                                        }
                                                                        onClicked: shell.danmakuOffset = 0
                                                                    }
                                                                }

                                                                RowLayout {
                                                                    width: danmakuPanelColumn.width
                                                                    spacing: 6
                                                                    Button {
                                                                        id: offsetMinusBtn
                                                                        objectName: "videoDanmakuOffsetMinus"
                                                                        Layout.preferredWidth: 56
                                                                        Layout.preferredHeight: 30
                                                                        enabled: playback.hasDanmaku && shell.danmakuOffset > -60
                                                                        opacity: enabled ? 1 : 0.4
                                                                        contentItem: Text {
                                                                            text: "-0.5s"
                                                                            color: "#ffffff"
                                                                            font.pixelSize: 12
                                                                            horizontalAlignment: Text.AlignHCenter
                                                                            verticalAlignment: Text.AlignVCenter
                                                                        }
                                                                        background: Rectangle {
                                                                            radius: 6
                                                                            color: offsetMinusBtn.down ? "#42ffffff" : offsetMinusBtn.hovered ? "#2cffffff" : "#19ffffff"
                                                                            Behavior on color { ColorAnimation { duration: 110 } }
                                                                        }
                                                                        onClicked: shell.danmakuOffset = Math.round((shell.danmakuOffset - 0.5) * 10) / 10
                                                                    }
                                                                    Rectangle {
                                                                        Layout.fillWidth: true
                                                                        Layout.preferredHeight: 30
                                                                        radius: 6
                                                                        color: "#14ffffff"
                                                                        Text {
                                                                            anchors.centerIn: parent
                                                                            text: (shell.danmakuOffset > 0 ? "+" : "") + shell.danmakuOffset.toFixed(1) + "s"
                                                                            color: playback.hasDanmaku ? "#f5f3ff" : "#7e7a96"
                                                                            font.pixelSize: 12
                                                                            font.weight: Font.Medium
                                                                        }
                                                                    }
                                                                    Button {
                                                                        id: offsetPlusBtn
                                                                        objectName: "videoDanmakuOffsetPlus"
                                                                        Layout.preferredWidth: 56
                                                                        Layout.preferredHeight: 30
                                                                        enabled: playback.hasDanmaku && shell.danmakuOffset < 60
                                                                        opacity: enabled ? 1 : 0.4
                                                                        contentItem: Text {
                                                                            text: "+0.5s"
                                                                            color: "#ffffff"
                                                                            font.pixelSize: 12
                                                                            horizontalAlignment: Text.AlignHCenter
                                                                            verticalAlignment: Text.AlignVCenter
                                                                        }
                                                                        background: Rectangle {
                                                                            radius: 6
                                                                            color: offsetPlusBtn.down ? "#42ffffff" : offsetPlusBtn.hovered ? "#2cffffff" : "#19ffffff"
                                                                            Behavior on color { ColorAnimation { duration: 110 } }
                                                                        }
                                                                        onClicked: shell.danmakuOffset = Math.round((shell.danmakuOffset + 0.5) * 10) / 10
                                                                    }
                                                                }

                                                                Text {
                                                                    visible: !playback.hasDanmaku
                                                                    width: danmakuPanelColumn.width
                                                                    text: "导入 XML 弹幕后可调节时间偏移"
                                                                    color: "#8e8aa6"
                                                                    font.pixelSize: 11
                                                                    wrapMode: Text.WordWrap
                                                                }
                                                            }
                                                        }
                                                    }
                                                }

                                                // Fullscreen icon button
                                                VideoControl {
                                                    id: fullscreenBtn
                                                    objectName: "videoFullscreen"
                                                    iconName: shell.isFullscreen ? "exit-fullscreen" : "fullscreen"
                                                    iconSize: 19
                                                    Accessible.name: shell.isFullscreen ? "退出全屏" : "全屏"
                                                    onClicked: shell.toggleFullscreen()
                                                }
                                            }
                                        }
                                    }
                                }

                                // Episode Playlist with hover-only marquee scroll
                                Rectangle {
                                    Layout.fillHeight: true
                                    Layout.preferredWidth: Math.min(286, Math.max(192, playing.width * 0.26))
                                    visible: !shell.isFullscreen && playing.hasEpisodeContext && app.episodes.length > 0
                                    color: shell.paletteSidebar
                                    border.color: shell.paletteStroke
                                    radius: 10

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 11
                                        spacing: 8

                                        Label {
                                            Layout.fillWidth: true
                                            Layout.leftMargin: 4
                                            text: app.detail.title || "分集"
                                            textFormat: Text.PlainText
                                            color: shell.paletteText
                                            font.bold: true
                                            font.pixelSize: 15
                                            elide: Text.ElideRight
                                        }
                                        ListView {
                                            id: playlist
                                            objectName: "playerPlaylist"
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            clip: true
                                            spacing: 3
                                            model: playing.hasEpisodeContext ? app.episodes : []
                                            currentIndex: playing.hasEpisodeContext ? app.episodes.findIndex(function (entry) {
                                                return Number(entry.number) === Number(playing.currentEntry.episode);
                                            }) : -1
                                            onCurrentIndexChanged: {
                                                Qt.callLater(function () {
                                                    if (playlist.currentIndex >= 0)
                                                        playlist.positionViewAtIndex(playlist.currentIndex, ListView.Contain);
                                                });
                                            }
                                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                            delegate: Rectangle {
                                                id: playlistEntry
                                                required property var modelData
                                                readonly property bool current: playing.currentEntry
                                                    && Number(modelData.number) === Number(playing.currentEntry.episode)
                                                readonly property bool inViewport: y + height > playlist.contentY
                                                    && y < playlist.contentY + playlist.height
                                                readonly property string actionText: shell.episodeActionLabel(modelData.action)
                                                readonly property bool playable: !!modelData.path
                                                readonly property bool rowHovered: entryHover.hovered
                                                objectName: "playlistEntry-" + playlistEntry.modelData.number
                                                width: playlist.width - 10
                                                height: 38
                                                radius: 8
                                                color: current
                                                    ? shell.paletteAccent
                                                    : rowHovered ? shell.paletteRaised : "transparent"
                                                Behavior on color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }

                                                HoverHandler { id: entryHover }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 8
                                                    anchors.rightMargin: 4
                                                    spacing: 4

                                                    Item {
                                                        id: episodePlayArea
                                                        Layout.fillWidth: true
                                                        Layout.fillHeight: true
                                                        Layout.minimumWidth: 0
                                                        Accessible.role: Accessible.Button
                                                        Accessible.name: shell.episodeNumber(playlistEntry.modelData.number)
                                                            + (playlistEntry.modelData.title ? " " + playlistEntry.modelData.title : "")

                                                        MouseArea {
                                                            anchors.fill: parent
                                                            enabled: playlistEntry.playable
                                                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                            onClicked: shell.openVideo(playlistEntry.modelData.path)
                                                        }

                                                        RowLayout {
                                                            anchors.fill: parent
                                                            spacing: 6
                                                            Text {
                                                                text: shell.episodeNumber(playlistEntry.modelData.number)
                                                                font.pixelSize: 13
                                                                font.weight: playlistEntry.current ? Font.Bold : Font.Medium
                                                                color: playlistEntry.current ? shell.paletteOnAccent : shell.paletteMuted
                                                            }
                                                            Item {
                                                                id: titleClip
                                                                Layout.fillWidth: true
                                                                Layout.fillHeight: true
                                                                clip: true
                                                                TextMetrics {
                                                                    id: titleMetrics
                                                                    font: episodeTitle.font
                                                                    text: episodeTitle.text
                                                                }
                                                                readonly property real overflow: Math.max(0, Math.ceil(titleMetrics.advanceWidth) - titleClip.width)
                                                                readonly property bool scrolling: playlist.visible && playlistEntry.inViewport && playlistEntry.rowHovered && overflow > 2
                                                                onScrollingChanged: {
                                                                    if (scrolling)
                                                                        resetTitleX.stop();
                                                                    else if (episodeTitle.x !== 0)
                                                                        resetTitleX.restart();
                                                                }
                                                                Text {
                                                                    id: episodeTitle
                                                                    objectName: "episodeTitle-" + playlistEntry.modelData.number
                                                                    readonly property real overflow: titleClip.overflow
                                                                    readonly property bool scrolling: titleClip.scrolling
                                                                    anchors.verticalCenter: parent.verticalCenter
                                                                    width: titleClip.scrolling ? Math.ceil(titleMetrics.advanceWidth) + 4 : titleClip.width
                                                                    elide: titleClip.scrolling ? Text.ElideNone : Text.ElideRight
                                                                    text: playlistEntry.modelData.title || ""
                                                                    textFormat: Text.PlainText
                                                                    font.pixelSize: 12
                                                                    color: playlistEntry.current ? shell.paletteOnAccent : shell.paletteText
                                                                    SequentialAnimation {
                                                                        id: marqueeAnim
                                                                        running: titleClip.scrolling
                                                                        loops: Animation.Infinite
                                                                        PauseAnimation { duration: 280 }
                                                                        NumberAnimation {
                                                                            target: episodeTitle
                                                                            property: "x"
                                                                            from: 0
                                                                            to: -titleClip.overflow - 12
                                                                            duration: Math.max(850, (titleClip.overflow + 12) * 24)
                                                                            easing.type: Easing.Linear
                                                                        }
                                                                        PauseAnimation { duration: 700 }
                                                                        NumberAnimation {
                                                                            target: episodeTitle
                                                                            property: "x"
                                                                            to: 0
                                                                            duration: 260
                                                                            easing.type: Easing.OutCubic
                                                                        }
                                                                        PauseAnimation { duration: 450 }
                                                                    }
                                                                    NumberAnimation {
                                                                        id: resetTitleX
                                                                        target: episodeTitle
                                                                        property: "x"
                                                                        to: 0
                                                                        duration: 160
                                                                        easing.type: Easing.OutCubic
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }

                                                    Action {
                                                        objectName: "playlistAction-" + playlistEntry.modelData.number
                                                        visible: !playlistEntry.modelData.path && playlistEntry.actionText.length > 0
                                                        text: playlistEntry.actionText
                                                        implicitHeight: 28
                                                        leftPadding: 8
                                                        rightPadding: 8
                                                        font.pixelSize: 12
                                                        quiet: true
                                                        enabled: !["checking", "pending"].includes(playlistEntry.modelData.action)
                                                        onClicked: {
                                                            if (playlistEntry.modelData.action === "reserved")
                                                                app.cancelReservation(playlistEntry.modelData.number);
                                                            else
                                                                app.requestEpisode(playlistEntry.modelData.number);
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    id: noticeBar
                    readonly property bool shown: !shell.isFullscreen && (app.notice || "").length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: shown ? 32 : 0
                    visible: shown || opacity > 0.01
                    opacity: shown ? 1 : 0
                    clip: true
                    color: shell.paletteSidebar
                    Behavior on Layout.preferredHeight {
                        enabled: !smokeMode
                        NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
                    }
                    Behavior on opacity {
                        enabled: !smokeMode
                        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                    }
                    Rectangle {
                        height: 1
                        width: parent.width
                        color: shell.paletteStroke
                    }
                    Caption {
                        anchors.fill: parent
                        anchors.leftMargin: 30
                        anchors.rightMargin: 22
                        verticalAlignment: Text.AlignVCenter
                        text: app.notice || ""
                    }
                }
            }
        }
    }

    DropArea {
        anchors.fill: parent
        enabled: shell.route !== "player"
        onDropped: function (drop) {
            if (drop.hasUrls && drop.urls.length > 0) {
                app.openLocal(drop.urls[0]);
                shell.enterPlayer();
                drop.acceptProposedAction();
            }
        }
    }
}
