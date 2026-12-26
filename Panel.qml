import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// ATK Dragonfly A9 bar widget and compact tabbed control panel.
// Communicates with the mouse via bin/atk-a9-ctl over /dev/hidraw*.
Panel {
  id: root
  moduleName: "io.github.acid-hastam.atk-a9"
  ipcTarget: "io.github.acid-hastam.atk-a9"

  readonly property string pluginDir: Qt.resolvedUrl(".").toString().replace(/^file:\/\//, "").replace(/\/$/, "")
  readonly property string cliPath: pluginDir + "/bin/atk-a9-ctl"
  readonly property var cli: ["python3", cliPath]

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dimForeground: Qt.darker(foreground, 1.4)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  property var status: null
  property string error: ""
  property bool busy: false
  property string pendingArmed: ""
  property string activeTab: "settings"
  property int optimisticDpi: -1
  property bool preserveActionError: false
  property bool selectionStale: false
  property string selectedInstanceId: ""
  property var queuedAction: null

  readonly property bool connected: !!(status && status.connected)
  readonly property bool online: !!(status && status.connected && status.online !== false)
  readonly property bool permissionDenied: !!(status && status.permission_denied)
  readonly property bool wireless: connected && status.link === "wireless"
  readonly property var dev: (status && status.device) ? status.device : ({})
  readonly property var bat: (status && status.battery) ? status.battery : ({})
  readonly property var cfg: (status && status.config) ? status.config : null
  readonly property var dpiCfg: (cfg && cfg.dpi) ? cfg.dpi : null
  readonly property bool recognized: !!(online && dev && dev.recognized === true)
  readonly property bool writable: !!(online && !selectionStale && status && status.writable === true && dev && dev.writable === true && dev.path && dev.instance_id && dev.vid && dev.pid && dev.cid !== null && dev.cid !== undefined && dev.mid !== null && dev.mid !== undefined && dev.protocol_layout)

  readonly property bool showBattery: online && bat.percent !== null && bat.percent !== undefined && isFinite(Number(bat.percent))
  readonly property bool isCharging: online && !!bat.charging
  readonly property real batteryFraction: showBattery ? Math.max(0, Math.min(1, Number(bat.percent) / 100)) : 0

  readonly property var stages: (dpiCfg && dpiCfg.stages) ? dpiCfg.stages : []
  readonly property var stageColors: (dpiCfg && dpiCfg.colors) ? dpiCfg.colors : []
  readonly property int activeStage: dpiCfg ? Number(dpiCfg.current) + 1 : 0
  readonly property int activeDpi: (activeStage >= 1 && activeStage <= stages.length) ? Number(stages[activeStage - 1]) : 0
  readonly property int effectiveDpi: optimisticDpi > 0 ? optimisticDpi : activeDpi
  readonly property int dpiMin: dpiCfg ? Number(dpiCfg.min) : 100
  readonly property int dpiMax: dpiCfg ? Number(dpiCfg.max) : 18000
  readonly property int dpiStep: dpiCfg ? Number(dpiCfg.step) : 50
  readonly property int maxStages: dpiCfg ? Number(dpiCfg.max_stages) : 8
  readonly property var supportedRates: (cfg && cfg.supported_rates) ? cfg.supported_rates : [125, 250, 500, 1000]
  readonly property var buttonsList: (cfg && cfg.buttons) ? cfg.buttons : []

  readonly property string barTooltip: {
    var name = Model.sanitizeText(dev.model_name || strings.t("title"))
    if (!connected) return name + " — " + strings.t("status.notConnected")
    if (!online) return name + " — " + strings.t("status.asleep")
    var parts = [name]
    if (status.link === "wired") parts.push(strings.t("status.wired"))
    if (activeDpi > 0) parts.push(Commons.I18n.formatNumber(activeDpi) + " DPI")
    if (cfg && cfg.rate) parts.push(Commons.I18n.formatNumber(Number(cfg.rate)) + " Hz")
    if (showBattery) {
      var bStr = Commons.I18n.formatNumber(Math.round(batteryFraction * 100)) + "%"
      if (bat.charging) bStr += " (" + strings.t("status.charging") + ")"
      parts.push(bStr)
    }
    return Model.sanitizeText(parts.join(" · "))
  }

  function statusSummary() {
    if (!status) return strings.t("status.noData")
    if (!connected) return strings.t("status.notConnected")
    var parts = [status.link === "wired" ? strings.t("status.wired") : strings.t("status.wireless")]
    if (!online) {
      parts.push(strings.t("status.asleep"))
    } else {
      if (showBattery) {
        var b = Commons.I18n.formatNumber(Math.round(batteryFraction * 100)) + "%"
        if (bat.charging) b += " " + strings.t("status.charging")
        parts.push(b)
      }
      if (bat.voltage_mv) {
        parts.push(Commons.I18n.formatNumber(Number(bat.voltage_mv) / 1000, 2) + " V")
      }
      if (dev.firmware) {
        parts.push("v" + String(dev.firmware))
      }
    }
    return parts.join(" · ")
  }

  function refresh() {
    if (!statusProc.running && !actionProc.running) statusProc.running = true
  }

  function explicitRefresh() {
    queuedAction = null
    optimisticDpi = -1
    selectionStale = false
    selectedInstanceId = ""
    preserveActionError = false
    error = ""
    refresh()
  }

  function targetArgs() {
    if (!root.writable) return null
    return [
      "--path", String(dev.path),
      "--instance", String(dev.instance_id),
      "--vid", String(dev.vid),
      "--pid", String(dev.pid),
      "--cid", String(dev.cid),
      "--mid", String(dev.mid),
      "--layout", String(dev.protocol_layout)
    ]
  }

  function sameBinding(a, b) {
    if (!a || !b || a.length !== b.length) return false
    for (var i = 0; i < a.length; i++) {
      if (a[i] !== b[i]) return false
    }
    return true
  }

  function updateStatus(raw) {
    var next = Model.parseStatus(raw)
    if (!next) return
    var nextId = (next.connected && next.online !== false && next.device && next.device.instance_id)
      ? String(next.device.instance_id) : ""
    var prevId = root.selectedInstanceId

    // If the previously selected device instance disappeared or was replaced
    // (even by an identical model on the same hidraw node), invalidate any
    // queued writes and require an explicit refresh/re-selection before writing.
    if (prevId !== "" && nextId !== prevId) {
      queuedAction = null
      optimisticDpi = -1
      if (nextId !== "") {
        selectionStale = true
        preserveActionError = true
        error = strings.t("hint.deviceChanged")
      } else {
        selectedInstanceId = ""
        selectionStale = false
      }
    } else if (prevId === "" && nextId !== "" && !selectionStale) {
      selectedInstanceId = nextId
    }

    status = next
    optimisticDpi = -1
    if (next.error && next.connected && next.online && !selectionStale) {
      error = Model.sanitizeText(next.error)
      preserveActionError = false
    } else if (!preserveActionError && !selectionStale) {
      error = ""
    }
  }

  function run(args) {
    var binding = root.targetArgs()
    if (!binding) {
      queuedAction = null
      preserveActionError = true
      error = strings.t("hint.readOnly")
      root.refresh()
      return
    }
    if (actionProc.running) {
      queuedAction = { binding: binding, args: args }
      return
    }
    error = ""
    preserveActionError = false
    busy = true
    actionProc.command = root.cli.concat(binding, args)
    actionProc.running = true
  }

  function selectStage(n) { optimisticDpi = -1; run(["dpi", "stage", String(n)]) }
  function cycleStage() { optimisticDpi = -1; run(["dpi", "cycle"]) }
  function setStageDpi(n, dpi) {
    var snapped = Model.clampDpi(dpi, dpiMin, dpiMax, dpiStep)
    optimisticDpi = snapped
    run(["dpi", "set", String(n), String(snapped)])
  }
  function addStage() {
    if (stages.length >= maxStages) return
    run(["dpi", "add"])
  }
  function removeStage() {
    if (stages.length <= 1) return
    run(["dpi", "remove"])
  }
  function setStageColor(n, hex) { run(["dpi", "color", String(n), String(hex)]) }
  function setRate(hz) { run(["rate", String(hz)]) }
  function setLod(val) { run(["lod", String(val)]) }
  function setDebounce(ms) { run(["debounce", String(ms)]) }
  function setSleep(sec) { run(["sleep", String(sec)]) }
  function setFlag(name, on) { run(["set", name, on ? "on" : "off"]) }
  function setSensorMode(mode) { run(["sensor-mode", String(mode)]) }
  function setLedMode(mode) { run(["led", String(mode)]) }
  function setKey(button, action) { run(["key", String(button), String(action)]) }
  function resetButtons() {
    if (pendingArmed !== "reset") { pendingArmed = "reset"; disarm.restart(); return }
    pendingArmed = ""
    run(["reset-buttons"])
  }
  function grantAccess() {
    if (grantProc.running) return
    error = ""
    busy = true
    grantProc.running = true
  }

  Timer { id: disarm; interval: 4000; onTriggered: root.pendingArmed = "" }

  onOpenedChanged: if (opened) { error = ""; preserveActionError = false; selectionStale = false; selectedInstanceId = ""; pendingArmed = ""; optimisticDpi = -1; queuedAction = null; refresh() }

  // Cancel queued writes and refresh immediately on USB/HID hotplug.
  Connections {
    target: Commons.InputDevices
    function onChanged() {
      root.queuedAction = null
      root.optimisticDpi = -1
      root.refresh()
    }
  }

  // Keep bar tooltip & battery synced; pause background polls while dragging or busy.
  Timer { interval: 60000; running: !root.busy; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }
  Timer { interval: 15000; running: root.opened && !root.busy; repeat: true; onTriggered: root.refresh() }

  Process {
    id: statusProc
    command: root.cli.concat(["status", "--json"])
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateStatus(text) }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      if (code !== 0 && !root.status) root.error = strings.t("hint.noCli")
    }
  }

  Process {
    id: actionProc
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var t = String(text || "").trim()
        if (t !== "") {
          root.error = Model.sanitizeText(t.replace(/^atk-a9-ctl:\s*/, ""))
          root.preserveActionError = true
        }
      }
    }
    onExited: function(code, exitStatus) {
      var ok = (code === 0 && exitStatus === 0)
      if (!ok) {
        // Drop queued writes, lock target until explicit refresh, and re-probe.
        root.queuedAction = null
        root.optimisticDpi = -1
        root.selectionStale = true
        root.preserveActionError = true
        root.busy = false
        root.refresh()
        return
      }
      if (root.queuedAction) {
        var nextItem = root.queuedAction
        root.queuedAction = null
        if (root.sameBinding(nextItem.binding, root.targetArgs())) {
          actionProc.command = root.cli.concat(nextItem.binding, nextItem.args)
          actionProc.running = true
          return
        }
        root.error = strings.t("hint.deviceChanged")
        root.preserveActionError = true
      }
      root.busy = false
      root.refresh()
    }
  }

  Process {
    id: grantProc
    // Installs only the fixed, reviewed rule content below (never reading from
    // the user-writable plugin checkout), refuses to overwrite a differing
    // pre-existing rule, and triggers only matching control hidraw nodes.
    command: ["pkexec", "sh", "-eu", "-c",
      "TARGET=/etc/udev/rules.d/70-atk-a9.rules\n" +
      "TMP=$(mktemp /etc/udev/rules.d/.70-atk-a9.rules.XXXXXX)\n" +
      "trap 'rm -f \"$TMP\"' EXIT\n" +
      "cat > \"$TMP\" <<'EOF'\n" +
      "# ATK Dragonfly A9 / compatible NearLink receivers — control interface (01) only\n" +
      "SUBSYSTEM==\"hidraw\", ENV{ID_VENDOR_ID}==\"373b\", ENV{ID_MODEL_ID}==\"10c9\", ENV{ID_USB_INTERFACE_NUM}==\"01\", TAG+=\"uaccess\", MODE=\"0660\"\n" +
      "SUBSYSTEM==\"hidraw\", ENV{ID_VENDOR_ID}==\"373b\", ENV{ID_MODEL_ID}==\"1216\", ENV{ID_USB_INTERFACE_NUM}==\"01\", TAG+=\"uaccess\", MODE=\"0660\"\n" +
      "SUBSYSTEM==\"hidraw\", ENV{ID_VENDOR_ID}==\"373b\", ENV{ID_MODEL_ID}==\"1085\", ENV{ID_USB_INTERFACE_NUM}==\"01\", TAG+=\"uaccess\", MODE=\"0660\"\n" +
      "SUBSYSTEM==\"hidraw\", ENV{ID_VENDOR_ID}==\"373b\", ENV{ID_MODEL_ID}==\"11a9\", ENV{ID_USB_INTERFACE_NUM}==\"01\", TAG+=\"uaccess\", MODE=\"0660\"\n" +
      "SUBSYSTEM==\"hidraw\", ENV{ID_VENDOR_ID}==\"373b\", ENV{ID_MODEL_ID}==\"11d9\", ENV{ID_USB_INTERFACE_NUM}==\"01\", TAG+=\"uaccess\", MODE=\"0660\"\n" +
      "SUBSYSTEM==\"hidraw\", ENV{ID_VENDOR_ID}==\"373b\", ENV{ID_MODEL_ID}==\"11f4\", ENV{ID_USB_INTERFACE_NUM}==\"01\", TAG+=\"uaccess\", MODE=\"0660\"\n" +
      "EOF\n" +
      "chmod 0644 \"$TMP\"\n" +
      "if [ -e \"$TARGET\" ]; then\n" +
      "  if ! cmp -s \"$TARGET\" \"$TMP\"; then\n" +
      "    echo \"Existing $TARGET differs; refusing to overwrite.\" >&2\n" +
      "    exit 1\n" +
      "  fi\n" +
      "else\n" +
      "  mv \"$TMP\" \"$TARGET\"\n" +
      "fi\n" +
      "udevadm control --reload-rules\n" +
      "for h in /sys/class/hidraw/hidraw*; do\n" +
      "  [ -e \"$h/device/uevent\" ] || continue\n" +
      "  iface=$(readlink -f \"$h/device\")\n" +
      "  while [ \"$iface\" != \"/\" ] && [ ! -f \"$iface/bInterfaceNumber\" ]; do iface=$(dirname \"$iface\"); done\n" +
      "  [ -f \"$iface/bInterfaceNumber\" ] || continue\n" +
      "  [ \"$(cat \"$iface/bInterfaceNumber\")\" = \"01\" ] || continue\n" +
      "  dev=$(dirname \"$iface\")\n" +
      "  [ \"$(cat \"$dev/idVendor\" 2>/dev/null)\" = \"373b\" ] || continue\n" +
      "  pid=$(cat \"$dev/idProduct\" 2>/dev/null)\n" +
      "  case \"$pid\" in 10c9|1216|1085|11a9|11d9|11f4) udevadm trigger --subsystem-match=hidraw --sysname-match=\"$(basename \"$h\")\" ;; esac\n" +
      "done"]
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var t = String(text || "").trim()
        if (t !== "") root.error = Model.sanitizeText(t)
      }
    }
    onExited: function(code) {
      root.busy = false
      if (code === 0) root.error = strings.t("hint.granted")
      root.refresh()
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.isCharging ? "󰂄" : (root.online ? "󰍽" : "󰍾")
    opacity: root.online ? 1.0 : 0.45
    labelText: (!vertical && root.isCharging && root.showBattery) ? Commons.I18n.formatNumber(Math.round(root.batteryFraction * 100)) + "%" : ""
    tooltipText: root.barTooltip
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        if (root.writable && root.stages.length > 1) root.cycleStage()
        else root.refresh()
        return
      }
      root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(410))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      property int liveSliderDpi: dpiSlider.dragging
        ? Model.clampDpi(dpiSlider.liveValue, root.dpiMin, root.dpiMax, root.dpiStep)
        : 0
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(10)

        // ---------- Hero ----------
        Item {
          width: parent.width
          implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, heroDpi.implicitHeight)

          Text {
            id: heroIcon
            textFormat: Text.PlainText
            text: Model.batteryIcon(root.status)
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.display
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
          }

          Column {
            id: heroLabels
            anchors.left: heroIcon.right
            anchors.leftMargin: Style.space(12)
            anchors.right: heroDpi.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Text {
              textFormat: Text.PlainText
              text: Model.sanitizeText(root.dev.model_name || strings.t("title"))
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
              width: parent.width
            }
            Text {
              textFormat: Text.PlainText
              text: root.statusSummary()
              color: root.dimForeground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 0.6
              elide: Text.ElideRight
              width: parent.width
            }
          }

          Column {
            id: heroDpi
            width: Style.space(104)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 0

            Text {
              textFormat: Text.PlainText
              text: root.online && root.effectiveDpi > 0
                ? Commons.I18n.formatNumber(
                    panel.loadedContent && panel.loadedContent.liveSliderDpi > 0
                      ? panel.loadedContent.liveSliderDpi
                      : root.effectiveDpi
                  )
                : "—"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.displayLarge
              font.bold: true
              anchors.right: parent.right
            }
            Text {
              textFormat: Text.PlainText
              text: "DPI"
              color: root.dimForeground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
              anchors.right: parent.right
            }
          }
        }

        // ---------- Battery bar (wireless) ----------
        Item {
          visible: root.showBattery
          width: parent.width
          implicitHeight: Style.space(6)
          Rectangle {
            id: barTrack
            anchors.fill: parent
            radius: height / 2
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12)
          }
          Rectangle {
            anchors.left: barTrack.left
            anchors.verticalCenter: barTrack.verticalCenter
            height: barTrack.height
            radius: barTrack.radius
            color: root.batteryFraction <= 0.2 ? Commons.Color.urgent : root.foreground
            width: Math.max(barTrack.height, barTrack.width * root.batteryFraction)
            Behavior on width { NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
          }
        }

        // ---------- Offline / read-only / permission notice ----------
        Text {
          visible: !root.connected || !root.online || !root.recognized
          width: parent.width
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: root.connected && !root.online
            ? strings.t("hint.asleep")
            : (root.online && !root.recognized
                ? ((root.status && root.status.error) ? Model.sanitizeText(root.status.error) : strings.t("hint.readOnly"))
                : ((root.status && root.status.error) ? Model.sanitizeText(root.status.error) : strings.t("hint.notConnected")))
          color: root.dimForeground
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        Button {
          visible: root.permissionDenied
          width: parent.width
          iconText: "󰌾"
          text: strings.t("hint.grantAccess")
          fontSize: Style.font.bodySmall
          foreground: root.foreground
          fontFamily: root.fontFamily
          bordered: true
          enabled: !root.busy
          onClicked: root.grantAccess()
        }

        // ---------- Tab switcher ----------
        Row {
          visible: !!root.cfg && root.writable
          width: parent.width
          spacing: Style.space(6)
          readonly property real cellWidth: (width - spacing) / 2

          Button {
            width: parent.cellWidth
            iconText: "󰒓"
            text: strings.t("tab.settings")
            fontSize: Style.font.bodySmall
            foreground: root.foreground
            fontFamily: root.fontFamily
            bordered: true
            active: root.activeTab === "settings"
            onClicked: root.activeTab = "settings"
          }
          Button {
            width: parent.cellWidth
            iconText: "󰍽"
            text: strings.t("tab.buttons")
            fontSize: Style.font.bodySmall
            foreground: root.foreground
            fontFamily: root.fontFamily
            bordered: true
            active: root.activeTab === "buttons"
            onClicked: root.activeTab = "buttons"
          }
        }

        PanelSeparator { foreground: root.foreground; visible: !!root.cfg && root.writable }

        // ============================================================
        // TAB 1: SETTINGS (DPI, Polling, Sensor, Power & Lighting)
        // ============================================================
        Column {
          width: parent.width
          spacing: Style.space(9)
          visible: !!root.cfg && root.writable && root.activeTab === "settings"

          // ---------- DPI stages ----------
          Item {
            width: parent.width
            implicitHeight: dpiHeader.implicitHeight
            PanelSectionHeader {
              id: dpiHeader
              text: strings.t("section.dpi")
              foreground: root.foreground
              fontFamily: root.fontFamily
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
            }
            Row {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(4)
              PanelActionButton {
                iconText: "󰍴"
                tooltipText: strings.t("dpi.remove")
                foreground: root.foreground
                fontFamily: root.fontFamily
                enabled: root.stages.length > 1 && !root.busy
                opacity: enabled ? 1 : 0.35
                onClicked: root.removeStage()
              }
              PanelActionButton {
                iconText: "󰐕"
                tooltipText: strings.t("dpi.add")
                foreground: root.foreground
                fontFamily: root.fontFamily
                enabled: root.stages.length < root.maxStages && !root.busy
                opacity: enabled ? 1 : 0.35
                onClicked: root.addStage()
              }
            }
          }

          Grid {
            id: stageGrid
            width: parent.width
            columns: root.stages.length <= 4 ? Math.max(1, root.stages.length) : 4
            spacing: Style.space(6)
            readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

            Repeater {
              model: root.stages.length
              Button {
                required property int index
                readonly property int stageDpi: (index < root.stages.length) ? Number(root.stages[index]) : 0
                width: stageGrid.cellWidth
                text: Commons.I18n.formatNumber(stageDpi)
                fontSize: Style.font.bodySmall
                foreground: root.foreground
                fontFamily: root.fontFamily
                horizontalPadding: Style.space(4)
                verticalPadding: Style.spacing.controlPaddingY
                bordered: true
                active: root.activeStage === index + 1
                onClicked: root.selectStage(index + 1)

                Rectangle {
                  visible: index < root.stageColors.length
                  width: Style.space(6)
                  height: Style.space(6)
                  radius: width / 2
                  color: (index < root.stageColors.length && root.stageColors[index]) ? root.stageColors[index] : "transparent"
                  anchors.top: parent.top
                  anchors.right: parent.right
                  anchors.margins: Style.space(4)
                }
              }
            }
          }

          // DPI slider + -50 / +50 fine adjustment
          Item {
            width: parent.width
            implicitHeight: Math.max(dpiSlider.implicitHeight, nudgeRow.implicitHeight)
            visible: root.activeStage > 0

            PanelSlider {
              id: dpiSlider
              bar: root.bar
              anchors.left: parent.left
              anchors.right: nudgeRow.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              minimum: root.dpiMin
              maximum: root.dpiMax
              step: root.dpiStep
              integer: true
              value: root.effectiveDpi
              onReleased: function(v) { root.setStageDpi(root.activeStage, v) }
            }

            Row {
              id: nudgeRow
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              PanelActionButton {
                iconText: "󰍴"
                foreground: root.foreground
                fontFamily: root.fontFamily
                enabled: root.effectiveDpi > root.dpiMin
                opacity: enabled ? 1 : 0.35
                onClicked: root.setStageDpi(root.activeStage, root.effectiveDpi - root.dpiStep)
              }
              Text {
                textFormat: Text.PlainText
                text: Commons.I18n.formatNumber(
                  dpiSlider.dragging
                    ? Model.clampDpi(dpiSlider.liveValue, root.dpiMin, root.dpiMax, root.dpiStep)
                    : root.effectiveDpi
                )
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                width: Style.space(52)
                horizontalAlignment: Text.AlignHCenter
                anchors.verticalCenter: parent.verticalCenter
              }
              PanelActionButton {
                iconText: "󰐕"
                foreground: root.foreground
                fontFamily: root.fontFamily
                enabled: root.effectiveDpi < root.dpiMax
                opacity: enabled ? 1 : 0.35
                onClicked: root.setStageDpi(root.activeStage, root.effectiveDpi + root.dpiStep)
              }
            }
          }

          // Stage color swatches
          SettingRow {
            visible: root.stageColors.length > 0 && root.activeStage > 0
            label: strings.t("dpi.color")
            Row {
              spacing: Style.space(6)
              Repeater {
                model: Model.STAGE_COLORS.length
                Rectangle {
                  required property int index
                  readonly property string hex: Model.STAGE_COLORS[index]
                  readonly property string currentColor: (root.activeStage > 0 && root.activeStage <= root.stageColors.length)
                    ? String(root.stageColors[root.activeStage - 1]).toLowerCase() : ""
                  readonly property bool selected: currentColor === hex.toLowerCase()
                  width: Style.space(16)
                  height: Style.space(16)
                  radius: width / 2
                  color: hex
                  border.width: selected ? 2 : 1
                  border.color: selected ? root.foreground : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.35)
                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.setStageColor(root.activeStage, hex)
                  }
                }
              }
            }
          }

          // ---------- Polling rate ----------
          PanelSectionHeader {
            text: strings.t("section.polling")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Row {
            id: rateRow
            width: parent.width
            spacing: Style.space(6)
            readonly property real cellWidth: (width - spacing * Math.max(0, root.supportedRates.length - 1)) / Math.max(1, root.supportedRates.length)
            Repeater {
              model: root.supportedRates.length
              Button {
                required property int index
                readonly property int hz: (index < root.supportedRates.length) ? Number(root.supportedRates[index]) : 1000
                width: rateRow.cellWidth
                text: Commons.I18n.formatNumber(hz) + " Hz"
                fontSize: Style.font.bodySmall
                foreground: root.foreground
                fontFamily: root.fontFamily
                horizontalPadding: Style.space(4)
                verticalPadding: Style.spacing.controlPaddingY
                bordered: true
                active: !!root.cfg && Number(root.cfg.rate) === hz
                onClicked: root.setRate(hz)
              }
            }
          }

          // ---------- Sensor & Performance ----------
          PanelSectionHeader {
            text: strings.t("section.sensor")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          SettingRow {
            visible: root.cfg && root.cfg.sensor_mode !== null && root.cfg.sensor_mode !== undefined
            label: strings.t("sensor.mode")
            Row {
              spacing: Style.space(6)
              Button {
                text: strings.t("sensor.basic")
                fontSize: Style.font.bodySmall
                foreground: root.foreground
                fontFamily: root.fontFamily
                bordered: true
                active: !!(root.cfg && Number(root.cfg.sensor_mode) === 0)
                onClicked: root.setSensorMode(0)
              }
              Button {
                text: strings.t("sensor.competitive")
                fontSize: Style.font.bodySmall
                foreground: root.foreground
                fontFamily: root.fontFamily
                bordered: true
                active: !!(root.cfg && Number(root.cfg.sensor_mode) >= 1)
                onClicked: root.setSensorMode(1)
              }
            }
          }

          SettingRow {
            label: strings.t("sensor.lod")
            Row {
              spacing: Style.space(6)
              Repeater {
                model: 3
                Button {
                  required property int index
                  readonly property string lodVal: ["0.7", "1.0", "2.0"][index]
                  text: lodVal + " mm"
                  fontSize: Style.font.bodySmall
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  bordered: true
                  active: !!root.cfg && Number(root.cfg.lod_mm).toFixed(1) === lodVal
                  onClicked: root.setLod(lodVal)
                }
              }
            }
          }

          Row {
            id: flagRow
            width: parent.width
            spacing: Style.space(6)
            readonly property real cellWidth: (width - spacing * 2) / 3

            Button {
              width: flagRow.cellWidth
              text: strings.t("sensor.motionSync")
              fontSize: Style.font.bodySmall
              foreground: root.foreground
              fontFamily: root.fontFamily
              horizontalPadding: Style.space(4)
              bordered: true
              active: !!(root.cfg && root.cfg.motion_sync)
              onClicked: root.setFlag("motion-sync", !(root.cfg && root.cfg.motion_sync))
            }
            Button {
              width: flagRow.cellWidth
              text: strings.t("sensor.ripple")
              fontSize: Style.font.bodySmall
              foreground: root.foreground
              fontFamily: root.fontFamily
              horizontalPadding: Style.space(4)
              bordered: true
              active: !!(root.cfg && root.cfg.ripple)
              onClicked: root.setFlag("ripple", !(root.cfg && root.cfg.ripple))
            }
            Button {
              width: flagRow.cellWidth
              text: strings.t("sensor.angleSnap")
              fontSize: Style.font.bodySmall
              foreground: root.foreground
              fontFamily: root.fontFamily
              horizontalPadding: Style.space(4)
              bordered: true
              active: !!(root.cfg && root.cfg.angle_snap)
              onClicked: root.setFlag("angle-snap", !(root.cfg && root.cfg.angle_snap))
            }
          }

          // ---------- Power & Lighting ----------
          SettingRow {
            label: strings.t("power.sleep")
            Dropdown {
              width: Style.spacing.dropdownWidth
              showLabel: false
              fontFamily: root.fontFamily
              options: Model.sleepOptions(strings.t("unit.sec"), strings.t("unit.min"))
              value: root.cfg ? String(root.cfg.sleep_seconds) : ""
              onChanged: function(v) {
                if (root.cfg && v !== String(root.cfg.sleep_seconds)) root.setSleep(v)
              }
            }
          }

          SettingRow {
            label: strings.t("power.debounce")
            Dropdown {
              width: Style.spacing.dropdownWidth
              showLabel: false
              fontFamily: root.fontFamily
              options: Model.debounceOptions()
              value: root.cfg ? String(root.cfg.debounce_ms) : ""
              onChanged: function(v) {
                if (root.cfg && v !== String(root.cfg.debounce_ms)) root.setDebounce(v)
              }
            }
          }

          SettingRow {
            label: strings.t("power.led")
            Row {
              spacing: Style.space(6)
              Repeater {
                model: 3
                Button {
                  required property int index
                  readonly property string modeKey: ["off", "steady", "breathing"][index]
                  readonly property int modeNum: [0, 1, 2][index]
                  text: strings.t("led." + modeKey)
                  fontSize: Style.font.bodySmall
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  bordered: true
                  active: !!(root.cfg && root.cfg.led && Number(root.cfg.led.mode) === modeNum)
                  onClicked: root.setLedMode(modeKey)
                }
              }
            }
          }
        }

        // ============================================================
        // TAB 2: BUTTONS
        // ============================================================
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: !!root.cfg && root.writable && root.activeTab === "buttons"

          PanelSectionHeader {
            text: strings.t("section.buttons")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Repeater {
            model: root.buttonsList.length
            SettingRow {
              required property int index
              readonly property var btn: (index < root.buttonsList.length) ? root.buttonsList[index] : ({ id: index + 1, action_id: "", action_label: "" })
              label: strings.t("btn." + btn.id)
              Dropdown {
                width: Style.spacing.dropdownWidth
                showLabel: false
                fontFamily: root.fontFamily
                options: {
                  var base = [
                    { value: "left", label: strings.t("act.left") },
                    { value: "right", label: strings.t("act.right") },
                    { value: "middle", label: strings.t("act.middle") },
                    { value: "back", label: strings.t("act.back") },
                    { value: "forward", label: strings.t("act.forward") },
                    { value: "dpi_cycle", label: strings.t("act.dpi_cycle") },
                    { value: "dpi_up", label: strings.t("act.dpi_up") },
                    { value: "dpi_down", label: strings.t("act.dpi_down") },
                    { value: "disabled", label: strings.t("act.disabled") }
                  ]
                  var cur = String(btn.action_id || "")
                  if (cur !== "" && !base.some(function(o) { return o.value === cur })) {
                    base.push({ value: cur, label: Model.sanitizeText(btn.action_label || cur) })
                  }
                  return base
                }
                value: String(btn.action_id || "")
                onChanged: function(v) {
                  if (v !== String(btn.action_id || "")) root.setKey(btn.id, v)
                }
              }
            }
          }
        }

        PanelSeparator { foreground: root.foreground }

        // ---------- Footer ----------
        Row {
          width: parent.width
          spacing: Style.space(6)
          readonly property bool showReset: !!root.cfg && root.writable && root.activeTab === "buttons"
          readonly property real cellWidth: showReset ? (width - spacing) / 2 : width

          Button {
            width: parent.cellWidth
            iconText: "󰑓"
            text: strings.t("footer.refresh")
            fontSize: Style.font.bodySmall
            foreground: root.foreground
            fontFamily: root.fontFamily
            bordered: true
            enabled: !root.busy
            onClicked: root.explicitRefresh()
          }

          Button {
            visible: parent.showReset
            width: parent.cellWidth
            iconText: "󰁯"
            text: root.pendingArmed === "reset" ? strings.t("footer.confirmReset") : strings.t("footer.resetButtons")
            fontSize: Style.font.bodySmall
            foreground: root.foreground
            fontFamily: root.fontFamily
            bordered: true
            active: root.pendingArmed === "reset"
            enabled: !root.busy
            onClicked: root.resetButtons()
          }
        }

        Text {
          visible: root.error !== ""
          width: parent.width
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: root.error
          color: Commons.Color.urgent
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }
  }

  component SettingRow: Item {
    id: settingRow
    property string label: ""
    default property alias control: controlSlot.children
    width: parent ? parent.width : 0
    implicitHeight: Math.max(settingLabel.implicitHeight, controlSlot.childrenRect.height)

    Text {
      id: settingLabel
      textFormat: Text.PlainText
      text: settingRow.label
      color: root.foreground
      opacity: 0.78
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      anchors.left: parent.left
      anchors.right: controlSlot.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      elide: Text.ElideRight
    }
    Item {
      id: controlSlot
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: childrenRect.width
      height: childrenRect.height
    }
  }
}
