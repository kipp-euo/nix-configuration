import QtQuick
import QtQuick.Controls
import Quickshell
import "../Palette.js" as Palette

Item {
	id: root

	readonly property bool fallbackShown: fallback.visible
	property QtObject trayState
	readonly property bool iconReady: icon.status === Image.Ready
	// The icon provider substitutes a magenta checkerboard but reports Ready
	// for unknown theme names. Preserve pixmaps and explicit IconThemePath;
	// only replace a plain theme name that Qt confirms is absent.
	readonly property string iconSource: {
		if (!trayItem || !trayItem.icon)
			return "";
		const source = String(trayItem.icon);
		const prefix = "image://icon/";
		if (!source.startsWith(prefix))
			return source;
		// Some GPU Screen Recorder builds publish /usr/share/... paths that
		// do not exist on NixOS. Resolve its actual state icon by theme name,
		// then use the upstream state-specific icon bundled with this config.
		const rawName = source.slice(prefix.length).split("?")[0];
		const baseName = rawName.slice(rawName.lastIndexOf("/") + 1);
		const gsr = /^com\.dec05eba\.gpu_screen_recorder\.tray-(idle|paused|recording)(?:\.png)?$/.exec(baseName);
		if (gsr) {
			const themeIcon = Quickshell.iconPath("com.dec05eba.gpu_screen_recorder.tray-" + gsr[1], true);
			return themeIcon || Qt.resolvedUrl("../icons/gpu-screen-recorder/" + gsr[1] + ".png");
		}
		if (source.indexOf("?") !== -1)
			return source;
		const name = source.slice(prefix.length);
		if (name.indexOf("/") !== -1)
			return source;
		if (Quickshell.iconPath(name, true))
			return source;
		const id = String(trayItem.id || "");
		const candidates = [id, id.toLowerCase(), id.toLowerCase().replace(/[^a-z0-9_-]/g, "")];
		for (const candidate of candidates) {
			if (!candidate)
				continue;
			const entry = DesktopEntries.byId(candidate) || DesktopEntries.byId(candidate + ".desktop");
			const alternative = entry && entry.icon ? Quickshell.iconPath(entry.icon, true) : Quickshell.iconPath(candidate, true);
			if (alternative)
				return alternative;
		}
		return "";
	}
	property var menuStack: []
    readonly property string face: "JetBrainsMono Nerd Font"
    readonly property string tipTitle: trayItem ? String(trayItem.tooltipTitle || trayItem.title || trayItem.id || "").trim() : ""
    readonly property string tipBody: trayItem ? String(trayItem.tooltipDescription || "").trim() : ""
    readonly property string tooltipText: [tipTitle, tipBody].filter(Boolean).join("\n")
    readonly property var entries: menuOpener.children ? menuOpener.children.values : []
    readonly property bool hasMarks: entries.some(e => !e.isSeparator && (e.icon || e.buttonType !== QsMenuButtonType.None))
    readonly property int leading: hasMarks ? 36 : 10
    function trailing(entry) { return entry.hasChildren ? 24 : 10 }
    readonly property bool nested: menuStack.length > 1
    readonly property string submenuName: nested ? labelFor(menuStack[menuStack.length - 1]) : ""
    function labelFor(entry) {
        // DBusMenu uses underscore mnemonics. Qt apps can also send ampersands.
        return String(entry?.text || "").replace(/(^|\s)[_&](?=[^_&\s])/g, "$1")
            .replace(/&&/g, "&").replace(/__/g, "_").trim()
    }
    FontMetrics {
        id: metrics
        font.family: root.face
        font.pixelSize: 13
    }
    readonly property int menuWidth: {
        let width = nested ? metrics.advanceWidth("←  " + (submenuName || "Back")) + 30 : 0
        for (const entry of entries) {
            if (!entry.isSeparator)
                width = Math.max(width, metrics.advanceWidth(labelFor(entry)) + leading + trailing(entry) + 12)
        }
        return Math.ceil(Math.min(420, Math.max(96, width)))
    }
    onMenuStackChanged: menuScroll.contentY = 0
	readonly property bool tooltipVisible: tooltip.visible
	property var trayItem

	function dispatchClick(button, x, y) {
		if (!trayItem)
			return;
		if (button === Qt.LeftButton) {
			if (!trayItem.onlyMenu)
				trayItem.activate();
			else if (trayItem.hasMenu)
				showMenu({
					x: x,
					y: y
				});
		} else if (button === Qt.RightButton && trayItem.hasMenu)
			showMenu({
				x: x,
				y: y
			});
		else if (button === Qt.MiddleButton)
			trayItem.secondaryActivate();
	}
	function dispatchScroll(horizontal, vertical) {
		if (!trayItem)
			return;
		if (vertical)
			trayItem.scroll(vertical, false);
		if (horizontal)
			trayItem.scroll(horizontal, true);
	}
	function showMenu(mouse) {
		if (!root.trayItem || !root.trayItem.menu)
			return;
		if (trayMenu.visible) {
			trayMenu.visible = false;
			return;
		}
		if (root.trayState) {
            const previous = root.trayState.openMenu
            if (previous && previous !== trayMenu) previous.visible = false
            root.trayState.openMenu = trayMenu
        }
        root.menuStack = [root.trayItem.menu];
		trayMenu.visible = true;
	}

	height: 28
    width: 30

    Rectangle {
        anchors.fill: parent
        color: trayMenu.visible || pointer.pressed ? Palette.lightViolet : pointer.containsMouse ? Palette.lightGray : "transparent"
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 2; visible: trayMenu.visible; color: Palette.violet }
    }

	Image {
		id: icon

		anchors.centerIn: parent
		fillMode: Image.PreserveAspectFit
		height: 20
		smooth: true
		source: root.iconSource
		sourceSize.height: 20
		sourceSize.width: 20
		width: 20
	}
	Text {
		id: fallback

		anchors.centerIn: parent
		color: Palette.darkGray
		font.family: "JetBrainsMono Nerd Font"
		font.pixelSize: 16
		text: "󰣆"
		visible: String(icon.source).length === 0 || icon.status === Image.Error
	}
	Timer {
		id: hoverDelay

		interval: 350

		onTriggered: tooltip.visible = !trayMenu.visible && pointer.containsMouse && root.tooltipText.length > 0
	}
    PopupWindow {
        id: tooltip
        anchor.edges: Edges.Bottom | Edges.Right
        anchor.gravity: Edges.Bottom | Edges.Left
        anchor.item: root
        anchor.margins.bottom: 10
        color: "transparent"
        grabFocus: false
        implicitWidth: Math.min(360, Math.max(92, Math.ceil(Math.max(tipName.implicitWidth, description.implicitWidth)) + 26))
        implicitHeight: Math.ceil(tipColumn.implicitHeight) + 18
        visible: false
        mask: Region {}

        Rectangle {
            anchors.fill: parent
            border.color: Palette.black; border.width: 1
            color: Palette.white
            Column {
                id: tipColumn
                x: 13; y: 9; width: parent.width - 26; spacing: 4
                Text {
                    id: tipName
                    width: parent.width; visible: text.length > 0
                    font.family: root.face; font.pixelSize: 13; font.weight: Font.DemiBold
                    color: Palette.black; textFormat: Text.PlainText
                    text: root.tipTitle; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                }
                Text {
                    id: description
                    width: parent.width; visible: text.length > 0 && text !== root.tipTitle
                    font.family: root.face; font.pixelSize: 12
                    color: Palette.indigo; textFormat: Text.PlainText
                    text: root.tipBody; wrapMode: Text.Wrap; maximumLineCount: 6; elide: Text.ElideRight
                }
            }
        }
    }
	MouseArea {
		id: pointer

		acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
		anchors.fill: parent
		cursorShape: Qt.PointingHandCursor
		hoverEnabled: true

		onClicked: mouse => root.dispatchClick(mouse.button, mouse.x, mouse.y)
		onEntered: {
			if (root.tooltipText.length)
				hoverDelay.restart();
		}
		onExited: {
			hoverDelay.stop();
			tooltip.visible = false;
		}
		onPressed: {
			hoverDelay.stop();
			tooltip.visible = false;
		}
		onWheel: wheel => root.dispatchScroll(wheel.angleDelta.x, wheel.angleDelta.y)
	}
	QsMenuOpener {
		id: menuOpener

		menu: trayMenu.visible && root.menuStack.length ? root.menuStack[root.menuStack.length - 1] : null
	}
    PopupWindow {
        id: trayMenu
        anchor.edges: Edges.Bottom | Edges.Right
        anchor.gravity: Edges.Bottom | Edges.Left
        anchor.item: root
        anchor.margins.bottom: 10
        color: "transparent"
        implicitHeight: Math.min(480, Math.max(32, menuColumn.implicitHeight) + back.height + 12)
        implicitWidth: root.menuWidth + (menuColumn.implicitHeight + back.height + 12 > 480 ? 6 : 0)
        visible: false
        onVisibleChanged: {
            if (visible) {
                tooltip.visible = false
            } else {
                if (root.trayState && root.trayState.openMenu === trayMenu)
                    root.trayState.openMenu = null
                root.menuStack = []
            }
        }

        Rectangle {
            id: menuSurface
            anchors.fill: parent
            border.color: Palette.black; border.width: 1
            color: Palette.white

            Rectangle {
                id: back
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 1 }
                height: root.nested ? 36 : 0
                visible: root.nested
                color: backMouse.containsMouse ? Palette.lightViolet : Palette.lightGray
                Text {
                    anchors { left: parent.left; right: parent.right; margins: 13; verticalCenter: parent.verticalCenter }
                    font.family: root.face; font.pixelSize: 13; font.weight: Font.DemiBold
                    color: Palette.black; textFormat: Text.PlainText; elide: Text.ElideRight
                    text: "←  " + (root.submenuName || "Back")
                }
                MouseArea {
                    id: backMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: root.menuStack = root.menuStack.slice(0, -1)
                }
            }

            Flickable {
                id: menuScroll
                anchors { top: back.bottom; topMargin: 5; bottom: parent.bottom; bottomMargin: 6
                    left: parent.left; right: parent.right; leftMargin: 6; rightMargin: 6 }
                clip: true
                contentWidth: width
                contentHeight: menuColumn.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                Column {
                    id: menuColumn
                    width: root.menuWidth - 12
                    Repeater {
                        model: menuOpener.children
                        delegate: Rectangle {
                            id: row
                            required property var modelData
                            readonly property var entry: modelData
                            readonly property bool separator: entry.isSeparator
                            readonly property bool toggle: entry.buttonType !== QsMenuButtonType.None
                            readonly property bool radio: entry.buttonType === QsMenuButtonType.RadioButton
                            readonly property bool checked: entry.checkState === Qt.Checked
                            readonly property bool active: pointerArea.containsMouse && pointerArea.enabled
                            visible: separator || label.text.length > 0 || toggle || !!entry.icon || entry.hasChildren
                            width: menuColumn.width
                            height: separator ? 9 : Math.max(32, label.implicitHeight + 12)
                            color: pointerArea.pressed ? Palette.violet : active ? Palette.lightViolet : Palette.white
                            Rectangle {
                                anchors.centerIn: parent
                                visible: row.separator
                                width: parent.width - 18; height: 1; color: Palette.gray
                            }
                            Rectangle {
                                x: 11; anchors.verticalCenter: parent.verticalCenter
                                visible: !row.separator && row.toggle
                                width: 14; height: 14; radius: row.radio ? 7 : 2
                                border.width: 1; border.color: row.checked ? Palette.violet : Palette.darkGray
                                color: row.checked && !row.radio ? border.color : Palette.white
                                Text {
                                    anchors.centerIn: parent
                                    visible: row.checked && !row.radio
                                    text: "✓"; color: Palette.white
                                    font.family: root.face; font.pixelSize: 12; font.weight: Font.Bold
                                }
                                Rectangle {
                                    anchors.centerIn: parent
                                    visible: (row.checked && row.radio) || row.entry.checkState === Qt.PartiallyChecked
                                    width: 8; height: row.checked ? 8 : 2; radius: row.radio ? 4 : 0
                                    color: row.entry.enabled ? Palette.violet : Palette.darkGray
                                }
                            }
                            Image {
                                x: 9; anchors.verticalCenter: parent.verticalCenter
                                width: 18; height: 18; sourceSize: Qt.size(18, 18)
                                fillMode: Image.PreserveAspectFit; smooth: true
                                source: !row.separator && !row.toggle ? row.entry.icon : ""
                                opacity: row.entry.enabled ? 1 : 0.5
                            }
                            Text {
                                id: label
                                x: root.leading; width: Math.max(1, parent.width - x - root.trailing(row.entry))
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !row.separator
                                font.family: root.face; font.pixelSize: 13
                                text: root.labelFor(row.entry); textFormat: Text.PlainText
                                wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                                color: !row.entry.enabled ? Palette.darkGray : pointerArea.pressed ? Palette.white : Palette.black
                            }
                            Text {
                                anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                visible: row.entry.hasChildren && !row.separator
                                font.family: root.face; font.pixelSize: 16
                                text: "›"
                                color: !row.entry.enabled ? Palette.darkGray : pointerArea.pressed ? Palette.white : Palette.midViolet
                            }
                            MouseArea {
                                id: pointerArea
                                anchors.fill: parent; hoverEnabled: true
                                enabled: row.entry.enabled && !row.separator
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (row.entry.hasChildren) root.menuStack = root.menuStack.concat([row.entry])
                                    else {
                                        row.entry.triggered()
                                        trayMenu.visible = false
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
