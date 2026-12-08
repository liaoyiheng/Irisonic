import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Window
import Irisonic

Popup {
    id: root

    property Item blurSource: null
    property real layoutEpoch: 0

    readonly property bool hasCloud: typeof cloudService !== "undefined" && cloudService !== null
    readonly property bool loggedIn: hasCloud && cloudService.loggedIn
    readonly property bool authBusy: hasCloud && cloudService.authBusy
    readonly property string authError: hasCloud ? String(cloudService.authError || "") : ""
    readonly property var user: (hasCloud && cloudService.currentUser) ? cloudService.currentUser : ({})
    readonly property var sessionList: (hasCloud && cloudService.sessions) ? cloudService.sessions : []
    readonly property bool wsConnected: hasCloud && cloudService.wsConnected
    readonly property string syncStatus: hasCloud ? String(cloudService.syncStatus || "idle") : "idle"
    readonly property real lastSyncedAt: hasCloud ? Number(cloudService.lastSyncedAt || 0) : 0

    property bool showProfileView: loggedIn && !loginSuccessMorph
    property bool loginSuccessMorph: false
    property bool errorFlash: false
    property bool serverExpanded: false
    property bool pwSectionOpen: false
    property string pwNotice: ""
    property bool pwNoticeOk: true
    property int activeTab: 0
    property real successScale: 1.0

    anchors.centerIn: Overlay.overlay
    width: showProfileView ? 480 : 416
    modal: true; focus: true; padding: 0; transformOrigin: Item.Center
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    Behavior on width { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy }
            NumberAnimation { property: "scale"; from: 0.95; to: 1.0; duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy }
        }
    }
    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; to: 0.0; duration: Motion.dur(150); easing.type: Easing.InCubic }
            NumberAnimation { property: "scale"; to: 0.96; duration: Motion.dur(150); easing.type: Easing.InCubic }
        }
    }

    Overlay.modal: Rectangle { color: Theme.dark ? "#85000000" : "#44000000" }

    background: Item {
        transform: Translate { id: cardShake; x: 0 }
        LiquidGlassSurface { anchors.fill: parent; radius: 20; variant: "elevated"; blurSource: root.blurSource; layoutEpoch: root.layoutEpoch + root.width }
        Rectangle {
            anchors.fill: parent; radius: 20; color: "transparent"
            border.width: root.errorFlash ? 1.5 : 1
            border.color: root.errorFlash ? Theme.danger : Theme.cardBorder
            Behavior on border.color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
        }
    }

    function openAccount() {
        errorFlash = false; loginSuccessMorph = false; pwSectionOpen = false; pwNotice = ""; activeTab = 0
        if (hasCloud) {
            serverUrlField.text = String(cloudService.serverUrl || "https://irisonic.novelver.xyz")
            if (cloudService.loggedIn) {
                nicknameField.text = String(user.nickname || user.username || "")
                cloudService.refreshProfile()
                cloudService.refreshSessions()
            } else {
                passwordField.text = ""
            }
        }
        open()
        if (!loggedIn) Qt.callLater(function() { usernameField.forceActiveFocus() })
    }

    function submitLogin() {
        if (!hasCloud || authBusy || loginSuccessMorph) return
        var srv = serverUrlField.text.trim()
        if (srv.length === 0) srv = "https://irisonic.novelver.xyz"
        var u = usernameField.text.trim(), p = passwordField.text
        if (u.length === 0 || p.length === 0) { triggerErrorShake(); return }
        errorFlash = false
        cloudService.login(srv, u, p)
    }

    function triggerErrorShake() { errorFlash = true; shakeAnim.restart(); errorFlashTimer.restart() }

    function formatSyncTime(ts) {
        if (!ts || ts <= 0) return "尚未同步"
        var d = new Date(ts < 1e12 ? ts * 1000 : ts)
        var hh = d.getHours() < 10 ? "0" + d.getHours() : String(d.getHours())
        var mm = d.getMinutes() < 10 ? "0" + d.getMinutes() : String(d.getMinutes())
        return (d.getMonth() + 1) + "/" + d.getDate() + " " + hh + ":" + mm
    }

    function platformIcon(plat) {
        var s = String(plat || "").toLowerCase()
        if (s.indexOf("ios") >= 0 || s.indexOf("android") >= 0 || s.indexOf("phone") >= 0 || s.indexOf("mobile") >= 0) return "phone"
        if (s.indexOf("web") >= 0 || s.indexOf("browser") >= 0) return "globe"
        return "laptop"
    }

    onUserChanged: if (loggedIn && !nicknameField.activeFocus) nicknameField.text = String(user.nickname || user.username || "")

    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: cardShake; property: "x"; to: 8; duration: 48; easing.type: Easing.OutQuad }
        NumberAnimation { target: cardShake; property: "x"; to: -7; duration: 54; easing.type: Easing.InOutQuad }
        NumberAnimation { target: cardShake; property: "x"; to: 5; duration: 52; easing.type: Easing.InOutQuad }
        NumberAnimation { target: cardShake; property: "x"; to: -3; duration: 48; easing.type: Easing.InOutQuad }
        NumberAnimation { target: cardShake; property: "x"; to: 0; duration: 46; easing.type: Easing.OutQuad }
    }

    SequentialAnimation {
        id: successPulseAnim
        NumberAnimation { target: root; property: "successScale"; from: 0.7; to: 1.12; duration: Motion.dur(170); easing.type: Motion.curveOvershoot; easing.overshoot: 1.5 }
        NumberAnimation { target: root; property: "successScale"; to: 1.0; duration: Motion.dur(140); easing.type: Motion.curveMicro }
    }

    Timer { id: errorFlashTimer; interval: 1800; onTriggered: root.errorFlash = false }
    Timer {
        id: morphToProfileTimer; interval: 540
        onTriggered: {
            root.loginSuccessMorph = false
            if (root.hasCloud) { nicknameField.text = String(root.user.nickname || root.user.username || ""); cloudService.refreshSessions() }
        }
    }

    Connections {
        target: root.hasCloud ? cloudService : null
        function onLoginFailed(err) { if (root.opened) root.triggerErrorShake() }
        function onLoginSucceeded() {
            if (!root.opened) return
            root.errorFlash = false; root.loginSuccessMorph = true
            successPulseAnim.restart(); morphToProfileTimer.restart()
        }
        function onPasswordChanged(ok, msg) {
            root.pwNoticeOk = ok
            root.pwNotice = msg && String(msg).length > 0 ? String(msg) : (ok ? "密码已更新" : "修改密码失败")
            if (ok) { oldPwField.text = ""; newPwField.text = "" }
        }
    }

    FileDialog {
        id: avatarDialog; title: "选择头像图片"; fileMode: FileDialog.OpenFile
        nameFilters: ["图片文件 (*.png *.jpg *.jpeg *.webp)"]
        onAccepted: if (root.hasCloud) cloudService.uploadAvatarFile(selectedFile.toString())
    }

    component FieldInput: TextField {
        id: fi
        property bool invalid: false
        Layout.fillWidth: true; Layout.preferredHeight: 38
        color: Theme.labelPrimary; placeholderTextColor: Theme.labelTertiary
        selectionColor: Theme.accent; selectedTextColor: "#FFFFFF"
        font { family: Theme.fontFamily; pixelSize: 13 }
        leftPadding: 12; rightPadding: 12
        background: Rectangle {
            radius: 10; color: Theme.inputSurface; border.width: 1
            border.color: fi.invalid ? Theme.danger : (fi.activeFocus ? Theme.accent : Theme.inputBorder)
            Behavior on border.color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
            Rectangle {
                anchors { fill: parent; margins: -2 }
                radius: 12; color: "transparent"; border.width: 2
                border.color: fi.invalid ? Theme.dangerSoft : Theme.accentSoft
                opacity: (fi.activeFocus || fi.invalid) ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicroSlow); easing.type: Motion.curveMicro } }
            }
        }
    }

    contentItem: Item {
        id: accountContent
        readonly property int inset: 24
        readonly property int titleRightMargin: closeButton.width + 12
        implicitWidth: root.width
        implicitHeight: (root.showProfileView ? profileCol.implicitHeight : loginCol.implicitHeight) + inset * 2
        transform: Translate { x: cardShake.x }

        // 1. LOGGED-OUT LOGIN VIEW
        ColumnLayout {
            id: loginCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: accountContent.inset }
            spacing: 12; opacity: root.showProfileView ? 0.0 : 1.0; visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }

            RowLayout {
                Layout.fillWidth: true; Layout.rightMargin: accountContent.titleRightMargin; spacing: 12
                Rectangle {
                    Layout.preferredWidth: 42; Layout.preferredHeight: 42; radius: Theme.radiusControl; color: Theme.accentSoft; border.width: 1; border.color: Theme.accentBorder
                    SpringButton { anchors.centerIn: parent; enabled: false; opacity: 1.0; iconName: "cloud"; iconSize: 20; iconColor: Theme.accent; horizontalPadding: 0 }
                }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 2
                    Text { text: "登录 Irisonic 云账号"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: Theme.sizeSection; weight: Font.Bold } }
                    Text { text: "账号由管理员在后台开通"; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: Theme.sizeCaption } }
                }
            }

            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: serverCol.implicitHeight + 14; radius: Theme.radiusControl
                color: Theme.inputSurface; border.width: 1; border.color: Theme.hairline; clip: true
                Behavior on Layout.preferredHeight { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }
                ColumnLayout {
                    id: serverCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 7 }
                    spacing: 8
                    RowLayout {
                        Layout.fillWidth: true; Layout.leftMargin: 4; Layout.rightMargin: 4; spacing: 6
                        Text { text: "服务器"; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12; weight: Font.Medium } }
                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: serverUrlField.text.trim(); color: Theme.labelTertiary; font { family: Theme.fontMono; pixelSize: 11 } }
                        SpringButton { text: root.serverExpanded ? "收起" : "修改"; variant: "ghost"; fontSize: 11; implicitHeight: 22; horizontalPadding: 6; onClicked: root.serverExpanded = !root.serverExpanded }
                    }
                    FieldInput {
                        id: serverUrlField; visible: root.serverExpanded; Layout.preferredHeight: 34
                        placeholderText: "https://irisonic.novelver.xyz"; text: "https://irisonic.novelver.xyz"
                        font.family: Theme.fontMono; font.pixelSize: 12; onAccepted: usernameField.forceActiveFocus()
                    }
                }
            }

            FieldInput { id: usernameField; placeholderText: "用户名"; invalid: root.errorFlash; onTextEdited: root.errorFlash = false; onAccepted: passwordField.forceActiveFocus() }
            FieldInput { id: passwordField; placeholderText: "密码"; echoMode: TextInput.Password; invalid: root.errorFlash; onTextEdited: root.errorFlash = false; onAccepted: root.submitLogin() }

            Rectangle {
                visible: root.authError.length > 0 && !root.loginSuccessMorph
                Layout.fillWidth: true; Layout.preferredHeight: errText.implicitHeight + 14; radius: 9; color: Theme.dangerSoft; border.width: 1; border.color: Theme.danger
                Text { id: errText; anchors { fill: parent; margins: 7; leftMargin: 10; rightMargin: 10 } text: root.authError; color: Theme.danger; wrapMode: Text.Wrap; font { family: Theme.fontFamily; pixelSize: 12; weight: Font.Medium } }
            }

            Rectangle {
                Layout.fillWidth: true; Layout.topMargin: 4; Layout.preferredHeight: 40; radius: 11
                color: root.loginSuccessMorph ? Theme.success : (loginBtnArea.pressed ? Theme.accent : (loginBtnArea.containsMouse ? Theme.accentHover : Theme.accent))
                opacity: (root.authBusy || !root.hasCloud) && !root.loginSuccessMorph ? 0.72 : 1.0
                scale: root.loginSuccessMorph ? root.successScale : (loginBtnArea.pressed ? Motion.pressScaleButton : 1.0)
                Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }
                Behavior on scale { SpringAnimation { spring: Motion.springMicroK; damping: Motion.springMicroDamp; epsilon: Motion.springMicroEps } }

                RowLayout {
                    anchors.centerIn: parent; spacing: 7
                    SpringButton { visible: root.authBusy || root.loginSuccessMorph; enabled: false; opacity: 1.0; loading: root.authBusy && !root.loginSuccessMorph; iconName: root.loginSuccessMorph ? "check" : ""; iconSize: 16; iconColor: "#FFFFFF"; implicitWidth: 18; implicitHeight: 18; horizontalPadding: 0 }
                    Text { text: root.loginSuccessMorph ? "登录成功" : (root.authBusy ? "正在登录…" : "登录"); color: "#FFFFFF"; font { family: Theme.fontFamily; pixelSize: 14; weight: Font.DemiBold } }
                }
                MouseArea { id: loginBtnArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.submitLogin() }
            }
        }

        // 2. LOGGED-IN PROFILE & DEVICES VIEW
        ColumnLayout {
            id: profileCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: accountContent.inset }
            spacing: 13; opacity: root.showProfileView ? 1.0 : 0.0; visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }

            RowLayout {
                Layout.fillWidth: true; Layout.rightMargin: accountContent.titleRightMargin; spacing: 12
                Rectangle {
                    Layout.preferredWidth: 56; Layout.preferredHeight: 56
                    radius: width / 2
                    color: Theme.accentSoft
                    Text {
                        anchors.centerIn: parent
                        visible: avatarImage.status !== Image.Ready
                        text: String(root.user.nickname || root.user.username || "U").slice(0, 1).toUpperCase()
                        color: Theme.accent
                        font { family: Theme.fontFamily; pixelSize: Theme.sizeSection; weight: Font.Bold }
                    }
                    Image {
                        id: avatarImage
                        anchors.fill: parent
                        source: String(root.user.avatarUrl || "")
                        sourceSize: Qt.size(112, 112)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        visible: status === Image.Ready
                        layer.enabled: visible
                        layer.smooth: true
                        layer.effect: ShaderEffect {
                            property vector2d itemSize: Qt.vector2d(avatarImage.width, avatarImage.height)
                            property real cornerRadius: avatarImage.width / 2
                            fragmentShader: "qrc:/shaders/rounded_image.frag.qsb"
                        }
                    }
                    Rectangle {
                        anchors.fill: parent; radius: width / 2; color: "#88000000"; opacity: avatarHover.containsMouse ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: Motion.dur(Motion.durMicro) } }
                        SpringButton { anchors.centerIn: parent; enabled: false; opacity: 1.0; iconName: "upload"; iconSize: 16; iconColor: "#FFFFFF"; horizontalPadding: 0 }
                    }
                    MouseArea { id: avatarHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: avatarDialog.open() }
                    IrisonicToolTip {
                        visible: avatarHover.containsMouse
                        delay: 300
                        text: "点击更换头像"
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true; spacing: 3
                    RowLayout {
                        Layout.fillWidth: true; spacing: 6
                        Text { Layout.fillWidth: true; text: String(root.user.nickname || root.user.username || "Irisonic 用户"); color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: Theme.sizeSection; weight: Font.Bold } elide: Text.ElideRight }
                        Rectangle {
                            visible: String(root.user.role || "") === "admin"; implicitWidth: roleTxt.implicitWidth + 10; implicitHeight: 18; radius: 9; color: Theme.accentSoft
                            Text { id: roleTxt; anchors.centerIn: parent; text: "管理员"; color: Theme.accent; font { family: Theme.fontFamily; pixelSize: 10; weight: Font.DemiBold } }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 6
                        Text { Layout.fillWidth: true; Layout.maximumWidth: implicitWidth; text: "@" + String(root.user.username || ""); elide: Text.ElideRight; color: Theme.labelSecondary; font { family: Theme.fontMono; pixelSize: 12 } }
                        Rectangle { width: 7; height: 7; radius: 4; color: root.wsConnected ? Theme.success : Theme.labelTertiary }
                        Text { text: root.wsConnected ? "实时在线" : "离线"; color: root.wsConnected ? Theme.success : Theme.labelTertiary; font { family: Theme.fontFamily; pixelSize: 11; weight: Font.Medium } }
                    }
                }
            }

            // Sliding segmented tabs
            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: 34; radius: Theme.radiusControl
                color: Theme.inputSurface; border.width: 1; border.color: Theme.hairline
                Rectangle {
                    y: 3; height: parent.height - 6; width: (parent.width - 6) / 2; x: root.activeTab === 0 ? 3 : (3 + width); radius: 8
                    color: Theme.dark ? Theme.tertiarySurface : Theme.elevatedSurface; border.width: 1; border.color: Theme.cardBorder
                    Behavior on x { SpringAnimation { spring: Motion.springSnappyK; damping: Motion.springSnappyDamp; epsilon: 0.2 } }
                }
                RowLayout {
                    anchors.fill: parent; spacing: 0
                    Repeater {
                        model: ["个人资料", "已登录设备 (" + root.sessionList.length + ")"]
                        delegate: Item {
                            required property string modelData; required property int index
                            Layout.fillWidth: true; Layout.fillHeight: true
                            Text { anchors.centerIn: parent; text: modelData; color: root.activeTab === index ? Theme.labelPrimary : Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12; weight: root.activeTab === index ? Font.DemiBold : Font.Medium } }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.activeTab = index; if (index === 1 && root.hasCloud) cloudService.refreshSessions() } }
                        }
                    }
                }
            }

            // TAB 0: Profile, Sync & Password
            ColumnLayout {
                visible: root.activeTab === 0; Layout.fillWidth: true; spacing: 10

                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    FieldInput { id: nicknameField; placeholderText: "显示昵称"; Layout.preferredHeight: 36; onAccepted: if (root.hasCloud && text.trim().length > 0) cloudService.updateNickname(text.trim()) }
                    SpringButton {
                        text: "保存昵称"; variant: "pill"; fontSize: 12; implicitHeight: 36
                        enabled: root.hasCloud && nicknameField.text.trim().length > 0 && nicknameField.text.trim() !== String(root.user.nickname || "")
                        onClicked: cloudService.updateNickname(nicknameField.text.trim())
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 54; radius: Theme.radiusCard; color: Theme.secondarySurface; border.width: 1; border.color: Theme.hairline
                    RowLayout {
                        anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                        spacing: 10
                        Rectangle { width: 8; height: 8; radius: 4; color: root.syncStatus === "error" ? Theme.danger : (root.wsConnected ? Theme.success : Theme.warning) }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: root.syncStatus === "syncing" ? "正在同步云端资料库…" : (root.syncStatus === "error" ? "同步异常" : "云同步已启用"); color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 13; weight: Font.DemiBold } }
                            Text { text: "上次同步：" + root.formatSyncTime(root.lastSyncedAt); color: Theme.labelTertiary; font { family: Theme.fontFamily; pixelSize: 11 } }
                        }
                        Rectangle {
                            implicitWidth: syncBtnRow.implicitWidth + 22; implicitHeight: 30; radius: Theme.radiusPill
                            color: syncBtnArea.containsMouse ? Theme.pillHover : Theme.pillBg; border.width: 1; border.color: Theme.hairline; opacity: root.hasCloud ? 1.0 : 0.45
                            Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durMicro) } }
                            RowLayout {
                                id: syncBtnRow; anchors.centerIn: parent; spacing: 6
                                SpringButton {
                                    enabled: false; opacity: 1.0; iconName: "refresh"; iconSize: 13; iconColor: root.syncStatus === "syncing" ? Theme.accent : Theme.pillText; implicitWidth: 15; implicitHeight: 15; horizontalPadding: 0
                                    RotationAnimator on rotation { running: root.syncStatus === "syncing" && root.opened && Window.visibility !== Window.Minimized; from: 0; to: 360; duration: 950; loops: Animation.Infinite }
                                }
                                Text { text: root.syncStatus === "syncing" ? "同步中" : "立即同步"; color: Theme.pillText; font { family: Theme.fontFamily; pixelSize: 12; weight: Font.Medium } }
                            }
                            MouseArea { id: syncBtnArea; anchors.fill: parent; hoverEnabled: true; cursorShape: root.hasCloud && root.syncStatus !== "syncing" ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: if (root.hasCloud && root.syncStatus !== "syncing") cloudService.syncNow() }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: pwCol.implicitHeight + 16; radius: Theme.radiusCard; color: Theme.secondarySurface; border.width: 1; border.color: Theme.hairline; clip: true
                    Behavior on Layout.preferredHeight { NumberAnimation { duration: Motion.dur(Motion.durSnappy); easing.type: Motion.curveSnappy } }
                    ColumnLayout {
                        id: pwCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true; Layout.leftMargin: 4; Layout.rightMargin: 4
                            Text { Layout.fillWidth: true; text: "修改密码"; color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 13; weight: Font.Medium } }
                            SpringButton { text: root.pwSectionOpen ? "收起" : "展开"; iconName: root.pwSectionOpen ? "expand" : "collapse"; iconSize: 12; variant: "ghost"; fontSize: 12; implicitHeight: 26; onClicked: root.pwSectionOpen = !root.pwSectionOpen }
                        }
                        ColumnLayout {
                            visible: root.pwSectionOpen; Layout.fillWidth: true; spacing: 8
                            FieldInput { id: oldPwField; Layout.preferredHeight: 34; echoMode: TextInput.Password; placeholderText: "原密码" }
                            FieldInput { id: newPwField; Layout.preferredHeight: 34; echoMode: TextInput.Password; placeholderText: "新密码（至少 6 位）" }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                Text { Layout.fillWidth: true; text: "修改后踢下其他已登录设备"; color: Theme.labelSecondary; font { family: Theme.fontFamily; pixelSize: 12 } }
                                Rectangle {
                                    id: revokeToggle; property bool checked: true
                                    Layout.preferredWidth: 38; Layout.preferredHeight: 22; radius: 11
                                    color: checked ? Theme.accent : (Theme.dark ? "#38FFFFFF" : "#26000000")
                                    Behavior on color { ColorAnimation { duration: Motion.dur(Motion.durSnappy) } }
                                    Rectangle {
                                        width: 18; height: 18; radius: 9; anchors.verticalCenter: parent.verticalCenter
                                        x: revokeToggle.checked ? (parent.width - width - 2) : 2; color: "#FFFFFF"
                                        Behavior on x { SpringAnimation { spring: Motion.springSnappyK; damping: Motion.springSnappyDamp; epsilon: 0.1 } }
                                    }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: revokeToggle.checked = !revokeToggle.checked }
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                Text { visible: root.pwNotice.length > 0; Layout.fillWidth: true; text: root.pwNotice; color: root.pwNoticeOk ? Theme.success : Theme.danger; elide: Text.ElideRight; font { family: Theme.fontFamily; pixelSize: 12 } }
                                Item { visible: root.pwNotice.length === 0; Layout.fillWidth: true }
                                SpringButton { text: "更新密码"; variant: "primary"; fontSize: 12; implicitHeight: 30; enabled: root.hasCloud && oldPwField.text.length > 0 && newPwField.text.length >= 6; onClicked: cloudService.changePassword(oldPwField.text, newPwField.text, revokeToggle.checked) }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true; Layout.topMargin: 2
                    Item { Layout.fillWidth: true }
                    SpringButton { text: "退出登录"; iconName: "logout"; iconSize: 14; variant: "danger"; fontSize: 13; implicitHeight: 34; onClicked: if (root.hasCloud) cloudService.logout() }
                }
            }

            // TAB 1: Active Sessions / Devices
            ListView {
                visible: root.activeTab === 1; Layout.fillWidth: true; Layout.preferredHeight: Math.min(260, Math.max(72, count * 56))
                clip: true; spacing: 6; model: root.sessionList
                ScrollBar.vertical: IrisonicScrollBar { width: 4 }
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width; height: 50; radius: 10
                    color: Theme.secondarySurface; border.width: 1; border.color: modelData.isCurrent ? Theme.accentBorder : Theme.hairline
                    RowLayout {
                        anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                        spacing: 10
                        SpringButton { enabled: false; opacity: 1.0; iconName: root.platformIcon(modelData.platform); iconSize: 16; iconColor: modelData.isCurrent ? Theme.accent : Theme.labelSecondary; implicitWidth: 24; implicitHeight: 24; horizontalPadding: 0 }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 2
                            RowLayout {
                                spacing: 6
                                Text { text: String(modelData.deviceName || "未知设备"); color: Theme.labelPrimary; font { family: Theme.fontFamily; pixelSize: 13; weight: Font.Medium } elide: Text.ElideRight }
                                Rectangle {
                                    visible: Boolean(modelData.isCurrent); implicitWidth: curLbl.implicitWidth + 10; implicitHeight: 17; radius: 9; color: Theme.accentSoft
                                    Text { id: curLbl; anchors.centerIn: parent; text: "当前设备"; color: Theme.accent; font { family: Theme.fontFamily; pixelSize: 10; weight: Font.DemiBold } }
                                }
                            }
                            Text { text: String(modelData.platform || "desktop") + " · 最近活跃 " + root.formatSyncTime(modelData.lastActiveAt || modelData.createdAt); color: Theme.labelTertiary; font { family: Theme.fontFamily; pixelSize: 11 } }
                        }
                        SpringButton { visible: !Boolean(modelData.isCurrent); text: "踢下线"; variant: "danger"; fontSize: 11; implicitHeight: 26; horizontalPadding: 10; onClicked: if (root.hasCloud) cloudService.revokeSession(String(modelData.id || "")) }
                    }
                }
                Text { anchors.centerIn: parent; visible: root.sessionList.length === 0; text: "暂无设备记录"; color: Theme.labelTertiary; font { family: Theme.fontFamily; pixelSize: 13 } }
            }
        }

        SpringButton {
            id: closeButton
            anchors { top: parent.top; right: parent.right; margins: accountContent.inset }
            iconName: "close"; iconSize: 12; variant: "circle"
            implicitWidth: 32; implicitHeight: 32
            tooltipText: "关闭账号窗口"
            onClicked: root.close()
        }
    }
}
