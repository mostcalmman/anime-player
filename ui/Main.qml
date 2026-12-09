pragma ComponentBehavior: Bound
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

    readonly property color paletteCanvas: "#111119"
    readonly property color paletteSidebar: "#161620"
    readonly property color palettePanel: "#1c1c28"
    readonly property color paletteRaised: "#242434"
    readonly property color paletteStroke: "#2b2b3c"
    readonly property color paletteText: "#f4f2ff"
    readonly property color paletteMuted: "#aaa8bd"
    readonly property color paletteFaint: "#77748d"
    readonly property color paletteAccent: "#b6a4ff"
    readonly property color paletteOnAccent: "#211a37"
    readonly property color paletteSuccess: "#9be3c8"
    readonly property color paletteWarning: "#f1c18d"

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

    property string route: "discover"
    property string previousRoute: "discover"
    property string detailOrigin: "discover"
    property bool searchActive: false
    property string searchTerm: ""
    property bool showDanmaku: true
    property real danmakuOffset: 0
    readonly property var spotlight: !app.loading && app.catalog && app.catalog.length > 0 ? app.catalog[0] : ({})
    readonly property bool isFullscreen: visibility === Window.FullScreen
    readonly property var coverPalettes: [["#393150", "#20192d"], ["#2e3c56", "#181e32"], ["#394b4e", "#1a292d"], ["#4a3b52", "#2a1b30"], ["#4c3d4b", "#2f1e2d"]]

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
                shell.enterPlayer();
            }
        }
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

    function canRedownload(state, path) {
        return !path && (state === "deleted" || state === "cleaned" || state === "已清理" || state === "文件缺失");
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
            color: control.primary ? (control.down ? "#9d87f4" : control.hovered ? "#c7baff" : shell.paletteAccent) : (control.down ? "#36364a" : control.hovered ? shell.paletteRaised : control.quiet ? "transparent" : shell.palettePanel)
            border.color: control.activeFocus ? shell.paletteAccent : control.primary || control.quiet ? "transparent" : shell.paletteStroke
            border.width: 1
        }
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
            color: nav.selected ? "#2b2440" : nav.hovered ? "#212130" : "transparent"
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
            source: poster.artwork
            asynchronous: true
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
        implicitHeight: Math.round(width * 1.36) + 62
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
                color: shell.paletteText
                font.pixelSize: 14
                font.bold: true
                elide: Text.ElideRight
            }
            Caption {
                Layout.fillWidth: true
                Layout.leftMargin: 3
                Layout.rightMargin: 3
                text: card.entry.state || card.entry.day || card.entry.weekday || ""
                visible: text.length > 0
            }
            Item {
                Layout.fillHeight: true
            }
        }
        onClicked: shell.subject(entry)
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

    component ProgressSlider: Slider {
        id: rail
        implicitHeight: 28
        leftPadding: 0
        rightPadding: 0
        background: Rectangle {
            x: rail.leftPadding
            y: rail.topPadding + (rail.availableHeight - height) / 2
            width: rail.availableWidth
            height: 4
            radius: 2
            color: "#3e3b50"
            Rectangle {
                width: rail.visualPosition * parent.width
                height: parent.height
                radius: parent.radius
                color: shell.paletteAccent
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
            border.color: "#ffffff"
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

                        ColumnLayout {
                            id: browseColumn
                            width: browseScroll.availableWidth
                            spacing: 16

                            Item {
                                Layout.preferredHeight: 11
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 30
                                Layout.rightMargin: 30
                                Label {
                                    Layout.fillWidth: true
                                    text: shell.route === "following" ? "我的追番" : shell.searchActive ? "搜索结果" : "本周新番"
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
                                id: hero
                                Layout.fillWidth: true
                                Layout.leftMargin: 30
                                Layout.rightMargin: 30
                                Layout.preferredHeight: 192
                                visible: shell.route === "discover" && !shell.searchActive && !!shell.spotlight.id
                                radius: 11
                                clip: true
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop {
                                        position: 0
                                        color: "#292139"
                                    }
                                    GradientStop {
                                        position: 1
                                        color: "#1e1c2c"
                                    }
                                }
                                border.color: "#3a304a"
                                Image {
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: parent.width * 0.62
                                    source: hero.visible ? shell.spotlight.image || "" : ""
                                    fillMode: Image.PreserveAspectCrop
                                    opacity: 0.22
                                    asynchronous: true
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: hero.radius
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop {
                                            position: 0
                                            color: "#292139"
                                        }
                                        GradientStop {
                                            position: 0.46
                                            color: "#ef262034"
                                        }
                                        GradientStop {
                                            position: 1
                                            color: "#24262034"
                                        }
                                    }
                                }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 16
                                    spacing: 20
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        spacing: 9
                                        Label {
                                            Layout.fillWidth: true
                                            text: shell.spotlight.title || ""
                                            font.pixelSize: 25
                                            font.bold: true
                                            color: shell.paletteText
                                            elide: Text.ElideRight
                                        }
                                        Caption {
                                            Layout.fillWidth: true
                                            text: shell.spotlight.summary || ""
                                            visible: text.length > 0
                                            font.pixelSize: 13
                                            wrapMode: Text.Wrap
                                            maximumLineCount: 2
                                        }
                                        Action {
                                            text: "查看详情"
                                            primary: true
                                            onClicked: shell.subject(shell.spotlight)
                                        }
                                    }
                                    Poster {
                                        Layout.fillHeight: true
                                        Layout.preferredWidth: 110
                                        artwork: hero.visible ? shell.spotlight.image || "" : ""
                                        caption: shell.spotlight.title || ""
                                    }
                                }
                            }

                            EmptyState {
                                Layout.fillWidth: true
                                Layout.leftMargin: 30
                                Layout.rightMargin: 30
                                visible: shelf.count === 0
                                iconText: shell.route === "following" ? "▤" : "◈"
                                heading: app.loading && shell.route === "discover" ? "正在加载" : shell.route === "following" ? "暂无追番" : shell.searchActive ? "未找到番剧" : "暂无放送数据"
                                message: app.loading && shell.route === "discover" ? "" : shell.route === "following" ? "在番剧详情添加追番。" : shell.searchActive ? "试试作品原名或简称。" : "可以刷新列表或直接搜索作品。"
                            }

                            GridLayout {
                                id: cardGrid
                                Layout.fillWidth: true
                                Layout.leftMargin: 30
                                Layout.rightMargin: 30
                                columnSpacing: 15
                                rowSpacing: 8
                                readonly property real shelfWidth: Math.max(260, browseScroll.availableWidth - 60)
                                columns: Math.min(7, Math.max(2, Math.floor((shelfWidth + columnSpacing) / 158)))
                                readonly property real cardWidth: Math.floor((shelfWidth - (columns - 1) * columnSpacing) / columns)
                                Repeater {
                                    id: shelf
                                    model: !browseScroll.visible ? [] : shell.route === "following" ? app.follows : app.loading ? [] : app.catalog
                                    delegate: PosterCard {
                                        required property var modelData
                                        required property int index
                                        readonly property real rowY: cardGrid.y + Math.floor(index / cardGrid.columns) * (implicitHeight + cardGrid.rowSpacing)
                                        Layout.preferredWidth: cardGrid.cardWidth
                                        Layout.minimumWidth: cardGrid.cardWidth
                                        Layout.maximumWidth: cardGrid.cardWidth
                                        entry: modelData
                                        loadArtwork: {
                                            const flickable = browseScroll.contentItem;
                                            const scrollY = flickable ? flickable.contentY || 0 : 0;
                                            return rowY + implicitHeight >= scrollY - 240 && rowY <= scrollY + browseScroll.height + 240;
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
                                        font.pixelSize: 27
                                        font.bold: true
                                        color: shell.paletteText
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }
                                    Caption {
                                        text: Number(app.detail.score) > 0 ? "Bangumi 评分  " + Number(app.detail.score).toFixed(1) : "暂无评分"
                                        color: Number(app.detail.score) > 0 ? "#e9cb87" : shell.paletteFaint
                                        font.pixelSize: 13
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: app.detail.summary || "暂无简介"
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
                                            visible: app.isFollowing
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
                                        }
                                        Caption {
                                            text: shell.stateLabel(episodeRow.modelData.state)
                                            color: episodeRow.episodePath ? shell.paletteSuccess : shell.paletteMuted
                                        }
                                        Action {
                                            visible: !!episodeRow.episodePath || shell.canRedownload(episodeRow.modelData.state, episodeRow.episodePath)
                                            text: episodeRow.episodePath ? "播放" : "重新下载"
                                            primary: !!episodeRow.episodePath
                                            onClicked: {
                                                if (episodeRow.episodePath)
                                                    shell.openVideo(episodeRow.episodePath);
                                                else
                                                    app.redownload(episodeRow.modelData.number);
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
                                            color: "#312842"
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
                                                color: "#414052"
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

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 30
                                Layout.rightMargin: 30
                                Caption {
                                    Layout.fillWidth: true
                                    text: "关闭窗口后可在系统托盘继续检查追番。"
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
                                Layout.fillWidth: true
                                color: shell.paletteText
                                font.pixelSize: 14
                                font.bold: true
                                elide: Text.ElideRight
                                text: shell.nativePath(playback.mediaPath) || "播放"
                            }
                            Action {
                                text: "打开视频"
                                quiet: true
                                onClicked: movieDialog.open()
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 9
                            Rectangle {
                                id: screen
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                color: "#08080c"
                                border.color: shell.isFullscreen ? "transparent" : shell.paletteStroke
                                clip: true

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
                                    color: playback.error ? shell.paletteWarning : shell.paletteMuted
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

                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton
                                    onDoubleClicked: shell.toggleFullscreen()
                                }
                            }

                            Rectangle {
                                Layout.fillHeight: true
                                Layout.preferredWidth: 218
                                visible: !shell.isFullscreen && playing.width >= 790 && shell.previousRoute === "detail" && app.episodes.length > 0
                                color: shell.paletteSidebar
                                border.color: shell.paletteStroke
                                radius: 8

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 10

                                    Label {
                                        Layout.fillWidth: true
                                        text: app.detail.title || "分集"
                                        color: shell.paletteText
                                        font.bold: true
                                        font.pixelSize: 15
                                        elide: Text.ElideRight
                                    }
                                    ListView {
                                        id: playlist
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        clip: true
                                        spacing: 3
                                        model: app.episodes
                                        ScrollBar.vertical: ScrollBar {
                                            policy: ScrollBar.AsNeeded
                                        }
                                        delegate: Action {
                                            id: playlistEntry
                                            required property var modelData
                                            width: playlist.width
                                            text: "第 " + modelData.number + " 集  ·  " + shell.stateLabel(modelData.state)
                                            Accessible.name: text
                                            quiet: true
                                            enabled: !!modelData.path
                                            primary: !!modelData.path && playback.mediaPath === modelData.path
                                            onClicked: shell.openVideo(modelData.path)
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 82
                            color: shell.paletteSidebar
                            radius: shell.isFullscreen ? 0 : 8
                            border.color: shell.paletteStroke

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                anchors.topMargin: 4
                                anchors.bottomMargin: 7
                                spacing: 0

                                ProgressSlider {
                                    id: playbackRail
                                    Layout.fillWidth: true
                                    from: 0
                                    to: Math.max(1, playback.duration)
                                    value: playback.position
                                    enabled: playback.duration > 0
                                    onMoved: {
                                        if (!pressed)
                                            playback.seek(value);
                                    }
                                    onPressedChanged: {
                                        if (!pressed && enabled)
                                            playback.seek(value);
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Action {
                                        text: playback.paused ? "播放" : "暂停"
                                        primary: true
                                        enabled: !!playback.mediaPath
                                        onClicked: playback.togglePause()
                                    }
                                    Caption {
                                        text: shell.timeLabel(playback.position) + " / " + shell.timeLabel(playback.duration)
                                    }
                                    Item {
                                        Layout.fillWidth: true
                                    }
                                    ComboBox {
                                        id: speedMenu
                                        Layout.preferredWidth: 75
                                        model: [0.5, 0.75, 1, 1.25, 1.5, 2]
                                        currentIndex: Math.max(0, model.indexOf(playback.speed))
                                        textRole: ""
                                        displayText: model[currentIndex] + "×"
                                        Accessible.name: "播放倍速"
                                        enabled: !!playback.mediaPath
                                        delegate: ItemDelegate {
                                            required property var modelData
                                            required property int index
                                            width: speedMenu.width
                                            text: modelData + "×"
                                            highlighted: speedMenu.highlightedIndex === index
                                        }
                                        onActivated: playback.speed = model[index]
                                    }
                                    ComboBox {
                                        id: trackMenu
                                        readonly property var tracks: {
                                            const rows = playback.subtitleTracks || [];
                                            const options = [
                                                {
                                                    id: -1,
                                                    title: "关闭字幕"
                                                }
                                            ];
                                            for (let i = 0; i < rows.length; ++i)
                                                options.push(rows[i]);
                                            return options;
                                        }
                                        Layout.preferredWidth: 110
                                        visible: tracks.length > 1
                                        model: tracks
                                        textRole: "title"
                                        valueRole: "id"
                                        currentIndex: Math.max(0, tracks.findIndex(function (track) {
                                            return track.id === playback.subtitleTrack;
                                        }))
                                        Accessible.name: "字幕轨道"
                                        onActivated: playback.subtitleTrack = currentValue
                                    }
                                    Action {
                                        text: "外挂字幕"
                                        quiet: true
                                        enabled: !!playback.mediaPath
                                        onClicked: subtitleDialog.open()
                                    }
                                    Action {
                                        id: danmakuButton
                                        text: "弹幕 ▾"
                                        quiet: true
                                        enabled: !!playback.mediaPath
                                        onClicked: danmakuOptions.open()
                                        Menu {
                                            id: danmakuOptions
                                            y: -height - 6
                                            MenuItem {
                                                text: "导入弹幕"
                                                onTriggered: danmakuDialog.open()
                                            }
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
                                    Action {
                                        text: shell.isFullscreen ? "退出全屏" : "全屏"
                                        quiet: true
                                        onClicked: shell.toggleFullscreen()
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
