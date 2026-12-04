import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    // "disconnected", "connected", "error", "missing" (pbpctrl not installed)
    property string link: "disconnected"
    property string errorText: ""
    property string address: ""
    property string deviceName: ""
    property string anc: ""
    property bool busy: false
    property bool loaded: false

    // level is -1 when unknown
    property var batteries: ({
        left: { level: -1, charging: false },
        right: { level: -1, charging: false },
        "case": { level: -1, charging: false }
    })

    readonly property bool connected: link === "connected"
    readonly property int budsLevel: {
        const l = batteries.left.level, r = batteries.right.level
        if (l < 0) return r
        if (r < 0) return l
        return Math.min(l, r)
    }

    readonly property var ancModes: {
        const modes = [
            { value: "off", label: i18n("Off"), icon: "audio-volume-high" },
            { value: "aware", label: i18n("Transparency"), icon: "view-visible" },
            { value: "active", label: i18n("Noise cancelling"), icon: "audio-volume-muted" }
        ]
        if (Plasmoid.configuration.includeAdaptive)
            modes.push({ value: "adaptive", label: i18n("Adaptive"), icon: "auto-transition" })
        return modes
    }

    function ancLabel(value) {
        for (const m of ancModes)
            if (m.value === value) return m.label
        return value
    }

    readonly property string helper: {
        const url = Qt.resolvedUrl("../code/pbp.sh").toString()
        return url.replace(/^file:\/\//, "")
    }

    Plasmoid.icon: "audio-headphones"
    Plasmoid.status: connected ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.PassiveStatus

    toolTipMainText: connected ? deviceName : i18n("Pixel Buds")
    toolTipSubText: {
        if (link === "missing") return i18n("pbpctrl is not installed")
        if (link === "error") return errorText
        if (!connected) return i18n("Not connected")
        const parts = []
        const b = batteries
        if (b.left.level >= 0) parts.push(i18n("Left %1%", b.left.level))
        if (b.right.level >= 0) parts.push(i18n("Right %1%", b.right.level))
        if (b["case"].level >= 0) parts.push(i18n("Case %1%", b["case"].level))
        if (anc) parts.push(ancLabel(anc))
        return parts.join(" · ")
    }

    // ---- running the helper -------------------------------------------

    property int runCounter: 0
    property var callbacks: ({})
    property var queue: []

    function shq(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'"
    }

    // The buds take one control connection at a time, so commands are queued.
    function run(args, callback) {
        queue.push({ args: args, callback: callback })
        if (!busy) next()
    }

    function next() {
        if (queue.length === 0) { busy = false; return }
        busy = true
        const job = queue.shift()
        const cmd = "sh " + [helper].concat(job.args).map(shq).join(" ") + " # " + (++runCounter)
        callbacks[cmd] = job.callback
        executable.connectSource(cmd)
    }

    P5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            const cb = root.callbacks[source]
            delete root.callbacks[source]
            disconnectSource(source)
            if (cb) cb(data["stdout"] || "")
            root.next()
        }
    }

    property bool statusQueued: false

    function refresh() {
        if (statusQueued) return
        statusQueued = true
        run(["status", Plasmoid.configuration.pbpctrlPath, Plasmoid.configuration.deviceAddress], parseStatus)
    }

    function parseStatus(out) {
        statusQueued = false
        const b = {
            left: { level: -1, charging: false },
            right: { level: -1, charging: false },
            "case": { level: -1, charging: false }
        }
        let newState = "connected", newAnc = ""
        for (const raw of out.split("\n")) {
            const line = raw.trim()
            let m
            if (line === "disconnected") {
                newState = "disconnected"
            } else if ((m = line.match(/^error (.*)$/))) {
                newState = m[1] === "pbpctrl not found" ? "missing" : "error"
                errorText = m[1]
            } else if ((m = line.match(/^device (\S+) (.*)$/))) {
                address = m[1]
                deviceName = m[2]
            } else if ((m = line.match(/^(case|left bud|right bud):\s+(\d+)% \((.*)\)$/))) {
                const key = m[1] === "case" ? "case" : m[1].split(" ")[0]
                b[key] = { level: parseInt(m[2]), charging: m[3] === "charging" }
            } else if ((m = line.match(/^anc: (\w+)/))) {
                newAnc = m[1]
            }
        }
        batteries = b
        link = newState
        if (newAnc) anc = newAnc
        loaded = true
    }

    function setAnc(value) {
        if (!connected || value === anc) return
        anc = value
        run(["set-anc", Plasmoid.configuration.pbpctrlPath, address, value], (out) => {
            if (out.startsWith("error ")) errorText = out.slice(6).trim()
        })
        refresh()
    }

    function cycleAnc() {
        if (!connected) return
        const values = ancModes.map(m => m.value)
        const i = values.indexOf(anc)
        setAnc(values[(i + 1) % values.length])
    }

    // While disconnected only bluetoothctl runs, so checking often is cheap.
    Timer {
        interval: (root.connected ? Plasmoid.configuration.refreshSeconds : 10) * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    onExpandedChanged: if (root.expanded) root.refresh()

    // ---- panel icon -----------------------------------------------------

    compactRepresentation: MouseArea {
        id: compact
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        hoverEnabled: true
        onClicked: (mouse) => {
            if (mouse.button === Qt.MiddleButton) root.cycleAnc()
            else root.expanded = !root.expanded
        }

        Kirigami.Icon {
            anchors.fill: parent
            source: Plasmoid.icon
            active: compact.containsMouse
            opacity: root.connected ? 1 : 0.5
        }

        Rectangle {
            visible: Plasmoid.configuration.showPercentage && root.connected && root.budsLevel >= 0
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: Math.max(height, badgeLabel.implicitWidth + Kirigami.Units.smallSpacing)
            height: Math.round(parent.height * 0.45)
            radius: height / 2
            color: root.budsLevel <= 15 ? Kirigami.Theme.negativeBackgroundColor : Kirigami.Theme.backgroundColor
            border.color: Kirigami.Theme.textColor
            border.width: 1
            opacity: 0.9

            PlasmaComponents3.Label {
                id: badgeLabel
                anchors.centerIn: parent
                text: root.budsLevel
                font.pixelSize: Math.max(parent.height * 0.75, 6)
                color: Kirigami.Theme.textColor
            }
        }
    }

    // ---- popup ----------------------------------------------------------

    fullRepresentation: PlasmaExtras.Representation {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 16
        Layout.preferredWidth: Kirigami.Units.gridUnit * 18
        Layout.minimumHeight: Kirigami.Units.gridUnit * 12
        collapseMarginsHint: true

        header: PlasmaExtras.PlasmoidHeading {
            RowLayout {
                anchors.fill: parent
                Kirigami.Heading {
                    Layout.fillWidth: true
                    level: 3
                    text: root.connected ? root.deviceName : i18n("Pixel Buds")
                    elide: Text.ElideRight
                }
                PlasmaComponents3.BusyIndicator {
                    visible: root.busy
                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                }
                PlasmaComponents3.ToolButton {
                    icon.name: "view-refresh"
                    onClicked: root.refresh()
                    PlasmaComponents3.ToolTip { text: i18n("Refresh") }
                }
            }
        }

        PlasmaExtras.PlaceholderMessage {
            anchors.centerIn: parent
            width: parent.width - Kirigami.Units.gridUnit * 2
            visible: !root.connected
            iconName: root.link === "disconnected" ? "network-bluetooth-inactive" : "dialog-warning"
            text: {
                if (!root.loaded) return i18n("Checking…")
                if (root.link === "missing") return i18n("pbpctrl is not installed")
                if (root.link === "error") return i18n("Could not read the buds")
                return i18n("Pixel Buds not connected")
            }
            explanation: {
                if (root.link === "missing")
                    return i18n("Install it with cargo install pbpctrl --git https://github.com/qzed/pbpctrl/ or set its path in the widget settings.")
                if (root.link === "error") return root.errorText
                return ""
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing
            visible: root.connected

            GridLayout {
                Layout.fillWidth: true
                columns: 3
                columnSpacing: Kirigami.Units.largeSpacing
                rowSpacing: Kirigami.Units.smallSpacing

                Repeater {
                    model: [
                        { key: "left", label: i18n("Left") },
                        { key: "right", label: i18n("Right") },
                        { key: "case", label: i18n("Case") }
                    ]
                    delegate: Item {
                        required property var modelData
                        readonly property var bat: root.batteries[modelData.key]
                        Layout.columnSpan: 3
                        Layout.fillWidth: true
                        implicitHeight: row.implicitHeight

                        RowLayout {
                            id: row
                            anchors.fill: parent
                            spacing: Kirigami.Units.largeSpacing
                            PlasmaComponents3.Label {
                                text: modelData.label
                                Layout.preferredWidth: Kirigami.Units.gridUnit * 3
                            }
                            PlasmaComponents3.ProgressBar {
                                Layout.fillWidth: true
                                from: 0
                                to: 100
                                value: Math.max(bat.level, 0)
                                enabled: bat.level >= 0
                            }
                            Kirigami.Icon {
                                source: "battery-charging"
                                visible: bat.charging
                                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                Layout.preferredHeight: Kirigami.Units.iconSizes.small
                            }
                            PlasmaComponents3.Label {
                                text: bat.level >= 0 ? i18n("%1%", bat.level) : "–"
                                horizontalAlignment: Text.AlignRight
                                Layout.preferredWidth: Kirigami.Units.gridUnit * 2.5
                                opacity: bat.level >= 0 ? 1 : 0.6
                            }
                        }
                    }
                }
            }

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                visible: root.batteries["case"].level < 0
                text: i18n("The case only reports while a bud is inside it.")
                wrapMode: Text.WordWrap
                font: Kirigami.Theme.smallFont
                opacity: 0.7
            }

            Kirigami.Separator { Layout.fillWidth: true }

            Kirigami.Heading {
                level: 5
                text: i18n("Noise control")
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Repeater {
                    model: root.ancModes
                    delegate: PlasmaComponents3.RadioDelegate {
                        id: ancDelegate
                        required property var modelData
                        Layout.fillWidth: true
                        text: modelData.label
                        icon.name: modelData.icon
                        checked: root.anc === modelData.value
                        onToggled: {
                            root.setAnc(modelData.value)
                            // a click overrides "checked"; put the binding back
                            ancDelegate.checked = Qt.binding(() => root.anc === ancDelegate.modelData.value)
                        }
                    }
                }
            }

            Item { Layout.fillHeight: true }
        }
    }
}
