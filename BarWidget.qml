import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "io.github.theju-bot.startup-apps"

  readonly property color barForeground: bar ? bar.barForeground : Commons.Color.foreground
  readonly property bool acceptsUnderFullscreen: true
  readonly property bool barHidden: !!(bar && bar.barHidden)
  readonly property bool sessionLocked: !!(bar && bar.sessionLocked)
  readonly property bool fixedAtEnd: fixedEdge === "end"
  readonly property bool showCount: {
    var value = setting("showCount", false)
    return value === true || value === "true" || value === 1
  }
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property string ctlScript: localPath(Qt.resolvedUrl("bin/startup-apps-ctl"))

  property var managedApps: []
  property var manualApps: []
  property var monitors: []
  property var workspaces: []
  property bool statusLoaded: false
  property bool statusLoading: false
  property string statusErrorKey: ""
  property string statusErrorArg: ""
  property string statusErrorRaw: ""
  property string statusStderr: ""
  property bool refreshQueued: false

  readonly property string statusError: statusErrorRaw !== ""
    ? statusErrorRaw
    : (statusErrorKey !== ""
      ? (statusErrorArg !== "" ? strings.t(statusErrorKey).arg(statusErrorArg) : strings.t(statusErrorKey))
      : "")

  readonly property int enabledManagedCount: countEnabledManaged(managedApps)
  readonly property int manualCount: Array.isArray(manualApps) ? manualApps.length : 0
  readonly property int activeCount: enabledManagedCount + manualCount
  readonly property bool hasCountBadge: showCount && activeCount > 0

  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function localPath(url) {
    var value = String(url || "")
    if (value.indexOf("file://") === 0) value = value.substring(7)
    try { return decodeURIComponent(value) } catch (error) { return value }
  }

  function countEnabledManaged(list) {
    if (!Array.isArray(list)) return 0
    var count = 0
    for (var i = 0; i < list.length; i++) {
      var item = list[i]
      if (item && item.enabled !== false) count++
    }
    return count
  }

  function clearStatusError() {
    statusErrorKey = ""
    statusErrorArg = ""
    statusErrorRaw = ""
  }

  function setStatusError(key, arg, raw) {
    statusErrorKey = String(key || "")
    statusErrorArg = String(arg || "")
    statusErrorRaw = String(raw || "")
  }

  function buildTooltipText() {
    if (!statusLoaded) {
      return statusError !== ""
        ? strings.t("tooltip.titleWithError").arg(statusError)
        : strings.t("widget.title")
    }
    if (activeCount === 0) {
      return managedApps.length > 0
        ? strings.tn("tooltip.allDisabled", managedApps.length).arg(Commons.I18n.formatNumber(managedApps.length))
        : strings.t("tooltip.noneConfigured")
    }
    var enabledPart = enabledManagedCount > 0
      ? strings.tn("tooltip.enabled", enabledManagedCount).arg(Commons.I18n.formatNumber(enabledManagedCount))
      : ""
    var manualPart = manualCount > 0
      ? strings.tn("tooltip.manual", manualCount).arg(Commons.I18n.formatNumber(manualCount))
      : ""
    if (enabledPart !== "" && manualPart !== "") {
      return strings.t("tooltip.summaryTwo").arg(enabledPart).arg(manualPart)
    }
    return strings.t("tooltip.summary").arg(enabledPart !== "" ? enabledPart : manualPart)
  }

  function applyStatusPayload(parsed, broadcastPeers) {
    if (!parsed || typeof parsed !== "object") return
    managedApps = Array.isArray(parsed.apps) ? parsed.apps : []
    manualApps = Array.isArray(parsed.manualApps) ? parsed.manualApps : []
    monitors = Array.isArray(parsed.monitors) ? parsed.monitors : []
    workspaces = Array.isArray(parsed.workspaces) ? parsed.workspaces : []
    statusLoaded = true
    clearStatusError()

    if (broadcastPeers === true && bar && typeof bar.moduleWidgets === "function") {
      var peers = bar.moduleWidgets(moduleName)
      for (var i = 0; i < peers.length; i++) {
        var peer = peers[i]
        if (peer && peer !== root && typeof peer.applyStatusPayload === "function") {
          peer.applyStatusPayload(parsed, false)
        }
      }
    }
  }

  function handleStatusOutput(raw) {
    try {
      var parsed = JSON.parse(String(raw || "{}"))
      if (parsed && parsed.ok === true) {
        applyStatusPayload(parsed, false)
        return
      }
      if (parsed && parsed.error) setStatusError("", "", String(parsed.error))
      else setStatusError("err.readFailed", "", "")
    } catch (error) {
      setStatusError("err.invalidResponse", "", "")
    }
  }

  function refreshStatus() {
    if (statusProcess.running) {
      refreshQueued = true
      return
    }
    refreshQueued = false
    statusStderr = ""
    statusLoading = true
    statusProcess.running = true
  }

  function open() {
    if (sessionLocked) return
    if (panelLoader.item) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function toggle() {
    if (sessionLocked) return
    if (panelLoader.item) panelLoader.item.toggle()
  }

  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    target.bar = root.bar
    target.settings = root.settings
    target.anchorItem = button
    target.hostWidget = root
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()
  onUnderFullscreenChanged: if (underFullscreen) close()
  onBarHiddenChanged: if (barHidden) close()
  onSessionLockedChanged: if (sessionLocked) close()

  Component.onCompleted: refreshStatus()

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    fontFamily: root.fontFamily
    foreground: root.barForeground
    labelVisible: false
    hasVisualContent: true
    fixedWidth: root.vertical
      ? root.barSize
      : (root.hasCountBadge ? Math.max(Style.bar.iconSlot, horizontalContent.implicitWidth + Style.space(12)) : Style.bar.iconSlot)
    fixedHeight: root.vertical
      ? (root.hasCountBadge ? Math.max(Style.bar.iconSlot, verticalContent.implicitHeight + Style.space(8)) : Style.bar.iconSlot)
      : root.barSize
    tooltipText: root.buildTooltipText()

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) root.toggle()
    }

    Row {
      id: horizontalContent
      visible: !root.vertical
      anchors.centerIn: parent
      spacing: root.hasCountBadge ? Style.space(4) : 0
      scale: button.pressScale

      Text {
        visible: root.hasCountBadge && root.fixedAtEnd
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: Commons.I18n.formatNumber(root.activeCount)
        font.family: button.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        color: root.barForeground
        renderType: Text.NativeRendering
      }

      Item {
        width: Style.bar.iconCanvas
        height: Style.bar.iconCanvas
        anchors.verticalCenter: parent.verticalCenter

        OpticalGlyph {
          anchors.fill: parent
          // nf-md-rocket_launch, U+F14DE
          text: "\udb85\udcde"
          fontFamily: button.fontFamily
          fontSize: Style.bar.iconFont
          paintedSize: Style.bar.iconSize
          color: root.barForeground
        }
      }

      Text {
        visible: root.hasCountBadge && !root.fixedAtEnd
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: Commons.I18n.formatNumber(root.activeCount)
        font.family: button.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        color: root.barForeground
        renderType: Text.NativeRendering
      }
    }

    Column {
      id: verticalContent
      visible: root.vertical
      width: Math.min(root.barSize, button.width)
      anchors.centerIn: parent
      spacing: root.hasCountBadge ? Style.space(2) : 0
      scale: button.pressScale

      Text {
        visible: root.hasCountBadge && root.fixedAtEnd
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: Commons.I18n.formatNumber(root.activeCount)
        font.family: button.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        color: root.barForeground
        renderType: Text.NativeRendering
      }

      Item {
        width: Style.bar.iconCanvas
        height: Style.bar.iconCanvas
        anchors.horizontalCenter: parent.horizontalCenter

        OpticalGlyph {
          anchors.fill: parent
          // nf-md-rocket_launch, U+F14DE
          text: "\udb85\udcde"
          fontFamily: button.fontFamily
          fontSize: Style.bar.iconFont
          paintedSize: Style.bar.iconSize
          color: root.barForeground
        }
      }

      Text {
        visible: root.hasCountBadge && !root.fixedAtEnd
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: Commons.I18n.formatNumber(root.activeCount)
        font.family: button.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        color: root.barForeground
        renderType: Text.NativeRendering
      }
    }
  }

  Process {
    id: statusProcess
    command: ["python3", root.ctlScript, "status"]

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.handleStatusOutput(text)
    }

    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.statusStderr = String(text || "").trim()
    }

    onExited: function(exitCode) {
      root.statusLoading = false
      if (exitCode !== 0 && root.statusError === "") {
        if (root.statusStderr !== "") {
          root.setStatusError("", "", root.statusStderr)
        } else {
          root.setStatusError("err.exitCode", Commons.I18n.formatNumber(exitCode), "")
        }
      }
      if (root.refreshQueued) {
        Qt.callLater(root.refreshStatus)
      }
    }
  }
}
