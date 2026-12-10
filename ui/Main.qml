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
    readonly property color paletteCanvas: darkTheme ? "#111119" : "#f6f5fb"
    readonly property color paletteSidebar: darkTheme ? "#161620" : "#ffffff"
    readonly property color palettePanel: darkTheme ? "#1c1c28" : "#f1eff7"
    readonly property color paletteRaised: darkTheme ? "#242434" : "#ebe7f7"
    readonly property color paletteStroke: darkTheme ? "#2b2b3c" : "#d8d2e6"
    readonly property color paletteText: darkTheme ? "#f4f2ff" : "#251f35"
    readonly property color paletteMuted: darkTheme ? "#aaa8bd" : "#555164"
    readonly property color paletteFaint: darkTheme ? "#8e8ba4" : "#686379"
    readonly property color paletteAccent: darkTheme ? "#b6a4ff" : "#6046af"
    readonly property color paletteOnAccent: darkTheme ? "#211a37" : "#ffffff"
    readonly property color paletteSuccess: darkTheme ? "#9be3c8" : "#256c52"
    readonly property color paletteWarning: darkTheme ? "#f1c18d" : "#894915"
    readonly property color paletteScore: darkTheme ? "#e9cb87" : "#835916"
    readonly property color paletteSelected: darkTheme ? "#2b2440" : "#eae2ff"
    readonly property color paletteTrack: darkTheme ? "#414052" : "#d0c9de"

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
    readonly property bool homeDiscovery: route === "discover" && !searchActive && app.isCalendar
    readonly property bool isFullscreen: visibility === Window.FullScreen
    readonly property var coverPalettes: [["#393150", "#20192d"], ["#2e3c56", "#181e32"], ["#394b4e", "#1a292d"], ["#4a3b52", "#2a1b30"], ["#4c3d4b", "#2f1e2d"]]
    readonly property var weekdays: ["", "周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    readonly property var sortValues: ["popularity", "score", "name"]
    readonly property var discoveryEntries: route !== "discover" ? [] : (app.catalog || [])
    readonly property bool scheduleView: homeDiscovery && app.discoveryMode === "schedule"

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
        if (!smokeMode && (!app.catalog || app.catalog.length === 0) && !app.loading)
            app.showCalendar();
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

    function episodeNumber(number) {
        return String(number).padStart(2, "0");
    }

    function go(routeName) {
        if (routeName === route)
            return;
        if (route === "player") {
            if (isFullscreen)
                showNormal();
            playback.paused = true;
        }
        route = routeName;
    }

    function subject(data) {
        if (!data || !data.id)
            return;
        if (route === "discover" || route === "following")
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
            app.playPath(path);
            enterPlayer();
        }
    }

    function performSearch() {
        const term = searchField.text.trim();
        go("discover");
        searchTerm = term;
        searchActive = term.length > 0;
        if (searchActive)
            app.search(term);
        else
            app.showCalendar();
        searchField.focus = false;
    }

    function resetSearch() {
        searchField.clear();
        searchTerm = "";
        searchActive = false;
        app.showCalendar();
    }

    function toggleFullscreen() {
        if (route !== "player")
            return;
        if (isFullscreen)
            showNormal();
        else
            showFullScreen();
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
            return code || "暂无资源";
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

    component Caption: Label {
        color: shell.paletteMuted
        font.pixelSize: 12
        elide: Text.ElideRight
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
                    width: outline.implicitWidth
                    height: outline.implicitHeight

                    Text {
                        id: outline
                        text: "★"
                        font.pixelSize: 17
                        color: shell.paletteTrack
                    }
                    Item {
                        width: star.width * star.fill
                        height: star.height
                        clip: true
                        Text {
                            width: star.width
                            text: outline.text
                            font: outline.font
                            color: shell.paletteScore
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
        implicitHeight: 36
        leftPadding: 13
        rightPadding: 13
        focusPolicy: Qt.TabFocus
        font.pixelSize: 13
        font.bold: primary
        opacity: enabled ? 1 : 0.42
        contentItem: Text {
            text: control.text
            color: control.primary ? shell.paletteOnAccent : shell.paletteText
            font: control.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: 6
            color: control.primary ? (control.down ? Qt.darker(shell.paletteAccent, 1.12) : control.hovered ? Qt.lighter(shell.paletteAccent, 1.1) : shell.paletteAccent) : (control.down ? shell.paletteSelected : control.hovered ? shell.paletteRaised : control.quiet ? "transparent" : shell.palettePanel)
            border.color: control.activeFocus ? shell.paletteAccent : control.primary || control.quiet ? "transparent" : shell.paletteStroke
            border.width: 1
        }
    }

    component DiscoverySelect: ComboBox {
        id: selector
        implicitHeight: 36
        font.pixelSize: 12
        contentItem: Text {
            leftPadding: 10
            rightPadding: 26
            text: selector.displayText
            color: selector.enabled ? shell.paletteText : shell.paletteFaint
            font: selector.font
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        indicator: Label {
            x: selector.width - width - 10
            y: (selector.height - height) / 2
            text: "⌄"
            color: selector.activeFocus ? shell.paletteAccent : shell.paletteMuted
            font.pixelSize: 13
        }
        background: Rectangle {
            radius: 6
            color: selector.hovered || selector.popup.visible ? shell.paletteRaised : shell.palettePanel
            border.color: selector.activeFocus ? shell.paletteAccent : shell.paletteStroke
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
        onToggled: shell.setFacet(facetKey, checked)
    }

    component NavigationItem: Button {
        id: nav
        required property string iconText
        required property string routeName
        readonly property bool selected: shell.route === routeName || (shell.route === "detail" && shell.detailOrigin === routeName)
        implicitHeight: 44
        leftPadding: 12
        rightPadding: 9
        focusPolicy: Qt.TabFocus
        background: Rectangle {
            color: nav.selected ? shell.paletteSelected : nav.hovered ? shell.paletteRaised : "transparent"
            radius: 7
            border.color: nav.activeFocus ? shell.paletteAccent : "transparent"
            Rectangle {
                visible: nav.selected
                width: 3
                height: 20
                radius: 1
                anchors.verticalCenter: parent.verticalCenter
                color: shell.paletteAccent
            }
        }
        contentItem: RowLayout {
            spacing: 11
            Label {
                Layout.preferredWidth: 20
                text: nav.iconText
                color: nav.selected ? shell.paletteAccent : shell.paletteFaint
                font.pixelSize: 17
                horizontalAlignment: Text.AlignHCenter
            }
            Label {
                Layout.fillWidth: true
                text: nav.text
                font.pixelSize: 14
                font.bold: nav.selected
                color: nav.selected ? shell.paletteText : shell.paletteMuted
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
        radius: 7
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
            text: poster.caption || "▶"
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
        radius: 7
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
        implicitHeight: Math.round(width * 1.36) + (compact ? 35 : 62)
        padding: 0
        focusPolicy: Qt.TabFocus
        Accessible.name: entry.title || "番剧详情"
        background: Rectangle {
            radius: 8
            color: card.hovered ? shell.paletteRaised : "transparent"
            border.width: card.activeFocus ? 1 : 0
            border.color: shell.paletteAccent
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
                    width: rating.implicitWidth + 14
                    height: 24
                    color: "#e3181625"
                    radius: 4
                    Label {
                        id: rating
                        anchors.centerIn: parent
                        text: Number(card.entry.score).toFixed(1)
                        color: "#fff5cf"
                        font.pixelSize: 11
                        font.bold: true
                    }
                }
            }
            Item {
                Layout.preferredHeight: 8
            }
            Label {
                Layout.fillWidth: true
                Layout.leftMargin: 3
                Layout.rightMargin: 3
                text: card.entry.title || "未命名作品"
                textFormat: Text.PlainText
                color: shell.paletteText
                font.pixelSize: card.compact ? 12 : 14
                font.bold: true
                elide: Text.ElideRight
            }
            Caption {
                Layout.fillWidth: true
                Layout.leftMargin: 3
                Layout.rightMargin: 3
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
        rowSpacing: 8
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
        property string iconText: "◌"
        radius: 11
        implicitHeight: 220
        color: shell.paletteSidebar
        border.color: shell.paletteStroke
        ColumnLayout {
            anchors.centerIn: parent
            width: Math.min(parent.width - 30, 430)
            spacing: 8
            Label {
                Layout.alignment: Qt.AlignHCenter
                text: emptyState.iconText
                color: shell.paletteAccent
                font.pixelSize: 29
            }
            Label {
                Layout.fillWidth: true
                text: emptyState.heading
                color: shell.paletteText
                font.pixelSize: 19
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
        implicitHeight: 31
        leftPadding: 7
        rightPadding: 7
        font.pixelSize: 13
        opacity: enabled ? 1 : 0.48
        contentItem: Text {
            text: overlayButton.text
            font: overlayButton.font
            color: "#ffffff"
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: 5
            color: overlayButton.pressed ? "#70ffffff" : overlayButton.hovered || overlayButton.activeFocus ? "#38ffffff" : "transparent"
        }
    }

    component ProgressSlider: Slider {
        id: rail
        implicitHeight: 28
        leftPadding: 0
        rightPadding: 0
        Accessible.name: "播放进度"
        background: Rectangle {
            x: rail.leftPadding
            y: rail.topPadding + (rail.availableHeight - height) / 2
            width: rail.availableWidth
            height: 4
            radius: 2
            color: "#70ffffff"
            Rectangle {
                width: rail.visualPosition * parent.width
                height: parent.height
                radius: parent.radius
                color: "#b6a4ff"
            }
        }
        handle: Rectangle {
            x: rail.leftPadding + rail.visualPosition * (rail.availableWidth - width)
            y: rail.topPadding + (rail.availableHeight - height) / 2
            width: 12
            height: 12
            radius: 6
            color: "#ded4ff"
            border.width: rail.activeFocus ? 1 : 0
            border.color: "white"
        }
    }

    FileDialog {
        id: movieDialog
        title: "打开本地视频"
        nameFilters: ["视频文件 (*.mkv *.mp4 *.webm *.mov *.avi *.ts *.m2ts *.m4v *.flv *.wmv *.mpg *.mpeg *.ogv *.asf)", "全部文件 (*)"]
        onAccepted: {
            app.openLocal(selectedFile);
            shell.enterPlayer();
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
        sequence: "Ctrl+O"
        onActivated: movieDialog.open()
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
        onActivated: playback.togglePause()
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
        onActivated: shell.showNormal()
    }

    Rectangle {
        objectName: "animePlayerSurface"
        anchors.fill: parent
        color: shell.paletteCanvas
        RowLayout {
            anchors.fill: parent
            spacing: 0

            Rectangle {
                id: sidebar
                Layout.preferredWidth: 192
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
                        Layout.bottomMargin: 27
                        spacing: 10
                        Rectangle {
                            implicitWidth: 35
                            implicitHeight: 35
                            radius: 8
                            color: shell.paletteAccent
                            Label {
                                anchors.centerIn: parent
                                text: "▶"
                                color: shell.paletteOnAccent
                                font.pixelSize: 17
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
                        iconText: "◈"
                        routeName: "discover"
                    }
                    NavigationItem {
                        Layout.fillWidth: true
                        text: "追番"
                        iconText: "▤"
                        routeName: "following"
                    }
                    NavigationItem {
                        Layout.fillWidth: true
                        text: "片库"
                        iconText: "▣"
                        routeName: "library"
                    }
                    NavigationItem {
                        Layout.fillWidth: true
                        text: "下载"
                        iconText: "↓"
                        routeName: "downloads"
                    }
                    Item {
                        Layout.fillHeight: true
                    }
                    NavigationItem {
                        Layout.fillWidth: true
                        text: "设置"
                        iconText: "≡"
                        routeName: "settings"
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
                        spacing: 12

                        TextField {
                            id: searchField
                            Layout.preferredWidth: Math.min(420, parent.width * 0.68)
                            implicitHeight: 39
                            placeholderText: "搜索番剧"
                            placeholderTextColor: shell.paletteFaint
                            color: shell.paletteText
                            font.pixelSize: 13
                            leftPadding: 15
                            rightPadding: 15
                            selectByMouse: true
                            onAccepted: shell.performSearch()
                            background: Rectangle {
                                color: shell.paletteSidebar
                                border.color: searchField.activeFocus ? shell.paletteAccent : shell.paletteStroke
                                radius: 7
                            }
                        }

                        Action {
                            text: "搜索"
                            onClicked: shell.performSearch()
                        }
                        Item {
                            Layout.fillWidth: true
                        }
                        Action {
                            text: "打开视频"
                            onClicked: movieDialog.open()
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    ScrollView {
                        id: browseScroll
                        anchors.fill: parent
                        visible: shell.route === "discover" || shell.route === "following"
                        clip: true
                        contentWidth: availableWidth
                        contentHeight: browseColumn.implicitHeight
                        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                        readonly property real viewportTop: contentItem ? contentItem.contentY || 0 : 0
                        readonly property real shelfWidth: Math.max(260, availableWidth - 60)
                        readonly property var followed: visible && shell.route === "following" ? app.follows : []
                        readonly property var featuredCards: visible && shell.homeDiscovery ? app.featured || [] : []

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
                                    quiet: true
                                    onClicked: shell.resetSearch()
                                }
                                Action {
                                    visible: shell.route === "following" || !shell.searchActive
                                    text: shell.route === "following" ? "检查更新" : "刷新"
                                    onClicked: {
                                        if (shell.route === "following")
                                            app.refresh();
                                        else
                                            app.showCalendar();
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
                                radius: 10
                                color: shell.darkTheme ? "#211d2d" : shell.palettePanel
                                border.color: shell.darkTheme ? "#3a304a" : shell.paletteStroke

                                ColumnLayout {
                                    id: featuredContent
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.leftMargin: 13
                                    anchors.rightMargin: 13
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
                                            enabled: recommendations.contentX > 0
                                            Accessible.name: "上一组注目动画"
                                            onClicked: recommendations.contentX = Math.max(0, recommendations.contentX - recommendations.width * 0.65)
                                        }
                                        Action {
                                            visible: recommendations.contentWidth > recommendations.width
                                            text: "›"
                                            quiet: true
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
                                        Layout.preferredHeight: 185
                                        visible: count > 0
                                        orientation: ListView.Horizontal
                                        boundsBehavior: Flickable.StopAtBounds
                                        clip: true
                                        spacing: 10
                                        cacheBuffer: 122
                                        model: browseScroll.featuredCards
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
                                    radius: 8
                                    border.color: shell.paletteStroke
                                    color: shell.paletteSidebar
                                    RowLayout {
                                        id: modeSwitch
                                        anchors.centerIn: parent
                                        spacing: 3
                                        Action {
                                            objectName: "discoveryGridMode"
                                            text: "网格模式"
                                            primary: app.discoveryMode !== "schedule"
                                            quiet: true
                                            onClicked: app.setDiscoveryMode("grid")
                                        }
                                        Action {
                                            objectName: "discoveryScheduleMode"
                                            text: "追番模式"
                                            primary: app.discoveryMode === "schedule"
                                            quiet: true
                                            onClicked: app.setDiscoveryMode("schedule")
                                        }
                                    }
                                }

                                DiscoverySelect {
                                    objectName: "discoverySort"
                                    Layout.preferredWidth: 115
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
                                    primary: shell.filtersOpen
                                    onClicked: shell.filtersOpen = !shell.filtersOpen
                                }

                                Item {
                                    Layout.fillWidth: true
                                }
                            }

                            Rectangle {
                                id: optionsPanel
                                visible: shell.route === "discover" && shell.filtersOpen
                                Layout.fillWidth: true
                                Layout.leftMargin: 30
                                Layout.rightMargin: 30
                                Layout.preferredHeight: filterInputs.implicitHeight + 24
                                radius: 8
                                color: shell.paletteSidebar
                                border.color: shell.paletteStroke

                                ColumnLayout {
                                    id: filterInputs
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.margins: 12
                                    spacing: 7

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Caption {
                                            Layout.preferredWidth: 55
                                            text: "类型"
                                        }
                                        Repeater {
                                            model: [
                                                {
                                                    key: "tv",
                                                    name: "TV"
                                                },
                                                {
                                                    key: "movie",
                                                    name: "剧场版"
                                                },
                                                {
                                                    key: "ova",
                                                    name: "OVA"
                                                }
                                            ]
                                            delegate: FacetSelect {
                                                required property var modelData
                                                facetKey: modelData.key
                                                facetName: modelData.name
                                            }
                                        }
                                        Item {
                                            Layout.fillWidth: true
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Caption {
                                            Layout.preferredWidth: 55
                                            text: "地区"
                                        }
                                        Repeater {
                                            model: [
                                                {
                                                    key: "japanese",
                                                    name: "日本"
                                                },
                                                {
                                                    key: "chinese",
                                                    name: "中国"
                                                }
                                            ]
                                            delegate: FacetSelect {
                                                required property var modelData
                                                facetKey: modelData.key
                                                facetName: modelData.name
                                            }
                                        }
                                        Item {
                                            Layout.fillWidth: true
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Caption {
                                            Layout.preferredWidth: 55
                                            text: "标题筛选"
                                        }
                                        DiscoverySelect {
                                            id: patternMode
                                            objectName: "discoveryPatternMode"
                                            Layout.preferredWidth: 104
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
                                            text: shell.filterValues().pattern
                                            placeholderText: patternMode.currentIndex >= 3 ? "例如 剧场版|总集篇" : "输入标题中的文字"
                                            selectByMouse: true
                                            enabled: patternMode.currentIndex > 0
                                            maximumLength: 128
                                            onAccepted: shell.applyTitleFilter(patternMode.currentIndex, text)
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
                                iconText: shell.route === "following" ? "▤" : "◈"
                                heading: shell.route === "following" ? "暂无追番" : app.loading ? "正在加载" : app.discoveryEnriching ? "正在补全番剧分类" : shell.searchActive ? "未找到番剧" : "暂无符合条件的番剧"
                                message: shell.route === "following" ? "在番剧详情添加追番。" : app.loading || app.discoveryEnriching ? "" : shell.activeFilterCount() > 0 ? "可调整筛选条件。" : shell.searchActive ? "试试作品原名或简称。" : "可以刷新列表或直接搜索作品。"
                            }

                            CatalogShelf {
                                id: cardGrid
                                Layout.fillWidth: true
                                Layout.leftMargin: 30
                                Layout.rightMargin: 30
                                visible: !shell.scheduleView && entries.length > 0
                                entries: !browseScroll.visible || shell.scheduleView ? [] : shell.route === "following" ? browseScroll.followed : shell.discoveryEntries
                                shelfWidth: browseScroll.shelfWidth
                                topOnPage: y
                                viewportTop: browseScroll.viewportTop
                                viewportHeight: browseScroll.height
                            }

                            ColumnLayout {
                                id: grouped
                                objectName: "discoverySchedule"
                                visible: shell.scheduleView
                                Layout.fillWidth: true
                                Layout.leftMargin: 30
                                Layout.rightMargin: 30
                                spacing: 11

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

                    ScrollView {
                        id: detailsScroll
                        anchors.fill: parent
                        visible: shell.route === "detail"
                        clip: true
                        contentWidth: availableWidth
                        contentHeight: detailColumn.implicitHeight
                        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                        ColumnLayout {
                            id: detailColumn
                            width: detailsScroll.availableWidth
                            spacing: 17
                            Item {
                                Layout.preferredHeight: 10
                            }

                            Action {
                                Layout.leftMargin: 30
                                text: "← 返回"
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
                                            text: app.isFollowing ? "已追番 · 取消" : "+ 追番"
                                            primary: !app.isFollowing
                                            enabled: !!app.detail.id
                                            onClicked: app.toggleFollow()
                                        }
                                        Action {
                                            text: "检查更新"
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
                                model: detailsScroll.visible ? app.episodes : []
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
                                    implicitHeight: 55
                                    radius: 7
                                    color: shell.paletteSidebar
                                    border.color: shell.paletteStroke

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 13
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
                                            Layout.maximumWidth: 155
                                            text: episodeRow.stateText
                                            visible: text !== episodeRow.actionLabel
                                            color: episodeRow.episodePath ? shell.paletteSuccess : shell.paletteMuted
                                        }
                                        Action {
                                            objectName: "episodeAction-" + episodeRow.modelData.number
                                            visible: episodeRow.actionLabel.length > 0
                                            enabled: !["checking", "pending"].includes(episodeRow.episodeAction)
                                            Layout.preferredWidth: 82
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

                    ScrollView {
                        id: collectionScroll
                        anchors.fill: parent
                        visible: shell.route === "library" || shell.route === "downloads"
                        clip: true
                        contentWidth: availableWidth
                        contentHeight: collectionColumn.implicitHeight
                        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                        ColumnLayout {
                            id: collectionColumn
                            width: collectionScroll.availableWidth
                            spacing: 10
                            Item {
                                Layout.preferredHeight: 17
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 30
                                Layout.rightMargin: 30
                                Layout.bottomMargin: 6
                                Label {
                                    Layout.fillWidth: true
                                    text: shell.route === "library" ? "本地片库" : "下载"
                                    color: shell.paletteText
                                    font.pixelSize: 26
                                    font.bold: true
                                }
                                Action {
                                    text: shell.route === "library" ? "打开本地文件" : "检查更新"
                                    onClicked: {
                                        if (shell.route === "library")
                                            movieDialog.open();
                                        else
                                            app.refresh();
                                    }
                                }
                            }

                            EmptyState {
                                Layout.fillWidth: true
                                Layout.leftMargin: 30
                                Layout.rightMargin: 30
                                visible: collectionEntries.count === 0
                                heading: shell.route === "library" ? "片库为空" : "暂无下载任务"
                                iconText: shell.route === "library" ? "▣" : "↓"
                                message: shell.route === "library" ? "打开本地视频，或等待追番下载完成。" : "符合选种条件的新集会自动加入这里。"
                            }

                            Repeater {
                                id: collectionEntries
                                model: !collectionScroll.visible ? [] : shell.route === "library" ? app.media : app.tasks
                                delegate: Rectangle {
                                    id: collectionCard
                                    required property var modelData
                                    readonly property bool isLibrary: shell.route === "library"
                                    readonly property bool canPlay: isLibrary && !!modelData.path && !modelData.deleted && modelData.available !== false
                                    readonly property bool failed: modelData.state === "failed" || modelData.state === "canceled" || modelData.state === "cancelled" || modelData.state === "error"
                                    readonly property bool transferable: modelData.state === "running" || modelData.state === "downloading" || modelData.state === "active" || modelData.state === "queued" || modelData.state === "waiting"
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 30
                                    Layout.rightMargin: 30
                                    implicitHeight: isLibrary ? 72 : 88
                                    color: shell.paletteSidebar
                                    radius: 8
                                    border.color: shell.paletteStroke

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 13
                                        anchors.rightMargin: 10
                                        spacing: 9

                                        Rectangle {
                                            Layout.preferredWidth: 39
                                            Layout.preferredHeight: 39
                                            radius: 7
                                            color: shell.paletteSelected
                                            Label {
                                                anchors.centerIn: parent
                                                text: collectionCard.isLibrary ? "▶" : "↓"
                                                color: shell.paletteAccent
                                                font.pixelSize: 16
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.leftMargin: 4
                                            spacing: 5
                                            Label {
                                                Layout.fillWidth: true
                                                text: collectionCard.modelData.title || "未命名"
                                                textFormat: Text.PlainText
                                                color: shell.paletteText
                                                font.pixelSize: 14
                                                font.bold: true
                                                elide: Text.ElideRight
                                            }
                                            Caption {
                                                Layout.fillWidth: true
                                                text: {
                                                    const item = collectionCard.modelData;
                                                    const episode = Number(item.episode) > 0 ? "第 " + item.episode + " 集  ·  " : "";
                                                    if (!collectionCard.isLibrary)
                                                        return episode + shell.stateLabel(item.state) + (item.detail ? "  ·  " + item.detail : "");
                                                    return episode + (item.deleted ? "已清理" : !collectionCard.canPlay ? "文件缺失" : item.watched ? "已看" : "可播放");
                                                }
                                                color: collectionCard.failed && !collectionCard.isLibrary ? shell.paletteWarning : shell.paletteMuted
                                            }
                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 3
                                                visible: !collectionCard.isLibrary && collectionCard.transferable
                                                color: shell.paletteTrack
                                                radius: 2
                                                Rectangle {
                                                    height: parent.height
                                                    width: parent.width * Math.max(0, Math.min(100, Number(collectionCard.modelData.percent) || 0)) / 100
                                                    color: shell.paletteAccent
                                                    radius: 2
                                                }
                                            }
                                        }

                                        Action {
                                            visible: collectionCard.isLibrary && collectionCard.canPlay
                                            text: collectionCard.modelData.watched ? "标为未看" : "标为已看"
                                            quiet: true
                                            onClicked: app.markWatched(collectionCard.modelData.path, !collectionCard.modelData.watched)
                                        }
                                        Action {
                                            visible: collectionCard.isLibrary && collectionCard.canPlay && !!collectionCard.modelData.managed
                                            text: collectionCard.modelData.keep ? "取消保留" : "保留"
                                            quiet: true
                                            onClicked: app.keepEpisode(collectionCard.modelData.path, !collectionCard.modelData.keep)
                                        }
                                        Action {
                                            visible: collectionCard.isLibrary && collectionCard.canPlay
                                            text: "播放"
                                            primary: true
                                            onClicked: shell.openVideo(collectionCard.modelData.path)
                                        }
                                        Action {
                                            visible: !collectionCard.isLibrary && collectionCard.failed
                                            text: "重试"
                                            onClicked: app.retry(collectionCard.modelData.hash)
                                        }
                                        Action {
                                            visible: !collectionCard.isLibrary && collectionCard.transferable
                                            text: "取消"
                                            quiet: true
                                            onClicked: app.cancel(collectionCard.modelData.hash)
                                        }
                                    }
                                }
                            }
                            Item {
                                Layout.preferredHeight: 14
                            }
                        }
                    }

                    ScrollView {
                        id: settingsScroll
                        anchors.fill: parent
                        visible: shell.route === "settings"
                        clip: true
                        contentWidth: availableWidth
                        contentHeight: settingsColumn.implicitHeight
                        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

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
                            Label {
                                Layout.fillWidth: true
                                Layout.leftMargin: 30
                                Layout.rightMargin: 30
                                text: "设置"
                                color: shell.paletteText
                                font.pixelSize: 26
                                font.bold: true
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.leftMargin: 30
                                Layout.rightMargin: 30
                                Layout.preferredHeight: 66
                                radius: 9
                                color: shell.paletteSidebar
                                border.color: shell.paletteStroke

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 15
                                    anchors.rightMargin: 15
                                    spacing: 12

                                    Label {
                                        Layout.fillWidth: true
                                        text: "界面主题"
                                        color: shell.paletteText
                                        font.bold: true
                                        font.pixelSize: 16
                                    }

                                    RowLayout {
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

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.leftMargin: 30
                                Layout.rightMargin: 30
                                Layout.preferredHeight: 147
                                radius: 9
                                color: shell.paletteSidebar
                                border.color: shell.paletteStroke
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 15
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
                                        Switch {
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
                                        SpinBox {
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
                                Layout.preferredHeight: storageColumn.implicitHeight + 30
                                radius: 9
                                color: shell.paletteSidebar
                                border.color: shell.paletteStroke

                                ColumnLayout {
                                    id: storageColumn
                                    anchors.fill: parent
                                    anchors.margins: 15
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
                                        Switch {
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
                                Layout.preferredHeight: cacheColumn.implicitHeight + 30
                                radius: 9
                                color: shell.paletteSidebar
                                border.color: shell.paletteStroke

                                ColumnLayout {
                                    id: cacheColumn
                                    anchors.fill: parent
                                    anchors.margins: 15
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
                                        SpinBox {
                                            id: cacheDays
                                            from: 1
                                            to: 365
                                            editable: true
                                            value: app.cacheKeepDays
                                            enabled: cacheCleanupSwitch.checked
                                            Accessible.name: "缓存保留天数"
                                            onValueModified: app.setCacheCleanup(cacheCleanupSwitch.checked, value)
                                        }
                                        Switch {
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
                        }
                    }

                    ColumnLayout {
                        id: playing
                        anchors.fill: parent
                        anchors.margins: shell.isFullscreen ? 0 : 20
                        visible: shell.route === "player"
                        spacing: shell.isFullscreen ? 0 : 9
                        onVisibleChanged: {
                            if (visible)
                                screen.revealControls();
                            else
                                controlsTimeout.stop();
                        }
                        readonly property var currentEntry: shell.mediaEntry(playback.mediaPath)
                        readonly property bool hasEpisodeContext: !!currentEntry && Number(currentEntry.subject) > 0
                            && Number(currentEntry.subject) === Number((app.detail || {}).id)

                        RowLayout {
                            Layout.fillWidth: true
                            visible: !shell.isFullscreen
                            spacing: 10
                            Action {
                                text: "← 返回"
                                quiet: true
                                onClicked: shell.go(shell.previousRoute)
                            }
                            Label {
                                objectName: "playerTitle"
                                Layout.fillWidth: true
                                color: shell.paletteText
                                font.pixelSize: 15
                                font.bold: true
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                text: playing.currentEntry && playing.currentEntry.episode > 0
                                      ? (playing.hasEpisodeContext ? app.detail.title : playing.currentEntry.title)
                                        + " " + shell.episodeNumber(playing.currentEntry.episode)
                                      : shell.nativePath(playback.mediaPath) || "播放"
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: shell.isFullscreen ? 0 : 9
                            Rectangle {
                                id: screen
                                objectName: "videoScreen"
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                color: "#08080c"
                                border.color: shell.isFullscreen ? "transparent" : shell.paletteStroke
                                clip: true

                                property bool recentlyActive: true
                                property real pendingSeek: -1
                                readonly property bool controlsVisible: recentlyActive || playbackRail.dragging
                                    || subtitleOptions.opened || danmakuOptions.opened || speedOptions.opened
                                readonly property real displayPosition: playbackRail.dragging ? playbackRail.value
                                    : pendingSeek >= 0 ? pendingSeek : playback.position

                                function revealControls() {
                                    recentlyActive = true;
                                    if (playing.visible)
                                        controlsTimeout.restart();
                                }
                                function seekTo(seconds) {
                                    if (!playbackRail.enabled)
                                        return;
                                    pendingSeek = Math.max(0, Math.min(playback.duration, seconds));
                                    seekTimeout.restart();
                                    playback.seek(pendingSeek);
                                }

                                Timer {
                                    id: controlsTimeout
                                    objectName: "playbackControlsTimeout"
                                    interval: 2500
                                    onTriggered: screen.recentlyActive = false
                                }
                                Timer {
                                    id: seekTimeout
                                    interval: 1500
                                    onTriggered: screen.pendingSeek = -1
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
                                Label {
                                    width: Math.min(parent.width - 30, 530)
                                    anchors.centerIn: parent
                                    color: playback.error ? "#f1c18d" : "#d2cede"
                                    font.pixelSize: 14
                                    text: playback.error || (playback.mediaPath ? "" : "打开视频开始播放")
                                    visible: text.length > 0
                                    wrapMode: Text.Wrap
                                    horizontalAlignment: Text.AlignHCenter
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
                                    property point lastPosition: Qt.point(-1, -1)
                                    onPointChanged: {
                                        if (point.position.x !== lastPosition.x || point.position.y !== lastPosition.y) {
                                            lastPosition = point.position;
                                            screen.revealControls();
                                        }
                                    }
                                    onHoveredChanged: {
                                        if (hovered)
                                            screen.revealControls();
                                    }
                                }
                                MouseArea {
                                    objectName: "videoClickArea"
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton
                                    onClicked: {
                                        screen.revealControls();
                                        if (playback.mediaPath)
                                            playback.togglePause();
                                    }
                                }

                                Rectangle {
                                    id: playbackHud
                                    objectName: "playbackHud"
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: 92
                                    visible: opacity > 0
                                    enabled: screen.controlsVisible
                                    opacity: screen.controlsVisible ? 1 : 0
                                    Behavior on opacity { NumberAnimation { duration: 160 } }
                                    gradient: Gradient {
                                        GradientStop { position: 0; color: "#00000000" }
                                        GradientStop { position: 0.55; color: "#c0000000" }
                                        GradientStop { position: 1; color: "#ef000000" }
                                    }
                                    palette.windowText: "#ffffff"
                                    palette.buttonText: "#ffffff"
                                    palette.text: "#f5f3ff"
                                    palette.button: "#26242f"
                                    palette.window: "#1c1b24"
                                    palette.base: "#1c1b24"
                                    palette.highlight: "#b6a4ff"
                                    palette.highlightedText: "#211a37"

                                    // Keep buttons and timeline gestures from toggling the video behind the HUD.
                                    MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton }

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 13
                                        anchors.rightMargin: 13
                                        anchors.topMargin: 9
                                        anchors.bottomMargin: 8
                                        spacing: 0

                                        ProgressSlider {
                                            id: playbackRail
                                            objectName: "playbackRail"
                                            property bool dragging: false
                                            Layout.fillWidth: true
                                            from: 0
                                            to: Math.max(1, playback.duration)
                                            enabled: playback.duration > 0 && !!playback.mediaPath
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
                                                    // Let Slider finish updating the value for the release coordinate.
                                                    Qt.callLater(function () {
                                                        if (!playbackRail.pressed && playbackRail.dragging) {
                                                            screen.seekTo(playbackRail.value);
                                                            playbackRail.dragging = false;
                                                            screen.revealControls();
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
                                            spacing: 4
                                            VideoControl {
                                                objectName: "videoPlayPause"
                                                text: playback.paused ? "▶" : "Ⅱ"
                                                Accessible.name: playback.paused ? "播放" : "暂停"
                                                enabled: !!playback.mediaPath
                                                onClicked: playback.togglePause()
                                            }
                                            Label {
                                                color: "#f5f3ff"
                                                font.pixelSize: 12
                                                text: shell.timeLabel(screen.displayPosition) + " / " + shell.timeLabel(playback.duration)
                                            }
                                            Item { Layout.fillWidth: true }
                                            VideoControl {
                                                text: playback.speed + "×"
                                                Accessible.name: "播放倍速"
                                                enabled: !!playback.mediaPath
                                                onClicked: speedOptions.open()
                                                Menu {
                                                    id: speedOptions
                                                    y: -height - 6
                                                    Instantiator {
                                                        model: [0.5, 0.75, 1, 1.25, 1.5, 2]
                                                        onObjectAdded: function (index, item) { speedOptions.insertItem(index, item); }
                                                        onObjectRemoved: function (index, item) { speedOptions.removeItem(item); }
                                                        delegate: MenuItem {
                                                            required property real modelData
                                                            text: modelData + "×"
                                                            checkable: true
                                                            checked: playback.speed === modelData
                                                            onTriggered: playback.speed = modelData
                                                        }
                                                    }
                                                }
                                            }
                                            VideoControl {
                                                text: "字幕"
                                                Accessible.name: "字幕设置"
                                                enabled: !!playback.mediaPath
                                                onClicked: subtitleOptions.open()
                                                Menu {
                                                    id: subtitleOptions
                                                    y: -height - 6
                                                    MenuItem { text: "加载外挂字幕"; onTriggered: subtitleDialog.open() }
                                                    MenuItem {
                                                        text: "关闭字幕"
                                                        checkable: true
                                                        checked: playback.subtitleTrack === -1
                                                        onTriggered: playback.subtitleTrack = -1
                                                    }
                                                    Instantiator {
                                                        model: playback.subtitleTracks || []
                                                        onObjectAdded: function (index, item) { subtitleOptions.insertItem(index + 2, item); }
                                                        onObjectRemoved: function (index, item) { subtitleOptions.removeItem(item); }
                                                        delegate: MenuItem {
                                                            required property var modelData
                                                            text: modelData.title
                                                            checkable: true
                                                            checked: playback.subtitleTrack === modelData.id
                                                            onTriggered: playback.subtitleTrack = modelData.id
                                                        }
                                                    }
                                                }
                                            }
                                            VideoControl {
                                                text: "弹幕"
                                                enabled: !!playback.mediaPath
                                                onClicked: danmakuOptions.open()
                                                Menu {
                                                    id: danmakuOptions
                                                    y: -height - 6
                                                    MenuItem { text: "导入弹幕"; onTriggered: danmakuDialog.open() }
                                                    MenuItem {
                                                        text: "显示弹幕"
                                                        checkable: true
                                                        checked: shell.showDanmaku
                                                        onTriggered: shell.showDanmaku = checked
                                                    }
                                                    MenuSeparator {}
                                                    MenuItem {
                                                        text: "提前 0.5 秒"
                                                        enabled: playback.hasDanmaku && shell.danmakuOffset > -60
                                                        onTriggered: shell.danmakuOffset -= 0.5
                                                    }
                                                    MenuItem {
                                                        text: "延后 0.5 秒"
                                                        enabled: playback.hasDanmaku && shell.danmakuOffset < 60
                                                        onTriggered: shell.danmakuOffset += 0.5
                                                    }
                                                    MenuItem {
                                                        text: "重置偏移（" + shell.danmakuOffset.toFixed(1) + " 秒）"
                                                        enabled: playback.hasDanmaku && shell.danmakuOffset !== 0
                                                        onTriggered: shell.danmakuOffset = 0
                                                    }
                                                }
                                            }
                                            VideoControl {
                                                text: shell.isFullscreen ? "退出全屏" : "全屏"
                                                onClicked: shell.toggleFullscreen()
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillHeight: true
                                Layout.preferredWidth: Math.min(278, Math.max(183, playing.width * 0.26))
                                visible: !shell.isFullscreen && playing.hasEpisodeContext && app.episodes.length > 0
                                color: shell.paletteSidebar
                                border.color: shell.paletteStroke
                                radius: 8

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 7

                                    Label {
                                        Layout.fillWidth: true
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
                                        delegate: RowLayout {
                                            id: playlistEntry
                                            required property var modelData
                                            readonly property bool current: playing.currentEntry
                                                && Number(modelData.number) === Number(playing.currentEntry.episode)
                                            readonly property bool inViewport: y + height > playlist.contentY
                                                && y < playlist.contentY + playlist.height
                                            readonly property string actionText: shell.episodeActionLabel(modelData.action)
                                            width: playlist.width - 10
                                            height: 37
                                            spacing: 2
                                            Action {
                                                id: episodePlay
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                leftPadding: 7
                                                rightPadding: 7
                                                primary: playlistEntry.current
                                                quiet: !playlistEntry.current
                                                enabled: !!playlistEntry.modelData.path
                                                opacity: 1
                                                Accessible.name: shell.episodeNumber(playlistEntry.modelData.number)
                                                    + (playlistEntry.modelData.title ? " " + playlistEntry.modelData.title : "")
                                                contentItem: RowLayout {
                                                    spacing: 5
                                                    Text {
                                                        text: shell.episodeNumber(playlistEntry.modelData.number)
                                                        font.pixelSize: 13
                                                        color: episodePlay.primary ? shell.paletteOnAccent : shell.paletteText
                                                    }
                                                    Item {
                                                        id: titleClip
                                                        Layout.fillWidth: true
                                                        Layout.fillHeight: true
                                                        clip: true
                                                        Text {
                                                            id: episodeTitle
                                                            objectName: "episodeTitle-" + playlistEntry.modelData.number
                                                            readonly property real overflow: Math.max(0, implicitWidth - titleClip.width)
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: playlistEntry.modelData.title || ""
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: 12
                                                            color: episodePlay.primary ? shell.paletteOnAccent : shell.paletteText
                                                            SequentialAnimation on x {
                                                                running: playlist.visible && playlistEntry.inViewport && episodeTitle.overflow > 1
                                                                loops: Animation.Infinite
                                                                PauseAnimation { duration: 950 }
                                                                NumberAnimation {
                                                                    from: 0
                                                                    to: -episodeTitle.overflow
                                                                    duration: Math.max(750, episodeTitle.overflow * 22)
                                                                    easing.type: Easing.Linear
                                                                }
                                                                PauseAnimation { duration: 950 }
                                                                PropertyAction { value: 0 }
                                                                onStopped: episodeTitle.x = 0
                                                            }
                                                        }
                                                    }
                                                }
                                                onClicked: shell.openVideo(playlistEntry.modelData.path)
                                            }
                                            Action {
                                                objectName: "playlistAction-" + playlistEntry.modelData.number
                                                visible: !playlistEntry.modelData.path && playlistEntry.actionText.length > 0
                                                text: playlistEntry.actionText
                                                leftPadding: 6
                                                rightPadding: 6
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

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    visible: !shell.isFullscreen && (app.notice || "").length > 0
                    color: shell.paletteSidebar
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
