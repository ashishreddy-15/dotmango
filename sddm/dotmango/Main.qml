import QtQuick
import QtQuick.Controls.Basic

Rectangle {
    id: root
    color: "#111111"
    readonly property color accent: "#6c7f91"
    property bool pending: false

    FontLoader { id: maple; source: "MapleMono-NF-Regular.ttf" }
    readonly property string family: maple.status === FontLoader.Ready ? maple.name : "monospace"

    function login() {
        if (!pending && username.text.length && session.currentIndex >= 0) {
            pending = true
            status.text = ""
            sddm.login(username.text, password.text, session.currentIndex)
        }
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            root.pending = false
            password.clear()
            password.forceActiveFocus()
            status.text = qsTr("Sign-in failed. Try again.")
        }
    }

    property date now: new Date()
    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: root.now = new Date()
    }

    component Field: TextField {
        width: parent.width
        font.family: root.family
        font.pixelSize: 16
        color: "#d0d3d6"
        placeholderTextColor: "#adb0b3"
        selectionColor: root.accent
        leftPadding: 12
        height: 44
        background: Rectangle {
            color: "#141414"
            radius: 4
            border.color: parent.activeFocus ? root.accent : "#373737"
        }
    }

    Column {
        id: form
        anchors.centerIn: parent
        width: Math.min(320, root.width - 32)
        spacing: 10
        enabled: !root.pending

        Column {
            width: parent.width
            bottomPadding: 12
            Label {
                text: Qt.formatTime(root.now, "HH:mm")
                font.family: root.family
                font.pixelSize: 48
                color: "#d0d3d6"
            }
            Label {
                text: root.now.toLocaleDateString(Qt.locale(), "dddd, d MMMM")
                font.family: root.family
                font.pixelSize: 14
                color: "#adb0b3"
            }
        }
        Field {
            id: username
            text: userModel.lastUser
            placeholderText: qsTr("Username")
            Accessible.name: placeholderText
            onAccepted: password.forceActiveFocus()
        }
        Field {
            id: password
            placeholderText: qsTr("Password")
            Accessible.name: placeholderText
            echoMode: TextInput.Password
            onAccepted: root.login()
        }
        ComboBox {
            id: session
            width: parent.width
            height: 40
            model: sessionModel
            textRole: "name"
            currentIndex: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0
            Accessible.name: qsTr("Desktop session")
            font.family: root.family
            palette.button: "#262626"
            palette.buttonText: "#adb0b3"
            palette.window: "#141414"
            palette.text: "#d0d3d6"
            palette.windowText: "#adb0b3"
            palette.highlight: root.accent
        }
        Button {
            width: parent.width
            height: 44
            text: qsTr("Log in")
            font.family: root.family
            palette.button: root.accent
            palette.buttonText: "#111111"
            onClicked: root.login()
        }
    }

    Label {
        id: status
        anchors.top: form.bottom
        anchors.topMargin: 12
        anchors.horizontalCenter: form.horizontalCenter
        font.family: root.family
        color: "#a67a7e"
    }
    Component.onCompleted: (username.text.length ? password : username).forceActiveFocus()
}
