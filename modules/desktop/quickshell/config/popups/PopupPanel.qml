import QtQuick
import "../Palette.js" as Palette
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import "../components"

Rectangle {
	id: root

	property string moduleId: ""
    property real heightLimit: 670
    readonly property real preferredHeight: contentColumn.implicitHeight + chromeHeight
	property var telemetry
	property var clockTime: new Date()
	property var worldClock
    property var audioMeter
	property var batteryHistory: null
	property string inspectorSlot: ""
	property var activeWindow: null
	property var inspectorData: root.telemetry && root.telemetry.snapshot.inspectors
		? root.telemetry.snapshot.inspectors[root.inspectorSlot]
		: null
	property string pendingPowerAction: ""
    property string powerMessage: ""
    function executePower(action) {
        if (powerProcess.running) return
        const systemctl = Quickshell.env("QS_SYSTEMCTL") || "systemctl"
        if (action === "shutdown") powerProcess.command = [systemctl, "poweroff"]
        else if (action === "reboot") powerProcess.command = [systemctl, "reboot"]
        else if (action === "uefi" && telemetry && telemetry.snapshot.uefiSetupSupported) powerProcess.command = [systemctl, "reboot", "--firmware-setup"]
        else return
        powerMessage = "Requesting " + action + "…"
        powerProcess.running = true
    }
    Process {
        id: powerProcess
        stderr: StdioCollector { id: powerError }
        onExited: (code, status) => {
            root.powerMessage = code === 0 ? "Power request sent." : "Power request failed (" + code + "): " + (powerError.text.trim() || "Check session permissions and systemd status.")
        }
    }
	property string clockPage: "calendar"
	property string networkSelection: ""
    readonly property var audioOutputs: Pipewire.nodes.values.filter(n => n && !n.isStream && n.isSink && n.audio && n.ready)
    readonly property var audioInputs: Pipewire.nodes.values.filter(n => n && !n.isStream && !n.isSink && n.audio && n.ready)
    property string selectedGpuId: ""
    readonly property var gpuDevices: telemetry ? telemetry.snapshot.gpus || [] : []
    function gpuKey(gpu) { return gpu.id || gpu.vendor + ":" + gpu.name }
    readonly property int selectedGpu: Math.max(0, gpuDevices.findIndex(g => gpuKey(g) === selectedGpuId))
    readonly property string activeGpuId: gpuDevices.length ? gpuKey(gpuDevices[selectedGpu]) : ""
    function gpuHistory() {
        return telemetry.series("gpu").map(sample => {
            const gpu = sample.devices.find(g => gpuKey(g) === activeGpuId)
            return { time: sample.time, usage: gpu ? gpu.usage : null, temperature: gpu ? gpu.temperatureC : null, vram: gpu ? gpu.vramUsedBytes : null, gtt: gpu ? gpu.gttUsedBytes : null }
        })
    }
    property string cpuSelection: "all"
    property int selectedCpu: -1
    property int selectedCore: -1
    property int selectedPackage: -1
    function cpuHistory() {
        if (cpuSelection === "all") return telemetry.series("cpu")
        return telemetry.series("cpu").map(sample => {
            const cores = sample.cores || []
            if (cpuSelection === "core") {
                const core = cores.find(c => c.coreId === selectedCore && c.packageId === selectedPackage)
                return { time: sample.time, value: core && core.threads.every(t => Number.isFinite(t.usage)) ? core.threads.reduce((sum, t) => sum + t.usage, 0) : null }
            }
            for (const core of cores) {
                const thread = core.threads.find(t => t.cpuId === selectedCpu)
                if (thread) return { time: sample.time, value: thread.usage }
            }
            return { time: sample.time, value: null }
        })
    }
    function coreLoad(threads) {
        if (!threads || !threads.length || !threads.every(t => Number.isFinite(t.usage))) return null
        return threads.reduce((sum, thread) => sum + thread.usage, 0)
    }
    function compactCoverage(count, total) {
        if (count === null || count === undefined || !total || count <= 0) return "Unavailable"
        return count + "/" + total + (count >= total ? " · complete" : " · partial")
    }

    function cpuGraphMaximum() {
        if (cpuSelection !== "core") return 100
        const core = (telemetry.snapshot.cpu.cores || []).find(c => c.coreId === selectedCore && c.packageId === selectedPackage)
        return core ? Math.max(100, core.threads.length * 100) : 100
    }

    function networkRate(key) {
        const devices = telemetry && telemetry.snapshot ? (telemetry.snapshot.networks || []) : []
        if (!networkSelection) {
            if (!devices.length) return null
            let total = 0
            for (const device of devices) {
                const value = device[key]
                if (value === null || value === undefined || !Number.isFinite(Number(value))) return null
                total += Number(value)
            }
            return total
        }
        const device = devices.find(item => item.name === networkSelection)
        if (!device || device[key] === null || device[key] === undefined || !Number.isFinite(Number(device[key]))) return null
        return Number(device[key])
    }

	function networkHistory() {
		if (!networkSelection) return telemetry.series("network")
		return telemetry.series("network").map(sample => {
			const entry = (sample.interfaces || []).find(item => item.name === networkSelection)
			return { time: sample.time, rx: entry ? entry.rxBytesPerSecond : null, tx: entry ? entry.txBytesPerSecond : null }
		})
	}

	// Never preserve an armed power action after closing or switching panels.
    onModuleIdChanged: {
        toolbarPicker.expanded = false
        inspectorPage = 0
        rangeSeconds = 60
        pendingPowerAction = ""
        powerMessage = ""
        resetScroll()
    }

	// Resolve theme colors once in the root context. Repeater delegates can
	// otherwise lose access to imported singleton names in nested contexts.
	readonly property color paletteWhite: Palette.white
	readonly property color paletteBlack: Palette.black
	readonly property color paletteGray: Palette.gray
	readonly property color paletteDarkGray: Palette.darkGray
	readonly property color paletteGreen: Palette.green
	readonly property color paletteViolet: Palette.violet
	readonly property color paletteBlue: Palette.blue
	readonly property color paletteLightViolet: Palette.lightViolet

	color: root.paletteWhite
	border.width: 1
	border.color: root.paletteBlack
	radius: 0

    readonly property string inspectorAppId: activeWindow && activeWindow.handle && activeWindow.handle.appId ? String(activeWindow.handle.appId) : activeWindow && activeWindow.lastIpcObject ? String(activeWindow.lastIpcObject.class || activeWindow.lastIpcObject.initialClass || "") : ""
    readonly property var inspectorEntry: {
        if (!inspectorAppId) return null
        const direct = DesktopEntries.byId(inspectorAppId) || DesktopEntries.byId(inspectorAppId + ".desktop")
        if (direct) return direct
        const matches = DesktopEntries.applications.values.filter(e => e.startupClass && e.startupClass.toLowerCase() === inspectorAppId.toLowerCase())
        return matches.length === 1 ? matches[0] : null
    }
    readonly property string inspectorIcon: inspectorEntry && inspectorEntry.icon ? Quickshell.iconPath(inspectorEntry.icon, true) : ""
    function workspaceLabel() {
        const w = activeWindow && activeWindow.lastIpcObject ? activeWindow.lastIpcObject.workspace : null
        if (!w) return "N/A"
        if (typeof w !== "object") return String(w)
        return String(w.name || w.id || "N/A")
    }
    function advancedWindowFields() {
        const data = activeWindow && activeWindow.lastIpcObject
        if (!data) return []
        const fields = [
            ["VISIBLE", "visible"], ["ACCEPTS INPUT", "acceptsInput"], ["FULLSCREEN CLIENT", "fullscreenClient"],
            ["FULLSCREEN HANDLER", "fullscreenHandler"], ["PIN FULLSCREENED", "pinFullscreened"],
            ["ALLOWED OVER FULLSCREEN", "allowedOverFullscreen"], ["GROUPED WINDOWS", "grouped"],
            ["TAGS", "tags"], ["SWALLOWING", "swallowing"], ["FOCUS HISTORY ID", "focusHistoryID"],
            ["IDLE INHIBITED", "inhibitingIdle"], ["XDG TAG", "xdgTag"], ["XDG DESCRIPTION", "xdgDescription"],
            ["CONTENT TYPE", "contentType"], ["TEARING HINT", "tearingHint"], ["STABLE ID", "stableId"]
        ]
        return fields.filter(f => data[f[1]] !== undefined && data[f[1]] !== null).map(f => ({ label: f[0], value: windowField(f[1]) }))
    }
    function windowField(key) {
        const data = activeWindow && activeWindow.lastIpcObject
        if (!data || data[key] === undefined || data[key] === null) return "N/A"
        const value = data[key]
        if (typeof value === "object") return JSON.stringify(value)
        return String(value)
    }
    function coverage(count, total) {
        if (!total || !count) return "Unavailable"
        return (count === total ? "Available" : "Partial") + " · " + count + "/" + total + " tracked processes"
    }

	function fmtBytes(value, decimals) {
		if (value === null || value === undefined) return "N/A"
		const bytes = Number(value)
		if (!Number.isFinite(bytes)) return "N/A"
		return (bytes / 1073741824).toFixed(decimals === undefined ? 2 : decimals) + " GiB"
	}

    function fmtSmallBytes(value) {
        if (value === null || value === undefined || !Number.isFinite(Number(value))) return "N/A"
        const n = Number(value)
        if (n !== 0 && Math.abs(n) < 1048576) return (n / 1024).toFixed(2) + " KiB"
        if (n !== 0 && Math.abs(n) < 10737418.24) return (n / 1048576).toFixed(2) + " MiB"
        return fmtBytes(n)
    }

	function fmtRate(value) {
		if (value === null || value === undefined) return "N/A"
		const rate = Number(value)
		if (!Number.isFinite(rate)) return "N/A"
		return (rate / 1048576).toFixed(2) + " MiB/s"
	}

	function fmtMhz(value) {
		const mhz = Number(value)
		if (!Number.isFinite(mhz) || mhz <= 0) return "N/A"
		return (mhz / 1000).toFixed(2) + " GHz"
	}

	function fmtNumber(value, suffix) {
		if (value === null || value === undefined) return "N/A"
		const number = Number(value)
		return Number.isFinite(number) ? number.toFixed(1) + (suffix || "") : "N/A"
	}

    readonly property bool charts: ["cpu", "gpu", "ram", "disk", "network", "battery"].includes(moduleId)
    readonly property bool tabs: moduleId === "clock" || (moduleId === "window" && !!activeWindow)
    readonly property int chromeHeight: toolbar.height + 28
    property int inspectorPage: 0
    property int rangeSeconds: 60
    signal rangeRequested(int seconds)
    function resetScroll() {
        if (scroll.contentItem) scroll.contentItem.contentY = 0
    }
    onInspectorPageChanged: resetScroll()
    onClockPageChanged: resetScroll()

    // Keep navigation and graph controls reachable while scrolling.
    Rectangle {
        id: toolbar
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: 1 }
        visible: root.charts || root.tabs
        height: visible ? 40 : 0
        color: Palette.lightGray

        Row {
            visible: root.tabs
            anchors { left: parent.left; right: parent.right; margins: 10; verticalCenter: parent.verticalCenter }
            spacing: 5
            Repeater {
                id: tabButtons
                model: root.moduleId === "clock" ? ["CALENDAR", "WORLD CLOCK"] : ["WINDOW", "RESOURCES", "PROCESSES"]
                ActionButton {
                    required property int index
                    required property string modelData
                    width: (parent.width + parent.spacing) / tabButtons.count - parent.spacing
                    height: 28
                    label: modelData
                    readonly property bool current: root.moduleId === "clock"
                        ? root.clockPage === (index === 0 ? "calendar" : "world")
                        : root.inspectorPage === index
                    backgroundColor: current ? Palette.lightViolet : Palette.white
                    onClicked: {
                        if (root.moduleId === "clock") root.clockPage = index === 0 ? "calendar" : "world"
                        else root.inspectorPage = index
                    }
                }
            }
        }

        Item {
            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
            visible: root.charts
            Row {
                id: ranges
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 4
                Repeater {
                    model: [60, 300, 900, 3600]
                    ActionButton {
                        required property int modelData
                        width: toolbar.width < 480 ? 39 : 48
                        height: 26
                        label: modelData === 3600 ? "1h" : modelData / 60 + "m"
                        backgroundColor: root.rangeSeconds === modelData ? Palette.lightViolet : Palette.white
                        onClicked: {
                            root.rangeSeconds = modelData
                            root.rangeRequested(modelData)
                        }
                    }
                }
            }
            Item {
                anchors { left: parent.left; right: ranges.left; rightMargin: 12; top: parent.top; bottom: parent.bottom }
                readonly property bool device: root.moduleId === "gpu" || root.moduleId === "network"
                readonly property bool filtered: root.moduleId === "cpu" && root.cpuSelection !== "all"
                DevicePicker {
                    id: toolbarPicker
                    width: parent.width
                    anchors.verticalCenter: parent.verticalCenter
                    overlayHost: root
                    visible: parent.device
                    readonly property bool gpu: root.moduleId === "gpu"
                    model: !visible ? [] : gpu ? root.gpuDevices.map(g => g.name || "Unknown GPU")
                        : ["ALL INTERFACES"].concat((root.telemetry.snapshot.networks || []).map(item => item.name))
                    currentIndex: gpu ? root.selectedGpu : Math.max(0, model.indexOf(root.networkSelection))
                    onActivated: index => {
                        if (gpu) {
                            if (root.gpuDevices[index]) root.selectedGpuId = root.gpuKey(root.gpuDevices[index])
                        } else root.networkSelection = index === 0 ? "" : model[index]
                    }
                }
                ActionButton {
                    visible: parent.filtered
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(parent.width, implicitWidth)
                    height: 26
                    label: (root.cpuSelection === "core" ? "CORE " + root.selectedCore : "CPU " + root.selectedCpu) + " · SHOW ALL"
                    onClicked: root.cpuSelection = "all"
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width; elide: Text.ElideRight
                    visible: !parent.device && !parent.filtered
                    text: ({cpu: "Processor", ram: "Memory", disk: "Storage", battery: "Battery"})[root.moduleId] || ""
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 14; font.weight: Font.Bold
                    color: Palette.black
                }
            }
        }
    }

    ScrollView {
        id: scroll
        anchors { top: toolbar.bottom; bottom: parent.bottom; left: parent.left; right: parent.right
            topMargin: 12; bottomMargin: 14; leftMargin: 16; rightMargin: 8 }
        clip: true
        contentWidth: availableWidth
        ScrollBar.vertical.policy: ScrollBar.AsNeeded

        Column {
            id: contentColumn
            width: Math.max(1, scroll.availableWidth - 8)
            spacing: 12

            Text {
                visible: (root.charts || root.moduleId === "window") && !!root.telemetry && root.telemetry.status !== "ready"
                text: "TELEMETRY · " + (root.telemetry ? root.telemetry.status.toUpperCase() : "OFFLINE")
                color: Palette.midViolet
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
            }

            Loader {
                width: parent.width
                active: root.moduleId === "cpu"
                visible: active
                sourceComponent: Column {
                    width: parent.width
                    spacing: 8
                    Grid {
                        width: parent.width
                        columns: width >= 480 ? 4 : 2
                        columnSpacing: 12; rowSpacing: 8
                        Repeater {
                            model: [
                                {label: "CPU LOAD", value: root.fmtNumber(root.telemetry.snapshot.cpu.usage, "%")},
                                {label: "AVG. FREQUENCY", value: root.fmtMhz(root.telemetry.snapshot.cpu.frequencyMhz)},
                                {label: "TEMPERATURE", value: root.fmtNumber(root.telemetry.snapshot.cpu.temperatureC, " °C")},
                                {label: "ONLINE THREADS", value: String(root.telemetry.snapshot.cpu.onlineCpus)}
                            ]
                            Column {
                                required property var modelData
                                width: (parent.width + parent.columnSpacing) / parent.columns - parent.columnSpacing
                                spacing: 2
                                Text { text: modelData.label; color: Palette.indigo; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11 }
                                Text { text: modelData.value; color: Palette.black; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 19; font.weight: Font.DemiBold }
                            }
                        }
                    }
                    HistoryGraph { controller: root; height: 116; width: parent.width; points: root.cpuHistory(); series: [{ key: "value", color: root.paletteViolet, label: root.cpuSelection === "core" ? "Core sum" : "CPU" }]; unit: "%"; minimum: 0; maximum: root.cpuGraphMaximum() }
                    Grid {
                        width: parent.width
                        columns: width >= 540 ? 2 : 1
                        columnSpacing: 18; rowSpacing: 8
                        Column {
                            width: (parent.width - (parent.columns - 1) * parent.columnSpacing) / parent.columns
                            spacing: 5
                            SectionHeader { text: "CPU FREQUENCY · GHz" }
                            HistoryGraph { controller: root; height: 114; width: parent.width; points: root.telemetry.series("cpu").map(p => ({time: p.time, value: p.frequency === null || p.frequency === undefined ? null : p.frequency / 1000})); series: [{ key: "value", color: root.paletteBlue, label: "Frequency" }]; unit: "GHz"; autoRange: true }
                        }
                        Column {
                            width: (parent.width - (parent.columns - 1) * parent.columnSpacing) / parent.columns
                            spacing: 5
                            SectionHeader { text: "CPU TEMPERATURE · °C" }
                            HistoryGraph { controller: root; height: 114; width: parent.width; points: root.telemetry.series("cpu").map(p => ({time: p.time, value: p.temperature})); series: [{ key: "value", color: root.paletteGreen, label: "Temperature" }]; unit: "°C"; autoRange: true }
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: 12
                        ValueRow { width: (parent.width - 2 * parent.spacing) / 3; label: "LOAD 1"; value: fmtNumber(root.telemetry.snapshot.cpu.load1, "") }
                        ValueRow { width: (parent.width - 2 * parent.spacing) / 3; label: "LOAD 5"; value: fmtNumber(root.telemetry.snapshot.cpu.load5, "") }
                        ValueRow { width: (parent.width - 2 * parent.spacing) / 3; label: "LOAD 15"; value: fmtNumber(root.telemetry.snapshot.cpu.load15, "") }
                    }
                    SectionHeader { text: "PHYSICAL CORES / LOGICAL THREADS" }
                    Text { width: parent.width; wrapMode: Text.Wrap; text: root.telemetry.snapshot.cpu.cores && root.telemetry.snapshot.cpu.cores.length ? "Select a core or thread to isolate its load on the graph." : "Core topology unavailable."; color: Palette.indigo; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11 }
                    Grid {
                        id: coreGrid
                        width: parent.width
                        columns: width >= 620 && (root.telemetry.snapshot.cpu.cores || []).every(c => c.threads.length <= 2) ? 2 : 1
                        columnSpacing: 16; rowSpacing: 6
                        Repeater {
                            id: cpuCoreRepeater
                            model: (root.telemetry.snapshot.cpu.cores || []).length
                            delegate: Row {
                                id: coreRow
                                readonly property alias threadRepeater: cpuThreadRepeater
                                required property int index
                                readonly property var modelData: (root.telemetry.snapshot.cpu.cores || [])[index] || ({packageId:0, coreId:0, threads:[]})
                                width: (coreGrid.width - (coreGrid.columns - 1) * coreGrid.columnSpacing) / coreGrid.columns; height: 46; spacing: 6
                                ActionButton {
                                    id: coreButton
                                    width: Math.min(148, parent.width * 0.43)
                                    height: parent.height
                                    label: "P" + modelData.packageId + " C" + modelData.coreId + "  " + (root.coreLoad(modelData.threads) === null ? "N/A" : root.coreLoad(modelData.threads).toFixed(0) + "/" + (modelData.threads.length * 100) + "%")
                                    backgroundColor: root.cpuSelection === "core" && root.selectedCore === modelData.coreId && root.selectedPackage === modelData.packageId ? root.paletteLightViolet : root.paletteWhite
                                    onClicked: { root.selectedCore = modelData.coreId; root.selectedPackage = modelData.packageId; root.cpuSelection = "core" }
                                }
                                Row {
                                    id: threadRow
                                    property int threadCount: Math.max(1, modelData.threads.length)
                                    width: Math.max(0, parent.width - coreButton.width - parent.spacing)
                                    spacing: 6
                                    Repeater {
                                        id: cpuThreadRepeater
                                        model: (coreRow.modelData.threads || []).length
                                        delegate: CpuLoadTile {
                                            required property int index
                                            readonly property var modelData: (coreRow.modelData.threads || [])[index] || ({cpuId:0, usage:null})
                                            width: Math.max(1, (threadRow.width - threadRow.spacing * (threadRow.threadCount - 1)) / threadRow.threadCount)
                                            cpuId: modelData.cpuId
                                            usage: modelData.usage
                                            selected: root.cpuSelection === "thread" && root.selectedCpu === modelData.cpuId
                                            onActivated: { root.selectedCpu = modelData.cpuId; root.cpuSelection = "thread" }
                                        }
                                    }
                                }
                            }
                        }
                    }

                }
			}

            Loader {
                width: parent.width
                active: root.moduleId === "gpu"
                visible: active
                sourceComponent: Column {
                    width: parent.width
                    spacing: 8
                    id: gpuSection
                    readonly property var samples: root.gpuHistory()
                    Text { visible: !(root.telemetry.snapshot.gpus && root.telemetry.snapshot.gpus.length); width: parent.width; text: "No supported graphics device detected."; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; color: root.paletteDarkGray }
                    SectionHeader { text: "GPU UTILIZATION · %" }
                    HistoryGraph { controller: root; width: parent.width; points: gpuSection.samples; series: [{key: "usage", color: root.paletteViolet, label: "GPU"}]; unit: "%"; minimum: 0; maximum: 100 }
                    Grid {
                        width: parent.width
                        columns: width >= 540 ? 2 : 1
                        columnSpacing: 18; rowSpacing: 8
                        Column {
                            width: (parent.width - (parent.columns - 1) * parent.columnSpacing) / parent.columns
                            spacing: 5
                            SectionHeader { text: "GPU MEMORY · GiB" }
                            HistoryGraph { controller: root; height: 114; width: parent.width; points: gpuSection.samples.map(p => ({time: p.time, vram: p.vram === null || p.vram === undefined ? null : p.vram / 1073741824, gtt: p.gtt === null || p.gtt === undefined ? null : p.gtt / 1073741824})); series: [{key: "vram", color: root.paletteBlue, label: "VRAM"}].concat(root.gpuDevices[root.selectedGpu]?.vendor === "nvidia" ? [] : [{key: "gtt", color: root.paletteGreen, label: "GTT"}]); unit: "GiB"; minimum: 0; maximum: 1; autoRange: true }
                        }
                        Column {
                            width: (parent.width - (parent.columns - 1) * parent.columnSpacing) / parent.columns
                            spacing: 5
                            SectionHeader { text: "GPU TEMPERATURE · °C" }
                            HistoryGraph { controller: root; height: 114; width: parent.width; points: gpuSection.samples; series: [{key: "temperature", color: root.paletteGreen, label: "Temperature"}]; unit: "°C"; autoRange: true }
                        }
                    }

                    Repeater {
                        model: root.telemetry.snapshot.gpus || []
                        delegate: Column {
                            required property int index
                            required property var modelData
                            visible: index === root.selectedGpu
                            width: parent.width
                            spacing: 5
                            MetricGrid {
                                metrics: [
                                    {label: "GPU LOAD", value: fmtNumber(modelData.usage, "%")},
                                    {label: "TEMPERATURE", value: fmtNumber(modelData.temperatureC, " °C")},
                                    {label: "CORE CLOCK", value: fmtMhz(modelData.frequencyMhz)},
                                    {label: "MEMORY CLOCK", value: fmtMhz(modelData.memoryFrequencyMhz)},
                                    {label: "CONTROLLER LOAD", value: fmtNumber(modelData.memoryUsage, "%")},
                                    {label: "POWER", value: fmtNumber(modelData.powerW, " W")}
                                ]
                            }
                            ValueRow { label: modelData.vendor === "amd" ? "VRAM / FRAMEBUFFER" : "DEDICATED VRAM"; value: fmtBytes(modelData.vramUsedBytes) + " / " + fmtBytes(modelData.vramTotalBytes) }
                            ValueRow { visible: modelData.vendor !== "nvidia"; label: "GTT"; value: fmtBytes(modelData.gttUsedBytes) + " / " + fmtBytes(modelData.gttTotalBytes) }
                            Text { text: "Source: " + modelData.source; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; color: root.paletteDarkGray }
                            Rectangle { width: parent.width; height: 1; color: root.paletteGray }
                        }
                    }
                    Text {
                        visible: !!root.telemetry.snapshot.gpuStatus
                        text: root.telemetry.snapshot.gpuStatus || "No supported GPU telemetry provider found."
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 11
                        color: root.paletteDarkGray
                        width: parent.width
                        wrapMode: Text.Wrap
                    }
                }
			}

            Loader {
                width: parent.width
                active: root.moduleId === "ram"
                visible: active
                sourceComponent: Column {
                    width: parent.width
                    spacing: 8

                    Row {
                        width: parent.width
                        spacing: 16
                        Text { text: fmtBytes(root.telemetry.snapshot.memory.usedBytes) + " / " + fmtBytes(root.telemetry.snapshot.memory.totalBytes); font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 20; color: root.paletteBlack }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: root.telemetry.snapshot.memory.totalBytes ? (100 * root.telemetry.snapshot.memory.usedBytes / root.telemetry.snapshot.memory.totalBytes).toFixed(1) + "% USED" : ""; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; color: Palette.midViolet }
                    }
                    HistoryGraph { controller: root; width: parent.width; points: root.telemetry.series("memory"); series: [
                        { key: "used", color: root.paletteViolet, label: "Used" },
                        { key: "cached", color: root.paletteBlue, label: "Cached" },
                        { key: "available", color: root.paletteGreen, label: "Available" }
                    ]; valueDivisor: 1073741824; unit: "GiB"; minimum: 0; maximum: Math.max(1, root.telemetry.snapshot.memory.totalBytes) }
                    MetricGrid { metrics: [
                        {label:"USED", value:fmtBytes(root.telemetry.snapshot.memory.usedBytes)},
                        {label:"AVAILABLE", value:fmtBytes(root.telemetry.snapshot.memory.availableBytes)},
                        {label:"CACHED (APPROX.)", value:fmtBytes(root.telemetry.snapshot.memory.cachedBytes)},
                        {label:"FREE", value:fmtBytes(root.telemetry.snapshot.memory.freeBytes)},
                        {label:"BUFFERS", value:fmtBytes(root.telemetry.snapshot.memory.buffersBytes)},
                        {label:"RECLAIMABLE", value:fmtBytes(root.telemetry.snapshot.memory.reclaimableBytes)},
                        {label:"SLAB", value:fmtBytes(root.telemetry.snapshot.memory.slabBytes)},
                        {label:"SHARED MEMORY", value:fmtBytes(root.telemetry.snapshot.memory.shmemBytes)},
                        {label:"PSI SOME · 10s", value:fmtNumber(root.telemetry.snapshot.memory.psiSomeAvg10, "%")}
                    ] }
                    Rectangle { width: parent.width; height: 1; color: root.paletteGray }
                    SectionHeader { text: "SWAP" }
                    ValueRow { label: "SWAP USED / TOTAL"; value: fmtBytes(root.telemetry.snapshot.memory.swapUsedBytes) + " / " + fmtBytes(root.telemetry.snapshot.memory.swapTotalBytes) }
                    ValueRow { label: "SWAP IN / OUT"; value: root.telemetry.snapshot.memory.swapIoAvailable ? fmtRate(root.telemetry.snapshot.memory.swapInBytesPerSecond) + " / " + fmtRate(root.telemetry.snapshot.memory.swapOutBytesPerSecond) : "N/A" }
                    ValueRow { label: "SWAP IN / OUT TOTAL"; value: root.telemetry.snapshot.memory.swapIoAvailable ? fmtBytes(root.telemetry.snapshot.memory.swapInBytes) + " / " + fmtBytes(root.telemetry.snapshot.memory.swapOutBytes) : "N/A" }
                    Rectangle { width: parent.width; height: 1; color: root.paletteGray }
                    SectionHeader { text: "ZRAM" }
                    Text { visible: !(root.telemetry.snapshot.memory.zramCount > 0); text: "No zram devices detected."; font.pixelSize: 10; color: root.paletteDarkGray }
                    MetricGrid {
                        visible: root.telemetry.snapshot.memory.zramCount > 0
                        metrics: [
                            {label:"ZRAM DEVICES", value:String(root.telemetry.snapshot.memory.zramCount)},
                            {label:"ZRAM CAPACITY", value:fmtBytes(root.telemetry.snapshot.memory.zramSizeBytes)},
                            {label:"ORIGINAL", value:fmtSmallBytes(root.telemetry.snapshot.memory.zramOriginalBytes)},
                            {label:"COMPRESSED", value:fmtSmallBytes(root.telemetry.snapshot.memory.zramCompressedBytes)},
                            {label:"MEMORY USED", value:fmtSmallBytes(root.telemetry.snapshot.memory.zramMemoryBytes)},
                            {label:"COMPRESSION RATIO", value:root.telemetry.snapshot.memory.zramCompressedBytes > 0 ? (root.telemetry.snapshot.memory.zramOriginalBytes / root.telemetry.snapshot.memory.zramCompressedBytes).toFixed(2) + ":1" : "N/A"},
                            {label:"ALGORITHMS", value:root.telemetry.snapshot.memory.zramAlgorithm || "N/A"}
                        ]
                    }
                }
			}

            Loader {
                width: parent.width
                active: root.moduleId === "disk"
                visible: active
                sourceComponent: Column {
                    width: parent.width
                    spacing: 8
                    SectionHeader { text: "DISK ACTIVITY" }
                    HistoryGraph { controller: root; width: parent.width; points: root.telemetry.series("disk"); series: [
                        { key: "read", color: root.paletteBlue, label: "Read" },
                        { key: "write", color: root.paletteViolet, label: "Write" }
                    ]; valueDivisor: 1048576; unit: "MiB/s"; valuePrecision: 3; autoRange: true; minimum: 0; maximum: 1 }

                    Loader { width: parent.width; active: root.moduleId === "disk"; sourceComponent: Component { DiskDiagnostics { width: parent.width; disks: root.telemetry.snapshot.disks || [] } } }
                }
			}

            Loader {
                width: parent.width
                active: root.moduleId === "network"
                visible: active
                sourceComponent: Column {
                    width: parent.width
                    spacing: 8
                    MetricGrid {
                        labelFraction: 0.4
                        metrics: [
                            {label: "↓ DOWNLOAD", value: root.fmtRate(root.networkRate("rxBytesPerSecond"))},
                            {label: "↑ UPLOAD", value: root.fmtRate(root.networkRate("txBytesPerSecond"))}
                        ]
                    }
                    Text { visible: root.networkSelection !== "" && !(root.telemetry.snapshot.networks || []).some(item => item.name === root.networkSelection); width: parent.width; wrapMode: Text.Wrap; text: "Selected interface is unavailable. Select ALL or another interface."; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; color: root.paletteDarkGray }
                    HistoryGraph { controller: root; width: parent.width; points: root.networkHistory(); series: [
                        { key: "rx", color: root.paletteGreen, label: "Download" },
                        { key: "tx", color: root.paletteViolet, label: "Upload" }
                    ]; valueDivisor: 1048576; unit: "MiB/s"; valuePrecision: 3; autoRange: true; minimum: 0; maximum: 1 }
                    Column {
                        width: parent.width; spacing: 4
                        readonly property var selectedInterface: (root.telemetry.snapshot.networks || []).find(item => item.name === root.networkSelection) || null
                        visible: !!selectedInterface
                        ValueRow { label: "TYPE / STATE"; value: parent.selectedInterface ? (parent.selectedInterface.type || "N/A") + " / " + (parent.selectedInterface.state || "N/A") : "N/A" }
                        ValueRow { label: "LINK SPEED"; value: fmtNumber(parent.selectedInterface ? parent.selectedInterface.linkSpeedMbps : null, " Mbit/s") }
                        ValueRow { label: "IP"; value: parent.selectedInterface && parent.selectedInterface.addresses && parent.selectedInterface.addresses.length ? parent.selectedInterface.addresses.join(", ") : "N/A" }
                        ValueRow { label: "MAC"; value: parent.selectedInterface ? parent.selectedInterface.mac || "N/A" : "N/A" }
                        ValueRow { label: "RX / TX TOTAL"; value: parent.selectedInterface ? fmtBytes(parent.selectedInterface.rxBytes) + " / " + fmtBytes(parent.selectedInterface.txBytes) : "N/A" }
                    }
                    Loader { width: parent.width; active: root.moduleId === "network"; sourceComponent: Component { NetworkControls { width: parent.width } } }
                }
			}

            Loader {
                width: parent.width
                active: root.moduleId === "audio"
                visible: active
                sourceComponent: Column {
                    width: parent.width
                    spacing: 10
                    SectionHeader { text: "OUTPUT" }
                    Text { objectName: "noAudioOutput"; visible: !(Pipewire.defaultAudioSink && Pipewire.defaultAudioSink.ready && Pipewire.defaultAudioSink.audio); text: "No default output device available."; width: parent.width; wrapMode: Text.Wrap; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; color: root.paletteDarkGray }
                    AudioDeviceControl {
                        width: parent.width
                        label: "OUTPUT"
                        signalLevel: root.audioMeter ? root.audioMeter.outputLevel : -1
                        deviceNode: Pipewire.defaultAudioSink
                    }
                    DevicePicker {
                        id: outputPicker
                        overlayHost: root
                        viewport: scroll.contentItem
                        visible: root.audioOutputs.length > 1 || (root.audioOutputs.length === 1 && !Pipewire.defaultAudioSink)
                        model: root.audioOutputs.map(node => node.description || node.name || "Output")
                        currentIndex: Math.max(0, root.audioOutputs.findIndex(node => Pipewire.defaultAudioSink && node.id === Pipewire.defaultAudioSink.id))
                        onActivated: index => { if (root.audioOutputs[index]) Pipewire.preferredDefaultAudioSink = root.audioOutputs[index] }
                    }
                    Rectangle { width: parent.width; height: 1; color: root.paletteGray }
                    SectionHeader { text: "INPUT" }
                    Text { objectName: "noAudioInput"; visible: !(Pipewire.defaultAudioSource && Pipewire.defaultAudioSource.ready && Pipewire.defaultAudioSource.audio); text: "No default input device available."; width: parent.width; wrapMode: Text.Wrap; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; color: root.paletteDarkGray }
                    AudioDeviceControl {
                        width: parent.width
                        label: "INPUT"
                        signalLevel: root.audioMeter ? root.audioMeter.inputLevel : -1
                        deviceNode: Pipewire.defaultAudioSource
                    }
                    DevicePicker {
                        id: inputPicker
                        overlayHost: root
                        viewport: scroll.contentItem
                        visible: root.audioInputs.length > 1 || (root.audioInputs.length === 1 && !Pipewire.defaultAudioSource)
                        model: root.audioInputs.map(node => node.description || node.name || "Input")
                        currentIndex: Math.max(0, root.audioInputs.findIndex(node => Pipewire.defaultAudioSource && node.id === Pipewire.defaultAudioSource.id))
                        onActivated: index => { if (root.audioInputs[index]) Pipewire.preferredDefaultAudioSource = root.audioInputs[index] }
                    }
                    Rectangle { width: parent.width; height: 1; color: root.paletteGray }
                    AudioMixer { width: parent.width }
                }
			}

            Loader {
                width: parent.width
                active: root.moduleId === "battery"
                visible: active
                sourceComponent: Column {
                    width: parent.width
                    spacing: 8
                    SectionHeader { text: "POWER SUPPLY" }
                    ValueRow { label: "PERCENTAGE"; value: UPower.displayDevice && UPower.displayDevice.ready ? Math.round(UPower.displayDevice.percentage * 100) + "%" : "N/A" }
                    ValueRow { label: "STATE"; value: UPower.displayDevice && UPower.displayDevice.ready ? UPowerDeviceState.toString(UPower.displayDevice.state) : "N/A" }
                    ValueRow { label: "CHANGE RATE"; value: UPower.displayDevice && UPower.displayDevice.ready ? fmtNumber(UPower.displayDevice.changeRate, " W") : "N/A" }
                    ValueRow { label: "ENERGY"; value: UPower.displayDevice && UPower.displayDevice.ready ? fmtNumber(UPower.displayDevice.energy, " Wh") : "N/A" }
                    ValueRow { label: "FULL CAPACITY"; value: UPower.displayDevice && UPower.displayDevice.ready ? fmtNumber(UPower.displayDevice.energyCapacity, " Wh") : "N/A" }
                    ValueRow { label: "HEALTH"; value: UPower.displayDevice && UPower.displayDevice.healthSupported ? fmtNumber(UPower.displayDevice.healthPercentage, "%") : "N/A" }
                    ValueRow { label: "TIME TO EMPTY"; value: UPower.displayDevice && UPower.displayDevice.timeToEmpty > 0 ? Math.round(UPower.displayDevice.timeToEmpty / 60) + " min" : "N/A" }
                    ValueRow { label: "TIME TO FULL"; value: UPower.displayDevice && UPower.displayDevice.timeToFull > 0 ? Math.round(UPower.displayDevice.timeToFull / 60) + " min" : "N/A" }
                    ValueRow { label: "EXTERNAL POWER"; value: root.telemetry.snapshot.powerDetails.acOnline === null || root.telemetry.snapshot.powerDetails.acOnline === undefined ? "N/A" : root.telemetry.snapshot.powerDetails.acOnline ? "ONLINE" : "OFFLINE" }
                    Repeater {
                        model: root.telemetry.snapshot.powerDetails.batteries || []
                        delegate: Column {
                            required property var modelData
                            width: parent.width; spacing: 4
                            SectionHeader { text: "BATTERY " + modelData.name }
                            ValueRow { label: "BATTERY STATUS"; value: modelData.status || "N/A" }
                            ValueRow { label: "ENERGY NOW / FULL"; value: fmtNumber(modelData.energyWh, " Wh") + " / " + fmtNumber(modelData.fullWh, " Wh") }
                            ValueRow { label: "DESIGN ENERGY"; value: fmtNumber(modelData.designWh, " Wh") }
                            ValueRow { label: "CHARGE NOW / FULL"; value: fmtNumber(modelData.chargeAh, " Ah") + " / " + fmtNumber(modelData.fullAh, " Ah") }
                            ValueRow { label: "DESIGN CHARGE"; value: fmtNumber(modelData.designAh, " Ah") }
                            ValueRow { label: "CYCLES"; value: fmtNumber(modelData.cycleCount, "") }
                            ValueRow { label: "POWER · SYSFS"; value: fmtNumber(modelData.powerW, " W") }
                            ValueRow { label: "VOLTAGE / CURRENT"; value: fmtNumber(modelData.voltageV, " V") + " / " + fmtNumber(modelData.currentA, " A") }
                            ValueRow { label: "TEMPERATURE"; value: fmtNumber(modelData.temperatureC, " °C") }
                        }
                    }
                    SectionHeader { text: "BATTERY POWER HISTORY" }
                    HistoryGraph { controller: root; width: parent.width; points: root.batteryHistory ? root.batteryHistory.samples() : []; series: [{ key: "powerW", color: root.paletteViolet, label: "Power" }]; unit: "W"; autoRange: true; minimum: -1; maximum: 1 }
                    Text { text: "Battery power is signed (charging positive), from sysfs when available, otherwise UPower. It is not whole-laptop AC power consumption."; width: parent.width; wrapMode: Text.Wrap; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; color: root.paletteDarkGray }
                }
			}

            Loader {
                width: parent.width
                active: root.moduleId === "window"
                visible: active
                sourceComponent: Column {
                    width: parent.width
                    spacing: 8

                    Row {
                        width: parent.width; height: 26; spacing: 8
                        Item {
                            width: 22; height: 22
                            Image { id: inspectorImage; anchors.fill: parent; source: root.inspectorIcon; visible: status === Image.Ready; fillMode: Image.PreserveAspectFit }
                            Text { anchors.centerIn: parent; visible: inspectorImage.status !== Image.Ready; text: "󰣆"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 15; color: root.paletteDarkGray }
                        }
                        Text { width: Math.max(0, parent.width - 30); text: root.inspectorEntry ? root.inspectorEntry.name : root.inspectorAppId || "No active application"; elide: Text.ElideRight; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.weight: Font.DemiBold; color: root.paletteBlack }
                    }
                    Text { visible: !root.activeWindow; width: parent.width; wrapMode: Text.Wrap; text: "Focus an application window to inspect its details."; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; color: root.paletteDarkGray }
                    Column {
                        width: parent.width; spacing: 8; visible: !!root.activeWindow
                        Column {
                            width: parent.width; spacing: 8
                            visible: root.inspectorPage === 0
                            MetricGrid { metrics: [
                                {label: "APPLICATION ID", value: root.inspectorAppId || "N/A"},
                                {label: "CLASS", value: root.activeWindow && root.activeWindow.lastIpcObject ? String(root.activeWindow.lastIpcObject.class || root.activeWindow.lastIpcObject.initialClass || "N/A") : "N/A"},
                                {label: "PID", value: root.activeWindow && root.activeWindow.lastIpcObject ? String(root.activeWindow.lastIpcObject.pid || "N/A") : "N/A"},
                                {label: "ADDRESS", value: root.activeWindow ? String(root.activeWindow.address) : "N/A"},
                                {label: "INITIAL CLASS", value: root.windowField("initialClass")},
                                {label: "CLIENT PROTOCOL", value: root.windowField("xwayland") === "N/A" ? "N/A" : root.windowField("xwayland") === "true" ? "XWayland" : "Wayland"},
                            ] }
                            SelectableLine { label: "TITLE"; value: root.activeWindow ? root.activeWindow.title : "N/A" }
                            SelectableLine { label: "INITIAL TITLE"; value: root.windowField("initialTitle") }
                            SectionHeader { text: "WINDOW / HYPRLAND STATE" }
                            MetricGrid { metrics: [
                                {label: "WORKSPACE", value: root.workspaceLabel()},
                                {label: "MONITOR", value: root.windowField("monitor")},
                                {label: "POSITION", value: root.windowField("at")},
                                {label: "SIZE", value: root.windowField("size")},
                                {label: "MAPPED", value: root.windowField("mapped")},
                                {label: "HIDDEN", value: root.windowField("hidden")},
                                {label: "FLOATING", value: root.windowField("floating")},
                                {label: "FULLSCREEN", value: root.windowField("fullscreen")},
                                {label: "PINNED", value: root.windowField("pinned")},
                            ] }

                            SectionHeader { visible: root.advancedWindowFields().length > 0; text: "ADVANCED WINDOW STATE" }
                            Repeater {
                                model: root.advancedWindowFields()
                                delegate: ValueRow { required property var modelData; width: parent.width; label: modelData.label; value: modelData.value }
                            }
                        }
                        Column {
                            width: parent.width; spacing: 8
                            visible: root.inspectorPage === 1
                            SectionHeader { text: "APPLICATION RESOURCE USAGE" }
                            MetricGrid { metrics: [
                                {label: "CPU / TOTAL CAPACITY", value: root.inspectorData && root.inspectorData.available ? fmtNumber(root.inspectorData.cpuNormalizedPercent, "%") : "N/A"},
                                {label: "RESIDENT MEMORY (RSS)", value: root.inspectorData && root.inspectorData.available ? fmtBytes(root.inspectorData.rssBytes, 2) : "N/A"},
                            ] }
                            ActionButton { label: "MEASURE PSS · ON DEMAND"; onClicked: root.telemetry.requestPss(root.inspectorSlot) }
                            ValueRow { label: "PSS · LAST MEASUREMENT"; value: root.inspectorData && root.inspectorData.pssBytes !== null && root.inspectorData.pssBytes !== undefined ? fmtBytes(root.inspectorData.pssBytes, 2) + " · " + root.coverage(root.inspectorData.pssCoverage, root.inspectorData.pssTotal) : "Not measured / unavailable" }
                            MetricGrid { metrics: [
                                {label: "VIRTUAL MEMORY (VSZ)", value: root.inspectorData && root.inspectorData.available ? fmtBytes(root.inspectorData.virtualBytes, 2) : "N/A"},
                                {label: "PROCESSES / THREADS", value: root.inspectorData ? root.inspectorData.processCount + " / " + root.inspectorData.threadCount : "N/A"},
                                {label: "DISK READ RATE", value: root.inspectorData && root.inspectorData.available ? fmtRate(root.inspectorData.readBytesPerSecond) : "N/A"},
                                {label: "DISK WRITE RATE", value: root.inspectorData && root.inspectorData.available ? fmtRate(root.inspectorData.writeBytesPerSecond) : "N/A"},
                                {label: "TOTAL READ / WRITE", value: root.inspectorData ? fmtBytes(root.inspectorData.readBytes, 2) + " / " + fmtBytes(root.inspectorData.writeBytes, 2) : "N/A"},
                                {label: "PROCESS UPTIME", value: root.inspectorData ? fmtNumber(root.inspectorData.uptimeSeconds, " s") : "N/A"},
                                {label: "USER / KERNEL CPU TIME", value: root.inspectorData ? fmtNumber(root.inspectorData.userSeconds, " s") + " / " + fmtNumber(root.inspectorData.systemSeconds, " s") : "N/A"},
                                {label: "CONTEXT SWITCHES", value: root.inspectorData ? (root.inspectorData.voluntarySwitches ?? "N/A") + " / " + (root.inspectorData.involuntarySwitches ?? "N/A") : "N/A"},
                                {label: "FILE DESCRIPTORS", value: root.inspectorData && root.inspectorData.fileDescriptors !== null && root.inspectorData.fileDescriptors !== undefined ? String(root.inspectorData.fileDescriptors) : "N/A"},
                                {label: "PRIORITY / NICE", value: root.inspectorData ? (root.inspectorData.priority ?? "N/A") + " / " + (root.inspectorData.nice ?? "N/A") : "N/A"},
                                {label: "PROCESS STATE", value: root.inspectorData ? (root.inspectorData.state || "N/A") : "N/A"},
                            ] }
                        }
                        Column {
                            width: parent.width; spacing: 8
                            visible: root.inspectorPage === 2
                            SectionHeader { text: "COVERAGE AND ATTRIBUTION" }
                            MetricGrid { metrics: [
                                {label: "COLLECTION METHOD", value: root.inspectorData ? root.inspectorData.method : "Waiting for active process"},
                                {label: "TRACKED PID", value: root.inspectorData ? String(root.inspectorData.pid) : "N/A"},
                                {label: "PROCESS SOURCE", value: root.inspectorData ? "/proc" : "N/A"},
                                {label: "CPU COVERAGE", value: root.inspectorData ? root.compactCoverage(root.inspectorData.cpuCoverage, root.inspectorData.groupCount) : "Unavailable"},
                                {label: "MEMORY COVERAGE", value: root.inspectorData ? root.compactCoverage(root.inspectorData.memoryCoverage, root.inspectorData.groupCount) : "Unavailable"},
                                {label: "DISK I/O COVERAGE", value: root.inspectorData ? root.compactCoverage(root.inspectorData.ioCoverage, root.inspectorData.groupCount) : "Unavailable"},
                                {label: "FD COVERAGE", value: root.inspectorData ? root.compactCoverage(root.inspectorData.fdCoverage, root.inspectorData.groupCount) : "Unavailable"},
                            ] }
                            Text { visible: !!root.inspectorData && !!root.inspectorData.issue; width: parent.width; wrapMode: Text.Wrap; text: root.inspectorData ? (root.inspectorData.issue || "") : ""; color: root.paletteDarkGray; font.pixelSize: 10 }
                            MetricGrid { metrics: [
                                {label: "GPU PROCESS TELEMETRY", value: "Deferred / not collected"},
                                {label: "NETWORK / THERMAL ATTRIBUTION", value: "Not attributed per application"},
                            ] }
                            SectionHeader { text: "PROCESSES" }
                            MetricGrid { labelFraction: 0.30; metrics: root.inspectorData && root.inspectorData.processes ? root.inspectorData.processes.map(p => ({label:"PID " + p.pid, value:p.name})) : [] }
                            Text {
                                width: parent.width
                                text: "CPU is normalized against all online logical CPUs. RSS values are summed across tracked processes and can include shared pages. Per-process GPU attribution is deferred."
                                wrapMode: Text.Wrap
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 10
                                color: root.paletteDarkGray
                            }
                        }
                    }
                }
			}

			Column {
				visible: root.moduleId === "clock"
				width: parent.width
				spacing: 10
				Loader {
					width: parent.width
					active: root.moduleId === "clock"
                    visible: active && root.clockPage === "calendar"
					sourceComponent: Component { CalendarView { width: parent.width; currentTime: root.clockTime; worldClock: root.worldClock } }
				}
				Loader {
                    width: parent.width
                    active: root.moduleId === "clock" && root.clockPage === "world"
                    visible: active
                    sourceComponent: Component { WorldClockView { width: parent.width; availableHeight: root.heightLimit - root.chromeHeight; service: root.worldClock } }
                }
			}

			Column {
				visible: root.moduleId === "power"
				width: parent.width
				spacing: 10

                Text { visible: root.powerMessage !== ""; text: root.powerMessage; width: parent.width; wrapMode: Text.Wrap; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; color: root.paletteDarkGray }
				Column {
					visible: root.pendingPowerAction === ""
					width: parent.width
					spacing: 8
					Row {
                        width: parent.width
						spacing: 8
						ActionButton { width: (parent.width - parent.spacing) / 2; objectName: "powerShutdown"; enabled: !powerProcess.running; label: "SHUTDOWN"; onClicked: root.pendingPowerAction = "shutdown" }
						ActionButton { width: (parent.width - parent.spacing) / 2; objectName: "powerReboot"; enabled: !powerProcess.running; label: "REBOOT"; onClicked: root.pendingPowerAction = "reboot" }
					}
					ActionButton { width: parent.width; objectName: "powerUefi"; enabled: !powerProcess.running; visible: !!root.telemetry.snapshot.uefiSetupSupported; label: "REBOOT TO UEFI"; onClicked: root.pendingPowerAction = "uefi" }
				}
				Column {
					visible: root.pendingPowerAction !== ""
					width: parent.width
					spacing: 8
					Text {
						width: parent.width
						wrapMode: Text.Wrap
						font.family: "JetBrainsMono Nerd Font"
						font.pixelSize: 12
						font.weight: Font.DemiBold
						color: root.paletteBlack
						text: root.pendingPowerAction === "shutdown" ? "Confirm system shutdown?" : root.pendingPowerAction === "reboot" ? "Confirm system reboot?" : "Confirm reboot into UEFI firmware setup? The next boot will open firmware settings."
					}
					Row {
                        width: parent.width
						spacing: 8
						ActionButton {
                            width: (parent.width - parent.spacing) / 2; objectName: "powerConfirm"
							label: "CONFIRM"
							danger: true
							onClicked: {
								const action = root.pendingPowerAction
								root.pendingPowerAction = ""
                                root.executePower(action)
							}
						}
						ActionButton { width: (parent.width - parent.spacing) / 2; objectName: "powerCancel"; label: "CANCEL"; onClicked: root.pendingPowerAction = "" }
					}
				}
			}

			Text {
				visible: !["cpu", "gpu", "vram", "ram", "disk", "network", "audio", "battery", "window", "clock", "power"].includes(root.moduleId)
				text: "This module is not part of the first build."
				font.family: "JetBrainsMono Nerd Font"
				font.pixelSize: 11
				color: root.paletteDarkGray
			}
		}
	}
}
