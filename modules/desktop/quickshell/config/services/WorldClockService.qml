import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: root
    property var data: ({ zones: [], favorites: [], recent: [], reference: "UTC", error: "", localZone: "", localOffset: "" })
    property string status: "idle"
    property int subscribers: 0
    function acquire() {
        subscribers += 1
        if (!backend.running) backend.running = true
    }
    function release() {
        subscribers = Math.max(0, subscribers - 1)
        if (subscribers === 0) { restart.stop(); backend.running = false; status = "idle" }
    }
    function send(action, id) {
        if (backend.running) backend.write(JSON.stringify({action: action, id: id}) + "\n")
    }
    property var currentTime: new Date()
    readonly property var byId: {
        const result = Object.create(null)
        for (const row of data.zones) result[row.id] = row
        return result
    }
    function zone(id) {
        const row = byId[id]
        if (!row) return null
        const now = currentTime
        const date = new Date(now.getTime() + row.offsetSeconds * 1000)
        const two = n => String(n).padStart(2, "0")
        const hour = date.getUTCHours()
        const tail = ":" + two(date.getUTCMinutes()) + ":" + two(date.getUTCSeconds())
        const localDay = Date.UTC(now.getFullYear(), now.getMonth(), now.getDate())
        const weekday = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][date.getUTCDay()]
        return Object.assign({}, row, {
            time24: two(hour) + tail,
            time12: two(hour % 12 || 12) + tail + (hour < 12 ? " AM" : " PM"),
            date: weekday + " " + date.toISOString().slice(0, 10),
            dayShift: Math.floor((date.getTime() - localDay) / 86400000)
        })
    }
    function favorite(id) { return data.favorites.indexOf(id) !== -1 }
    property Process backend: Process {
        command: [Quickshell.env("QS_WORLDCLOCK") || "qs-worldclock"]
        stdinEnabled: true
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: data => {
                try { root.data = Object.assign({}, root.data, JSON.parse(data)); root.status = "ready" }
                catch (e) { root.status = "invalid response"; console.warn("World clock:", e) }
            }
        }
        stderr: SplitParser { onRead: data => console.warn("World clock:", data) }
        onExited: (exitCode, exitStatus) => { root.status = root.subscribers > 0 ? "unavailable" : "idle"; if (root.subscribers > 0) restart.start() }
    }
    property Timer restart: Timer { interval: 5000; onTriggered: backend.running = true }
}
