pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "../config"
import "settings"

FloatingWindow {
    id: panel

    required property var notices
    required property var weather
    required property var controls
    required property var quick
    required property var sys

    property bool open: false
    property int page: 0
    property string systemInfo: ""

    signal appearance()
    signal shortcuts()
    signal lockNow()
    signal history()
    signal clipboard()

    title: "Veyra Settings"
    implicitWidth: 980
    implicitHeight: 800
    minimumSize: Qt.size(680, 470)
    visible: open
    color: Theme.bg

    readonly property var mic: Pipewire.defaultAudioSource
    readonly property var pages: [
        { key: "display", title: "Displays", icon: "hardware/display", build: () => device.displayRows() },
        { key: "sound", title: "Sound", icon: "hardware/volume", build: () => device.soundRows() },
        { key: "network", title: "Wi-Fi & network", icon: "hardware/wifi", build: () => network.networkRows() },
        { key: "bluetooth", title: "Bluetooth", icon: "hardware/bluetooth", build: () => device.bluetoothRows() },
        { key: "power", title: "Power & battery", icon: "hardware/battery", build: () => powerInput.powerRows() },
        { key: "input", title: "Keyboard & mouse", icon: "hardware/keyboard", build: () => powerInput.inputRows(), divider: true },
        { key: "shortcut", title: "Shortcuts", icon: "system/key", build: () => desktop.shortcutRows() },
        { key: "desktop", title: "Desktop", icon: "layout/layout-header", build: () => desktop.desktopRows(), divider: true },
        { key: "notification", title: "Notifications", icon: "communication/bell", build: () => desktop.notificationRows() },
        { key: "app", title: "Apps & defaults", icon: "layout/layout-grid-nine", build: () => desktop.appRows() },
        { key: "privacy", title: "Privacy & security", icon: "system/shield", build: () => system.privacyRows(), divider: true },
        { key: "accessibility", title: "Accessibility", icon: "system/eye", build: () => system.accessibilityRows() },
        { key: "region", title: "Language & time", icon: "system/clock", build: () => system.regionRows() },
        { key: "update", title: "Updates & recovery", icon: "actions/refresh", build: () => system.updateRows(), divider: true },
        { key: "system", title: "System", icon: "system/info", build: () => system.systemRows() }
    ]
    readonly property string pageKey: pages[page].key
    readonly property string query: sidebar.searchText.trim().toLowerCase()
    readonly property var results: {
        if (!query || !open) return []
        const matches = []
        for (let i = 0; i < pages.length; ++i) {
            if (!supported(i)) continue
            const name = pages[i].title
            if (name.toLowerCase().includes(query)) matches.push({ name, i })
            rows(i).forEach((r, j) => {
                if (r.label.toLowerCase().includes(query)) matches.push({ name: r.label, i, j })
            })
        }
        return matches
    }
    readonly property var entries: open && !query ? rows(page) : []

    function report(text) { settingsStore.showStatus(text) }

    function supported(i) {
        if (pages[i].key === "bluetooth") return !!quick.adapter
        if (pages[i].key === "network") return !!quick.wifi || prefsService.caps.nmcli || !!prefsService.schemas.proxy
        return true
    }

    function rows(i) { return open && supported(i) ? pages[i].build() : [] }
    function toggle() { open = !open }
    function searchSettings() { sidebar.focusSearch() }

    function show(section) {
        if (displayState.busy) return
        const index = pages.findIndex(p => p.title === section)
        if (index >= 0) navigate(index)
        open = true
        contentItem.Window.window?.requestActivate()
    }

    function navigate(i, row) {
        if (pageKey === "display" && pages[i].key !== "display") displayState.select(displayState.index)
        sidebar.clearSearch()
        page = i
        pageView.resetScroll()
        body.forceActiveFocus()
        if (pageKey === "display") displayState.refresh()
        if (pageKey === "system") info.running = true
        if (pageKey === "app") defaultApps.refresh()
        if (row !== undefined) pageView.scrollToRow(row)
    }

    onClosed: open = false
    onOpenChanged: {
        if (open) {
            prefsService.refresh()
            displayState.refresh()
            if (pageKey === "app") defaultApps.refresh()
            quick.refreshBrightness()
            sidebar.clearSearch()
            body.forceActiveFocus()
        } else if (displayState.busy) {
            displayState.answer(false)
        }
    }

    SettingsStore { id: settingsStore }
    DisplaySettings { id: displayState }
    PreferencesService {
        id: prefsService
        onStatusReported: text => panel.report(text)
    }
    DefaultAppsService {
        id: defaultApps
        onStatusReported: text => panel.report(text)
    }
    RowBuilder {
        id: rowFactory
        store: settingsStore
        prefs: prefsService
    }
    DeviceSections {
        id: device
        row: rowFactory
        prefs: prefsService
        display: displayState
        sys: panel.sys
        quick: panel.quick
        controls: panel.controls
        weather: panel.weather
        mic: panel.mic
        onStatusReported: text => panel.report(text)
    }
    PowerInputSections {
        id: powerInput
        row: rowFactory
        prefs: prefsService
        sys: panel.sys
        quick: panel.quick
        controls: panel.controls
        onLockNowRequested: panel.lockNow()
    }
    NetworkSections {
        id: network
        row: rowFactory
        prefs: prefsService
        quick: panel.quick
    }
    DesktopSections {
        id: desktop
        row: rowFactory
        prefs: prefsService
        store: settingsStore
        controls: panel.controls
        notices: panel.notices
        apps: defaultApps
        onShortcutsRequested: panel.shortcuts()
        onHistoryRequested: panel.history()
    }
    SystemSections {
        id: system
        row: rowFactory
        prefs: prefsService
        store: settingsStore
        weather: panel.weather
        mic: panel.mic
        systemInfo: panel.systemInfo
        onLockNowRequested: panel.lockNow()
        onClipboardRequested: panel.clipboard()
        onAppearanceRequested: panel.appearance()
        onShowSectionRequested: section => panel.show(section)
    }

    PwObjectTracker { objects: panel.open && panel.mic ? [panel.mic] : [] }

    Process {
        id: info
        command: ["uname", "-rm"]
        stdout: StdioCollector { onStreamFinished: panel.systemInfo = text.trim() }
    }

    Shortcut {
        sequence: "Ctrl+F"
        enabled: panel.open && !displayState.busy
        onActivated: panel.searchSettings()
    }

    Shortcut {
        sequence: "Escape"
        enabled: panel.open
        onActivated: {
            if (displayState.busy) displayState.answer(false)
            else if (sidebar.searchText) sidebar.clearSearch()
            else panel.open = false
        }
    }

    RowLayout {
        id: body
        anchors.fill: parent
        spacing: 0
        focus: true
        enabled: !displayState.busy

        SettingsSidebar {
            id: sidebar
            pages: panel.pages
            page: panel.page
            query: panel.query
            results: panel.results
            panelWidth: panel.width
            isSupported: i => panel.supported(i)
            onNavigateRequested: (index, row) => panel.navigate(index, row)
            onAppearanceRequested: panel.appearance()
        }

        SettingsPageView {
            id: pageView
            pages: panel.pages
            page: panel.page
            pageKey: panel.pageKey
            query: panel.query
            results: panel.results
            entries: panel.entries
            display: displayState
            weather: panel.weather
            statusText: settingsStore.statusText
            onCloseRequested: panel.open = false
            onNavigateRequested: (index, row) => panel.navigate(index, row)
        }
    }

    DisplayRevertModal { display: displayState }
}
