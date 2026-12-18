import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.bluezqt as BluezQt

PlasmoidItem {
    id: root

    // ---- which buds -------------------------------------------------------

    // Bluetooth classes of Pixel Buds Pro and Pro 2 (fallback when SDP UUIDs
    // are not yet populated) and their Maestro RFCOMM control service UUID.
    readonly property var budsClasses: [0x240404, 0x244404]
    readonly property string maestroUuid: "25e97ff7-24ce-4c4c-8951-f764a708f7b5"

    function isBudsDevice(d) {
        const uuids = d.uuids
        if (uuids && uuids.length > 0)
            return uuids.some(u => String(u).toLowerCase() === maestroUuid)
        return budsClasses.indexOf(d.deviceClass) >= 0
    }

    readonly property string configuredAddress:
        Plasmoid.configuration.deviceAddress.trim().toUpperCase()
    readonly property bool addressValid:
        configuredAddress === "" || /^([0-9A-F]{2}:){5}[0-9A-F]{2}$/.test(configuredAddress)
    readonly property string pbpctrlCmd: Plasmoid.configuration.pbpctrlPath.trim() || "pbpctrl"

    // Follows BlueZ live: changes the moment the buds connect or disconnect.
    readonly property var budsDevice: {
        if (!addressValid) return null
        const list = BluezQt.Manager.connectedDevices
        for (let i = 0; i < list.length; i++) {
            const d = list[i]
            if (configuredAddress
                    ? d.address.toUpperCase() === configuredAddress
                    : isBudsDevice(d))
                return d
        }
        return null
    }
    readonly property string budsAddress: budsDevice ? budsDevice.address : ""
    readonly property string deviceName: budsDevice ? budsDevice.name : ""

    // ---- state ------------------------------------------------------------

    // "none" (nothing read yet), "ok", "error", "missing" (no pbpctrl)
    property string link: "none"
    property string errorText: ""
    property bool hasData: false
    property string anc: ""
    property string confirmedAnc: ""
    property int pendingSets: 0
    // problems that don't stop the battery read: a failed mode change, or a
    // mode that could not be read; shown under the noise control tiles
    property string setError: ""
    property string ancError: ""

    // level is -1 when unknown
    function emptyBatteries() {
        return {
            left: { level: -1, charging: false },
            right: { level: -1, charging: false },
            "case": { level: -1, charging: false }
        }
    }
    property var batteries: emptyBatteries()
    // "in case" / "out of case" / "" (unknown) per bud
    property var placement: ({ left: "", right: "" })
    property string audioCodec: ""

    readonly property string placementText: {
        const l = placement.left, r = placement.right
        if (l === "out of case" && r === "out of case") return i18n("Both out of case")
        if (l === "in case" && r === "in case") return i18n("Both in case")
        if (l === "out of case" && r === "in case") return i18n("Left out · Right in case")
        if (l === "in case" && r === "out of case") return i18n("Right out · Left in case")
        if (l) return l === "in case" ? i18n("Left in case") : i18n("Left out of case")
        if (r) return r === "in case" ? i18n("Right in case") : i18n("Right out of case")
        return ""
    }

    readonly property string statusSubtitle: {
        const parts = [i18n("Connected")]
        if (placementText) parts.push(placementText)
        else if (anc) parts.push(ancLabel(anc))
        if (audioCodec) parts.push(audioCodec)
        return parts.join(" · ")
    }

    readonly property string warningText: {
        if (link === "missing") return i18n("pbpctrl is not installed")
        if (link === "error") return errorText
        return setError || settingError || ancError
    }

    // Last case reading, kept because the case only reports while a bud is in
    // it. { level, time } or null.
    // Kept in a state file by the helper (not the applet config), so it
    // survives the widget being updated or re-added to the tray.
    property var lastCase: null
    property string savedMode: ""

    // ticks while the popup is open so "x min ago" stays current
    property double now: Date.now()
    Timer {
        interval: 30000
        running: root.present   // the tray tooltip shows the age too
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = Date.now()
    }

    function ageText(time) {
        const minutes = Math.floor(Math.max(now - time, 0) / 60000)
        if (minutes < 1) return ""   // too fresh to be worth a label
        if (minutes < 60) return i18np("%1 min ago", "%1 min ago", minutes)
        const hours = Math.floor(minutes / 60)
        if (hours < 24) return i18np("%1 h ago", "%1 h ago", hours)
        return i18np("%1 day ago", "%1 days ago", Math.floor(hours / 24))
    }

    readonly property bool present: budsAddress !== ""
    readonly property bool ready: present && hasData
    readonly property int budsLevel: {
        const l = batteries.left.level, r = batteries.right.level
        if (l < 0) return r
        if (r < 0) return l
        return Math.min(l, r)
    }

    readonly property var modeInfo: ({
        off: { label: i18n("Off"), fullLabel: i18n("Off"), icon: "noise-off" },
        aware: { label: i18n("Transparency"), fullLabel: i18n("Transparency"), icon: "noise-aware" },
        adaptive: { label: i18n("Adaptive"), fullLabel: i18n("Adaptive"), icon: "noise-adaptive" },
        active: { label: i18n("ANC"), fullLabel: i18n("Noise cancelling"), icon: "noise-on" }
    })

    // Left-to-right progression: Off, Transparency, Adaptive, ANC
    readonly property var ancModes: ["off", "aware", "adaptive", "active"]
        .filter(v => v !== "adaptive" || Plasmoid.configuration.includeAdaptive)
        .map(v => ({ value: v, label: modeInfo[v].label, fullLabel: modeInfo[v].fullLabel, icon: modeInfo[v].icon }))

    function ancLabel(value) {
        return modeInfo[value] ? modeInfo[value].fullLabel : value
    }

    readonly property string budModel: {
        const cfg = Plasmoid.configuration.budModel
        if (cfg === "pro" || cfg === "pro2" || cfg === "pro2-hazel") return cfg
        return /pro\s*2/i.test(deviceName) ? "pro2" : "pro"
    }

    function partImage(key) {
        const prefix = (budModel === "pro2-hazel" && key === "case") ? "pro2" : budModel
        return Qt.resolvedUrl("../icons/bud-" + prefix + "-" + key + ".png")
    }

    readonly property string helper:
        decodeURIComponent(Qt.resolvedUrl("../code/pbp.sh").toString().replace(/^file:\/\//, ""))

    // metadata.json names the widget "Audio: Pixel Buds" so the tray sorts it
    // between Audio Volume and Bluetooth; the popup shows the connected model name
    Plasmoid.title: present && deviceName ? deviceName : i18n("Pixel Buds")
    Plasmoid.icon: "audio-headphones-symbolic"
    // Shown whenever the buds are connected, including errors, so messages
    // such as "pbpctrl is not installed" are not hidden away.
    Plasmoid.status: present ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.PassiveStatus

    toolTipMainText: present && deviceName ? deviceName : i18n("Pixel Buds")
    toolTipSubText: {
        if (!present) return i18n("Not connected")
        if (link === "missing") return i18n("pbpctrl is not installed")
        if (!hasData) return link === "error" ? errorText : ""
        const parts = []
        const b = batteries
        if (b.left.level >= 0) parts.push(i18n("Left %1%", b.left.level))
        if (b.right.level >= 0) parts.push(i18n("Right %1%", b.right.level))
        if (b["case"].level >= 0) parts.push(i18n("Case %1%", b["case"].level))
        else if (lastCase) {
            const age = ageText(lastCase.time)
            parts.push(age ? i18n("Case %1% (%2)", lastCase.level, age) : i18n("Case %1%", lastCase.level))
        }
        if (anc) parts.push(ancLabel(anc))
        return parts.join(" · ")
    }

    function resetData() {
        batteries = emptyBatteries()
        placement = ({ left: "", right: "" })
        audioCodec = ""
        anc = ""
        confirmedAnc = ""
        savedMode = ""
        lastCase = null
        hasData = false
        settingValues = ({})
        lastSettingsRead = 0
        link = "none"
        errorText = ""
        setError = ""
        settingError = ""
        ancError = ""
    }

    property string activeAddress: ""

    function handleAddressChange() {
        if (budsAddress === activeAddress) return
        activeAddress = budsAddress
        quickRetries = 0
        settingsRetries = 0
        quickRetry.stop()
        settingsRetry.stop()
        clearStaleJobs()
        resetData()
        loadState()
        refresh()
    }

    onBudsAddressChanged: handleAddressChange()

    // Cover adding/re-adding the widget when BluezQt already has connected devices.
    Component.onCompleted: handleAddressChange()

    // settings are read once the buds answer (the first good status read),
    // so a slow connect doesn't leave the switches missing
    onHasDataChanged: if (hasData) readSettings()

    // the buds keep their mode in the case, so start from the last one seen
    function loadState() {
        if (budsAddress === "") return
        const address = budsAddress
        run(["state-get", pbpctrlCmd, address], (out) => {
            if (address !== budsAddress) return
            let m
            if ((m = out.match(/^mode (off|active|aware|adaptive)$/m))) {
                savedMode = m[1]
                if (confirmedAnc === "") confirmedAnc = m[1]
                if (anc === "") anc = m[1]
            }
            if (!lastCase && (m = out.match(/^case (\d+) (\d+)$/m)))
                lastCase = { level: Math.min(parseInt(m[1]), 100), time: Number(m[2]) }
        })
    }

    function saveState(key, values) {
        if (budsAddress !== "")
            run(["state-set", pbpctrlCmd, budsAddress, key].concat(values), null)
    }

    function rememberMode(mode) {
        if (mode !== "" && mode !== savedMode) {
            savedMode = mode
            saveState("mode", [mode])
        }
    }

    // Right after connecting the buds often don't answer yet; until the
    // first good read, try again every few seconds instead of every minute.
    property int quickRetries: 0
    readonly property int maxQuickRetries: 10

    function retrySoon() {
        if (hasData || quickRetries >= maxQuickRetries) return false
        quickRetries++
        quickRetry.restart()
        return true
    }

    Timer {
        id: quickRetry
        interval: 3000
        onTriggered: root.refresh()
    }

    // ---- running the helper -------------------------------------------

    property int runCounter: 0
    property var queue: []
    property var current: null   // { source, callback }
    readonly property bool busy: current !== null

    function shq(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'"
    }

    // One command at a time: the buds take a single control connection.
    // options: { priority, coalesceKey, onDrop }
    function run(args, callback, options) {
        const opts = options || ({})
        const job = {
            args: args,
            address: args.length > 2 ? args[2] : "",
            callback: callback,
            priority: Boolean(opts.priority),
            coalesceKey: opts.coalesceKey || "",
            onDrop: opts.onDrop || null
        }
        if (job.coalesceKey) {
            for (let i = queue.length - 1; i >= 0; i--) {
                if (queue[i].coalesceKey === job.coalesceKey && queue[i].address === job.address) {
                    const dropped = queue.splice(i, 1)[0]
                    if (dropped.onDrop) dropped.onDrop()
                }
            }
        }
        if (job.priority) {
            // Place user writes ahead of queued background reads, preserving
            // FIFO order among priority writes themselves.
            let idx = 0
            while (idx < queue.length && queue[idx].priority) idx++
            queue.splice(idx, 0, job)
        } else {
            queue.push(job)
        }
        if (!current) next()
    }

    function clearStaleJobs() {
        const kept = []
        for (let i = 0; i < queue.length; i++) {
            const job = queue[i]
            if (job.address === "" || job.address === budsAddress) {
                kept.push(job)
            } else if (job.onDrop) {
                job.onDrop()
            }
        }
        queue = kept
    }

    function next() {
        if (queue.length === 0) { current = null; return }
        const job = queue.shift()
        const source = "sh " + [helper].concat(job.args).map(shq).join(" ") + " # " + (++runCounter)
        current = { source: source, callback: job.callback }
        watchdog.restart()
        executable.connectSource(source)
    }

    function finish(output) {
        const job = current
        watchdog.stop()
        executable.disconnectSource(job.source)
        current = null
        if (job.callback) job.callback(output)
        // the callback may already have started the next job through run()
        if (!current) next()
    }

    P5Support.DataSource {
        id: executable
        engine: "executable"
        onNewData: (source, data) => {
            if (!root.current || source !== root.current.source) {
                disconnectSource(source)   // late answer after the watchdog
                return
            }
            let out = data["stdout"] || ""
            if (!out.trim() && data["exit code"] !== 0) {
                const err = (data["stderr"] || "").trim().split("\n").pop()
                out = "error " + (err || i18n("no answer from the helper (exit code %1)", data["exit code"]))
            }
            root.finish(out)
        }
    }

    // The helper limits each step itself; this only catches a stuck shell.
    Timer {
        id: watchdog
        interval: 60000   // above the helper's worst case (lock wait + reads)
        onTriggered: if (root.current) root.finish("error " + i18n("command timed out"))
    }

    // ---- status and noise control ---------------------------------------

    property bool statusQueued: false

    function refresh() {
        // budsAddress, not "present": bindings that depend on it may not have
        // updated yet when this runs from onBudsAddressChanged
        if (budsAddress === "" || statusQueued) return
        statusQueued = true
        const address = budsAddress
        run(["status", pbpctrlCmd, address], (out) => parseStatus(out, address), {
            onDrop: () => { statusQueued = false }
        })
    }

    function parseStatus(out, address) {
        statusQueued = false
        // an answer about buds that are gone, or about another pair
        if (address !== budsAddress) {
            refresh()
            return
        }
        const b = emptyBatteries()
        const place = { left: "", right: "" }
        let sawBattery = false, err = "", newAnc = "", newAncError = ""
        let newCodec = ""
        for (const raw of out.split("\n")) {
            const line = raw.trim()
            let m
            if (line === "disconnected") {
                // BlueZ may still be finishing the connection; if the buds
                // really left, budsDevice goes away and the retry does nothing
                if (!retrySoon() && !hasData) {
                    link = "error"
                    errorText = i18n("Bluetooth reports the buds as not connected")
                }
                return
            } else if ((m = line.match(/^error (.*)$/))) {
                err = m[1]
            } else if ((m = line.match(/^(case|left bud|right bud):\s+(?:(\d+)% \((.*)\)|unknown)$/))) {
                const key = m[1] === "case" ? "case" : m[1].split(" ")[0]
                if (m[2] !== undefined)
                    b[key] = { level: Math.min(parseInt(m[2]), 100), charging: m[3] === "charging" }
                sawBattery = true
            } else if ((m = line.match(/^place (left|right) bud:\s+(in case|out of case)$/))) {
                place[m[1]] = m[2]
            } else if ((m = line.match(/^codec:\s+(.*)$/))) {
                newCodec = m[1]
            } else if ((m = line.match(/^anc: (off|active|aware|adaptive)$/))) {
                newAnc = m[1]
            } else if ((m = line.match(/^anc: (.*)$/))) {
                newAncError = i18n("unknown mode \"%1\"", m[1])
            } else if ((m = line.match(/^anc-error (.*)$/))) {
                newAncError = m[1]
            }
        }
        if (!sawBattery) {
            if (err !== "pbpctrl not found" && retrySoon()) return
            // keep the last good values; just say what went wrong
            link = err === "pbpctrl not found" ? "missing" : "error"
            errorText = err || i18n("unexpected answer from pbpctrl")
            return
        }
        batteries = b
        placement = place
        audioCodec = newCodec
        if (b["case"].level >= 0) {
            lastCase = { level: b["case"].level, time: Date.now() }
            saveState("case", [String(lastCase.level), String(lastCase.time)])
        }
        hasData = true
        link = "ok"
        errorText = ""
        // a status read before a mode change finished would undo the click
        if (pendingSets === 0) {
            if (newAnc) {
                anc = newAnc
                confirmedAnc = newAnc
                rememberMode(newAnc)
            }
            ancError = newAnc ? "" : i18n("Could not read noise control: %1",
                                         newAncError || i18n("no answer"))
        }
    }

    function setAnc(value) {
        if (!ready || value === anc) return
        anc = value
        pendingSets++
        const address = budsAddress
        run(["set-anc", pbpctrlCmd, address, value], (out) => {
            pendingSets--
            if (address !== budsAddress) return
            if (/^ok$/m.test(out)) {
                setError = ""
                ancError = ""
                confirmedAnc = value
                rememberMode(value)
            } else {
                const m = out.match(/^error (.*)$/m)
                setError = i18n("Could not change noise control: %1",
                                m ? m[1] : i18n("the buds are not connected"))
                setErrorClear.restart()
                if (anc === value) anc = confirmedAnc   // the read below confirms
            }
            // only re-read on error to confirm what the buds actually applied
            if (pendingSets === 0 && setError !== "") refresh()
        }, {
            priority: true,
            coalesceKey: "set-anc",
            onDrop: () => { pendingSets-- }
        })
    }

    Timer {
        id: setErrorClear
        interval: 20000
        onTriggered: root.setError = ""
    }

    // ---- on/off settings ------------------------------------------------

    readonly property var settingRows: [
        { key: "ohd", icon: "setting-ohd", label: i18n("In-ear detection"),
          help: i18n("Pause playback when you take a bud out") },
        { key: "speech-detection", icon: "setting-speech", label: i18n("Conversation detection"),
          help: i18n("Switch to Transparency while you talk") },
        { key: "multipoint", icon: "setting-multipoint", label: i18n("Multipoint"),
          help: i18n("Stay connected to two devices at once") }
    ]
    // key -> true/false; undefined while unknown (row hidden)
    property var settingValues: ({})
    property int pendingSettingSets: 0
    property string settingError: ""

    Timer {
        id: settingErrorClear
        interval: 20000
        onTriggered: root.settingError = ""
    }
    property bool settingsQueued: false
    property double lastSettingsRead: 0

    // read less often than battery: on connect and when the popup opens
    function readSettings() {
        if (budsAddress === "" || settingsQueued) return
        settingsQueued = true
        const address = budsAddress
        run(["settings", pbpctrlCmd, address], (out) => {
            settingsQueued = false
            if (address !== budsAddress) { readSettings(); return }
            if (pendingSettingSets > 0) return
            // only overwrite what was read; a failed or missing answer keeps
            // the last known value instead of hiding the switch
            const values = Object.assign({}, settingValues)
            for (const line of out.split("\n")) {
                const m = line.trim().match(/^setting (ohd|speech-detection|multipoint) (true|false)$/)
                if (m) values[m[1]] = m[2] === "true"
            }
            settingValues = values
            if (Object.keys(values).length > 0) {
                lastSettingsRead = Date.now()
            } else if (settingsRetries < maxQuickRetries) {
                // nothing known yet (the buds didn't answer): try again soon
                settingsRetries++
                settingsRetry.restart()
            }
        }, {
            onDrop: () => { settingsQueued = false }
        })
    }

    property int settingsRetries: 0
    Timer {
        id: settingsRetry
        interval: 3000
        onTriggered: root.readSettings()
    }

    function setSetting(key, value) {
        if (!ready || settingValues[key] === value) return
        const previous = settingValues[key]
        const optimistic = Object.assign({}, settingValues)
        optimistic[key] = value
        settingValues = optimistic
        pendingSettingSets++
        const address = budsAddress
        run(["set-setting", pbpctrlCmd, address, key, value ? "true" : "false"], (out) => {
            pendingSettingSets--
            if (address !== budsAddress) return
            if (/^ok$/m.test(out)) {
                settingError = ""
            } else {
                const m = out.match(/^error (.*)$/m)
                settingError = i18n("Could not change the setting: %1", m ? m[1] : i18n("the buds are not connected"))
                settingErrorClear.restart()
                const reverted = Object.assign({}, settingValues)
                reverted[key] = previous
                settingValues = reverted
            }
            // the buds may still have applied it (e.g. after a timeout): ask
            if (pendingSettingSets === 0 && settingError !== "") readSettings()
        }, {
            priority: true,
            onDrop: () => { pendingSettingSets-- }
        })
    }

    function cycleAnc() {
        if (!ready || !anc) return
        const values = ancModes.map(m => m.value)
        // a mode missing from the list (Adaptive turned off) starts over
        setAnc(values[(values.indexOf(anc) + 1) % values.length])
    }

    Timer {
        interval: Math.min(Math.max(Plasmoid.configuration.refreshSeconds, 15), 3600) * 1000
        running: root.present
        repeat: true
        onTriggered: root.refresh()
    }

    Connections {
        target: Plasmoid.configuration
        function onPbpctrlPathChanged() { root.refresh(); root.readSettings() }
    }

    onExpandedChanged: if (root.expanded) {
        root.refresh()
        if (Date.now() - root.lastSettingsRead > 60000) root.readSettings()
    }

    // ---- panel icon -----------------------------------------------------

    readonly property bool budsLow: ready && budsLevel >= 0 && budsLevel <= Plasmoid.configuration.lowLevel

    compactRepresentation: MouseArea {
        id: compact
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        onClicked: (mouse) => {
            if (mouse.button === Qt.MiddleButton) root.cycleAnc()
            else root.expanded = !root.expanded
        }

        // Shows the current noise control mode, like the phone's quick
        // settings; plain headphones until the mode is known.
        Kirigami.Icon {
            id: trayIcon
            readonly property var mode: root.present ? root.modeInfo[root.anc] : undefined
            anchors.fill: parent
            source: mode ? Qt.resolvedUrl("../icons/" + mode.icon + ".svg") : Plasmoid.icon
            isMask: mode !== undefined
            color: Kirigami.Theme.textColor
            opacity: root.present ? 1 : 0.5
        }

        // Small dot in the corner, only when a bud is low.
        Rectangle {
            visible: Plasmoid.configuration.lowBatteryDot && root.budsLow
            anchors.right: trayIcon.right
            anchors.bottom: trayIcon.bottom
            width: Math.max(Math.round(trayIcon.width * 0.3), 5)
            height: width
            radius: width / 2
            color: Kirigami.Theme.negativeTextColor
        }
    }

    // ---- popup ----------------------------------------------------------

    // Native Plasma sizes: normal text, standard spacing and icon sizes.
    readonly property int gap: Kirigami.Units.smallSpacing * 2
    readonly property int ringSize: Math.round(Kirigami.Units.gridUnit * 4.8)

    function tileColor(base, alpha) {
        return Qt.rgba(base.r, base.g, base.b, alpha)
    }

    function ringColor(level) {
        if (level <= Plasmoid.configuration.lowLevel) return Kirigami.Theme.negativeTextColor
        if (level <= 30) return Kirigami.Theme.neutralTextColor
        return Kirigami.Theme.positiveTextColor
    }

    fullRepresentation: PlasmaExtras.Representation {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 18
        Layout.preferredWidth: Kirigami.Units.gridUnit * 20
        Layout.minimumHeight: root.ready ? contentColumn.implicitHeight + root.gap * 2 : Kirigami.Units.gridUnit * 12
        Layout.preferredHeight: Layout.minimumHeight
        collapseMarginsHint: true

        Kirigami.Action {
            id: retryAction
            icon.name: "view-refresh-symbolic"
            text: i18n("Retry")
            enabled: !root.busy
            onTriggered: root.refresh()
        }

        PlasmaExtras.PlaceholderMessage {
            anchors.centerIn: parent
            width: parent.width - Kirigami.Units.gridUnit * 2
            visible: !root.ready
            helpfulAction: root.present && root.link === "error" ? retryAction : null
            iconName: {
                if (!root.present) return "network-bluetooth-inactive-symbolic"
                if (root.link === "missing" || root.link === "error") return "dialog-warning-symbolic"
                return "audio-headphones-symbolic"
            }
            text: {
                if (!root.present) return i18n("Pixel Buds not connected")
                if (root.link === "missing") return i18n("pbpctrl is not installed")
                if (root.link === "error") return i18n("Could not read the buds")
                return i18n("Reading the buds…")
            }
            explanation: {
                if (!root.present)
                    return root.addressValid ? ""
                        : i18n("The device address in the widget settings is not valid.")
                if (root.link === "missing")
                    return i18n("Install it with cargo install pbpctrl --git https://github.com/qzed/pbpctrl/ or set its path in the widget settings.")
                if (root.link === "error") return root.errorText
                return ""
            }
        }

        ColumnLayout {
            id: contentColumn
            anchors.fill: parent
            anchors.margins: root.gap
            spacing: Kirigami.Units.smallSpacing * 1.5
            visible: root.ready

            // Status subtitle line
            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                Rectangle {
                    width: 8
                    height: 8
                    radius: 4
                    color: Kirigami.Theme.positiveTextColor
                    Layout.alignment: Qt.AlignVCenter
                }

                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    font: Kirigami.Theme.smallFont
                    opacity: 0.72
                    elide: Text.ElideRight
                    text: root.statusSubtitle
                }
            }

            // Battery rings: left bud, right bud, case
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.smallSpacing / 2
                spacing: root.gap

                Repeater {
                    model: [
                        { key: "left", label: i18n("Left") },
                        { key: "right", label: i18n("Right") },
                        { key: "case", label: i18n("Case") }
                    ]
                    delegate: Item {
                        id: card
                        required property var modelData
                        readonly property var live: root.batteries[modelData.key]
                        // the case falls back to its last reading, shown dimmed
                        readonly property bool stale: live.level < 0 && modelData.key === "case" && root.lastCase !== null
                        readonly property var bat: stale ? { level: root.lastCase.level, charging: false } : live
                        readonly property bool known: bat.level >= 0

                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: cardColumn.implicitHeight

                        HoverHandler { id: cardHover }
                        PlasmaComponents3.ToolTip {
                            visible: cardHover.hovered && card.modelData.key === "case" && card.live.level < 0
                            text: card.stale && root.ageText(root.lastCase.time)
                                ? i18n("Last reading, %1. The case only reports while a bud is inside it.", root.ageText(root.lastCase.time))
                                : card.stale
                                ? i18n("Last reading. The case only reports while a bud is inside it.")
                                : i18n("The case only reports while a bud is inside it.")
                        }

                        ColumnLayout {
                            id: cardColumn
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width
                            spacing: Kirigami.Units.smallSpacing

                            // Circular battery ring with product illustration inside
                            Item {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: root.ringSize
                                Layout.preferredHeight: root.ringSize

                                Canvas {
                                    id: ringCanvas
                                    anchors.fill: parent
                                    antialiasing: true

                                    readonly property int level: card.bat.level
                                    readonly property bool known: card.known
                                    readonly property bool stale: card.stale
                                    readonly property color trackCol: root.tileColor(Kirigami.Theme.textColor, 0.16)
                                    readonly property color arcCol: root.ringColor(level)

                                    onLevelChanged: requestPaint()
                                    onKnownChanged: requestPaint()
                                    onStaleChanged: requestPaint()
                                    onTrackColChanged: requestPaint()
                                    onArcColChanged: requestPaint()
                                    onWidthChanged: requestPaint()
                                    onHeightChanged: requestPaint()

                                    onPaint: {
                                        const ctx = getContext("2d")
                                        ctx.reset()
                                        const cx = width / 2
                                        const cy = height / 2
                                        const lineW = 4.5
                                        const r = Math.min(cx, cy) - lineW / 2 - 1
                                        if (r <= 0) return

                                        // Background track circle
                                        ctx.beginPath()
                                        ctx.arc(cx, cy, r, 0, Math.PI * 2, false)
                                        ctx.lineWidth = lineW
                                        ctx.strokeStyle = trackCol
                                        ctx.stroke()

                                        // Progress arc
                                        if (known && level > 0) {
                                            const start = -Math.PI / 2
                                            const end = start + (Math.min(level, 100) / 100) * Math.PI * 2
                                            ctx.beginPath()
                                            ctx.arc(cx, cy, r, start, end, false)
                                            ctx.lineWidth = lineW
                                            ctx.lineCap = "round"
                                            ctx.strokeStyle = arcCol
                                            ctx.globalAlpha = stale ? 0.5 : 1.0
                                            ctx.stroke()
                                        }
                                    }
                                }

                                Image {
                                    anchors.centerIn: parent
                                    width: Math.round(root.ringSize * 0.72)
                                    height: width
                                    source: root.partImage(card.modelData.key)
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: true
                                    opacity: card.stale ? 0.5 : card.known ? 1 : 0.35
                                }
                            }

                            // Percentage + optional charging bolt
                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 3

                                PlasmaComponents3.Label {
                                    font.bold: true
                                    font.pointSize: Kirigami.Theme.defaultFont.pointSize + 2
                                    text: card.known ? i18n("%1%", card.bat.level) : "–"
                                    color: card.known && card.bat.level <= Plasmoid.configuration.lowLevel
                                        ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
                                    opacity: card.stale ? 0.55 : card.known ? 1 : 0.4
                                }

                                Kirigami.Icon {
                                    visible: card.bat.charging
                                    Layout.preferredWidth: Math.round(Kirigami.Units.iconSizes.small * 0.85)
                                    Layout.preferredHeight: Layout.preferredWidth
                                    source: Qt.resolvedUrl("../icons/charging-bolt.svg")
                                    isMask: true
                                    color: Kirigami.Theme.positiveTextColor
                                }
                            }

                            PlasmaComponents3.Label {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.topMargin: -Kirigami.Units.smallSpacing
                                font: Kirigami.Theme.smallFont
                                text: card.modelData.label
                                opacity: 0.7
                            }
                        }
                    }
                }
            }

            Item {
                Layout.fillHeight: true
                Layout.minimumHeight: 0
                Layout.preferredHeight: 0
                Layout.maximumHeight: Kirigami.Units.smallSpacing * 2
            }

            // Noise Control heading + single horizontal row of tiles
            PlasmaComponents3.Label {
                Layout.fillWidth: true
                text: i18n("Noise Control")
                font.bold: true
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                Repeater {
                    model: root.ancModes
                    delegate: PlasmaComponents3.ToolButton {
                        id: ancTile
                        required property var modelData
                        implicitWidth: 0
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: 0
                        Layout.preferredHeight: tileColumn.implicitHeight + root.gap * 2.1
                        padding: Kirigami.Units.smallSpacing / 2
                        text: modelData.fullLabel
                        // not checkable: the highlight follows the buds' real state
                        checked: root.anc === modelData.value
                        onClicked: root.setAnc(modelData.value)

                        PlasmaComponents3.ToolTip {
                            visible: ancTile.hovered && (tileLabel.truncated || ancTile.modelData.label !== ancTile.modelData.fullLabel)
                            text: ancTile.modelData.fullLabel
                            delay: Kirigami.Units.toolTipDelay
                        }

                        // each mode is its own tile; the current one uses the accent colour
                        background: Rectangle {
                            radius: Kirigami.Units.smallSpacing * 1.5
                            color: root.tileColor(ancTile.checked ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor,
                                                  ancTile.checked ? 0.22
                                                  : ancTile.down ? 0.16
                                                  : ancTile.hovered ? 0.11 : 0.06)
                            border.width: ancTile.checked || ancTile.visualFocus ? 1.5 : 0
                            border.color: Kirigami.Theme.highlightColor
                        }

                        // icon and label kept together in the middle of the tile
                        contentItem: Item {
                            implicitHeight: tileColumn.implicitHeight
                            ColumnLayout {
                                id: tileColumn
                                anchors.centerIn: parent
                                width: parent.width - Kirigami.Units.smallSpacing
                                spacing: Kirigami.Units.smallSpacing
                                Kirigami.Icon {
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                                    source: Qt.resolvedUrl("../icons/" + modelData.icon + ".svg")
                                    isMask: true
                                    color: ancTile.checked ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
                                }
                                PlasmaComponents3.Label {
                                    id: tileLabel
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    font.bold: ancTile.checked
                                    elide: Text.ElideRight
                                    text: modelData.label
                                }
                            }
                        }
                    }
                }
            }

            Item {
                visible: settingsSection.visible
                Layout.fillHeight: true
                Layout.minimumHeight: 0
                Layout.preferredHeight: 0
                Layout.maximumHeight: Kirigami.Units.smallSpacing * 2
            }

            // On/off settings, in Plasma's own switch style
            ColumnLayout {
                id: settingsSection
                Layout.fillWidth: true
                spacing: 0
                visible: root.settingRows.some(r => root.settingValues[r.key] !== undefined)

                Kirigami.Separator {
                    Layout.fillWidth: true
                    Layout.bottomMargin: Kirigami.Units.smallSpacing / 2
                }

                Repeater {
                    model: root.settingRows
                    delegate: PlasmaComponents3.SwitchDelegate {
                        id: settingRow
                        required property var modelData
                        readonly property var value: root.settingValues[modelData.key]
                        Layout.fillWidth: true
                        visible: value !== undefined
                        text: modelData.label
                        checked: value === true
                        onToggled: {
                            root.setSetting(modelData.key, checked)
                            // a click overrides "checked"; put the binding back
                            checked = Qt.binding(() => settingRow.value === true)
                        }
                        contentItem: RowLayout {
                            spacing: Kirigami.Units.largeSpacing
                            Kirigami.Icon {
                                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                                Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                                source: Qt.resolvedUrl("../icons/" + settingRow.modelData.icon + ".svg")
                                isMask: true
                                color: Kirigami.Theme.textColor
                                opacity: 0.85
                            }
                            PlasmaComponents3.Label {
                                Layout.fillWidth: true
                                text: settingRow.text
                                elide: Text.ElideRight
                            }
                        }
                        PlasmaComponents3.ToolTip {
                            text: settingRow.modelData.help
                            visible: settingRow.hovered
                            delay: Kirigami.Units.toolTipDelay
                        }
                    }
                }
            }

            // Errors after the first good read keep the last values on screen.
            RowLayout {
                Layout.fillWidth: true
                visible: root.warningText !== ""
                spacing: Kirigami.Units.smallSpacing
                Kirigami.Icon {
                    source: "dialog-warning-symbolic"
                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                }
                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    text: root.warningText
                    wrapMode: Text.WordWrap
                    font: Kirigami.Theme.smallFont
                }
            }
        }
    }
}
