import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "StartupStore.js" as Store

Panel {
  id: root
  moduleName: "io.github.theju-bot.startup-apps"
  ipcTarget: "io.github.theju-bot.startup-apps"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null

  readonly property var barIdentity: hostWidget || root
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color accent: Commons.Color.accent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property color hoverFill: Style.hoverFillFor(foreground, accent)
  readonly property color selectedFill: Style.selectedFillFor(foreground, accent)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property string ctlScript: localPath(Qt.resolvedUrl("bin/startup-apps-ctl"))

  readonly property var managedApps: hostWidget && Array.isArray(hostWidget.managedApps)
    ? hostWidget.managedApps : []
  readonly property var manualApps: hostWidget && Array.isArray(hostWidget.manualApps)
    ? hostWidget.manualApps : []
  readonly property var monitors: hostWidget && Array.isArray(hostWidget.monitors)
    ? hostWidget.monitors : []
  readonly property bool statusLoaded: hostWidget ? hostWidget.statusLoaded === true : false
  readonly property bool statusLoading: hostWidget ? hostWidget.statusLoading === true : false
  readonly property string statusError: hostWidget ? String(hostWidget.statusError || "") : ""
  readonly property int activeCount: hostWidget ? Number(hostWidget.activeCount || 0) : 0

  property bool busy: false
  property string activeOp: ""
  property string actionStderr: ""
  property string errorBannerKey: ""
  property string errorBannerArg: ""
  property string errorBannerRaw: ""
  property string infoBannerKey: ""
  property var undoSnapshot: null
  property var pendingUndoOnSuccess: null
  property bool pendingRestoreUndoOnSuccess: false
  property bool closeEditorOnSuccess: false

  readonly property string errorBanner: errorBannerRaw !== ""
    ? errorBannerRaw
    : (errorBannerKey !== ""
      ? (errorBannerArg !== "" ? strings.t(errorBannerKey).arg(errorBannerArg) : strings.t(errorBannerKey))
      : "")
  readonly property string infoBanner: infoBannerKey !== "" ? strings.t(infoBannerKey) : ""

  // Add / Edit form state
  property bool editing: false
  property int editIndex: -1
  property string formId: ""
  property string formKind: "desktop"
  property string formDesktopId: ""
  property string formName: ""
  property string formIcon: ""
  property string formCommand: ""
  property bool formRunInTerminal: false
  property string formWorkspace: ""
  property string formMonitor: ""
  property bool formSilent: false
  property bool formFloating: false
  property bool formEnabled: true
  property string appSearchQuery: ""
  property string formValidationError: ""

  readonly property bool hasFocusedInput: appSearchField.activeFocus
    || customNameField.activeFocus
    || customCommandField.activeFocus

  readonly property var filteredDesktopApps: {
    var entries = DesktopEntries.applications.values || []
    var revision = entries.length
    if (revision < 0) return []
    return Store.buildSortedDesktopApps(entries, root.appSearchQuery)
  }

  readonly property var workspaceChoices: {
    var _lang = strings.strings
    return buildWorkspaceChoices(formWorkspace)
  }
  readonly property var monitorChoices: {
    var _lang = strings.strings
    return buildMonitorChoices(monitors, formMonitor)
  }
  readonly property string effectiveError: errorBanner !== "" ? errorBanner : statusError

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function localPath(url) {
    var value = String(url || "")
    if (value.indexOf("file://") === 0) value = value.substring(7)
    try { return decodeURIComponent(value) } catch (error) { return value }
  }

  function clamp(v, lo, hi) {
    return Math.max(lo, Math.min(hi, v))
  }

  function cloneAppsList(list) {
    try {
      return JSON.parse(JSON.stringify(Array.isArray(list) ? list : []))
    } catch (error) {
      return []
    }
  }

  function clearErrorBanner() {
    errorBannerKey = ""
    errorBannerArg = ""
    errorBannerRaw = ""
  }

  function setErrorBanner(key, arg, raw) {
    errorBannerKey = String(key || "")
    errorBannerArg = String(arg || "")
    errorBannerRaw = String(raw || "")
  }

  function buildWorkspaceChoices(currentWs) {
    var items = [{ label: strings.t("place.default"), value: "" }]
    for (var i = 1; i <= 10; i++) {
      items.push({ label: Commons.I18n.formatNumber(i), value: String(i) })
    }
    items.push({ label: strings.t("place.scratchpad"), value: "special:scratchpad" })

    var current = String(currentWs || "").trim()
    if (current !== "") {
      var found = false
      for (var j = 0; j < items.length; j++) {
        if (items[j].value === current) {
          found = true
          break
        }
      }
      if (!found) {
        items.push({ label: Store.workspaceLabel(current, strings.t), value: current })
      }
    }
    return items
  }

  function buildMonitorChoices(monitorList, currentMon) {
    var items = [{ label: strings.t("place.auto"), value: "" }]
    var seen = ({})
    if (Array.isArray(monitorList)) {
      for (var i = 0; i < monitorList.length; i++) {
        var m = monitorList[i]
        var name = typeof m === "string" ? m : String((m && m.name) || "")
        name = name.trim()
        if (name === "" || seen[name]) continue
        seen[name] = true
        items.push({ label: name, value: name })
      }
    }
    var current = String(currentMon || "").trim()
    if (current !== "" && !seen[current]) {
      items.push({ label: current, value: current })
    }
    return items
  }

  function resolveDesktopEntry(desktopId, fallbackName) {
    var id = String(desktopId || "").trim()
    if (id !== "") {
      var direct = DesktopEntries.byId(id)
      if (direct) return direct
      var heuristic = DesktopEntries.heuristicLookup(id)
      if (heuristic) return heuristic
    }
    var name = String(fallbackName || "").trim()
    if (name !== "") {
      return DesktopEntries.heuristicLookup(name)
    }
    return null
  }

  function resolveIconSource(iconValue, desktopId, fallbackName) {
    var raw = String(iconValue || "").trim()
    if (raw === "") {
      var entry = resolveDesktopEntry(desktopId, fallbackName)
      if (entry && entry.icon) raw = String(entry.icon).trim()
    }
    if (raw === "") return ""
    if (raw.indexOf("file://") === 0 || raw.indexOf("image://") === 0) return raw
    if (raw.charAt(0) === "/") return "file://" + encodeURI(raw)
    return Quickshell.iconPath(raw, true)
  }

  function refresh() {
    clearErrorBanner()
    if (hostWidget && typeof hostWidget.refreshStatus === "function") {
      hostWidget.refreshStatus()
    }
  }

  function open() {
    if (hostWidget && hostWidget.sessionLocked) return
    clearErrorBanner()
    infoBannerKey = ""
    editing = false
    root.controller.show()
    refresh()
  }

  function close() {
    appSearchField.focus = false
    customNameField.focus = false
    customCommandField.focus = false
    root.controller.hide()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function") {
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    }
    return false
  }

  function showInfo(key) {
    infoBannerKey = String(key || "")
    if (infoBannerKey !== "") infoTimer.restart()
    else infoTimer.stop()
  }

  function clearUndo() {
    undoTimer.stop()
    undoSnapshot = null
  }

  function openAddForm() {
    clearForm()
    editIndex = -1
    editing = true
    clearErrorBanner()
    Qt.callLater(function() {
      if (root.editing && root.formKind === "desktop") appSearchField.forceActiveFocus()
    })
  }

  function openEditForm(index, entry) {
    if (!entry) return
    editIndex = index
    formId = String(entry.id || "")
    formKind = String(entry.kind || "") === "custom" || String(entry.desktopId || "") === ""
      ? "custom"
      : "desktop"
    formDesktopId = String(entry.desktopId || "")
    formName = String(entry.name || "")
    formIcon = String(entry.icon || "")
    formCommand = String(entry.command || "")
    formRunInTerminal = entry.runInTerminal === true
    formWorkspace = String(entry.workspace || "")
    formMonitor = String(entry.monitor || "")
    formSilent = formWorkspace !== "" && entry.silent === true
    formFloating = entry.floating === true
    formEnabled = entry.enabled !== false
    appSearchQuery = formKind === "desktop" ? formName : ""
    appSearchField.text = appSearchQuery
    if (formKind === "custom") {
      customNameField.text = formName
      customCommandField.text = formCommand
    } else {
      customNameField.text = ""
      customCommandField.text = ""
    }
    formValidationError = ""
    clearErrorBanner()
    editing = true
  }

  function clearForm() {
    formId = ""
    formKind = "desktop"
    formDesktopId = ""
    formName = ""
    formIcon = ""
    formCommand = ""
    formRunInTerminal = false
    formWorkspace = ""
    formMonitor = ""
    formSilent = false
    formFloating = false
    formEnabled = true
    appSearchQuery = ""
    appSearchField.text = ""
    customNameField.text = ""
    customCommandField.text = ""
    formValidationError = ""
  }

  function cancelEditor() {
    editing = false
    formValidationError = ""
    clearErrorBanner()
    keyCatcher.forceActiveFocus()
  }

  function setFormKind(kind) {
    if (formKind === kind) return
    formKind = kind
    formValidationError = ""
    if (kind === "custom") {
      customNameField.text = formName
      customCommandField.text = formCommand
      Qt.callLater(function() {
        if (root.editing && root.formKind === "custom") customNameField.forceActiveFocus()
      })
    } else {
      Qt.callLater(function() {
        if (root.editing && root.formKind === "desktop") appSearchField.forceActiveFocus()
      })
    }
  }

  function selectDesktopApp(appItem) {
    if (!appItem) return
    formDesktopId = String(appItem.desktopId || "")
    formName = String(appItem.name || "")
    formIcon = String(appItem.icon || "")
    formCommand = String(appItem.command || "")
    formRunInTerminal = appItem.runInTerminal === true
    formValidationError = ""
  }

  function buildFormEntry() {
    var ws = String(formWorkspace || "").trim()
    return {
      id: formId !== "" ? formId : ("app-" + Date.now() + "-" + Math.floor(Math.random() * 10000)),
      kind: formKind,
      desktopId: formKind === "desktop" ? formDesktopId : "",
      name: formName.trim(),
      icon: formKind === "desktop" ? formIcon : "",
      command: formCommand.trim(),
      runInTerminal: formKind === "desktop" ? formRunInTerminal : false,
      workspace: ws,
      monitor: String(formMonitor || "").trim(),
      silent: ws !== "" && formSilent,
      floating: formFloating,
      enabled: formEnabled
    }
  }

  function submitForm() {
    if (busy) return
    formValidationError = ""

    if (formKind === "desktop") {
      if (formDesktopId.trim() === "") {
        formValidationError = strings.t("err.selectApp")
        return
      }
    } else {
      var check = Store.validateCustomEntry(formName, formCommand, strings.t)
      if (!check.ok) {
        formValidationError = String(check.error || strings.t("err.commandFailed"))
        return
      }
    }

    var nextApps = cloneAppsList(managedApps)
    var entry = buildFormEntry()
    if (editIndex >= 0 && editIndex < nextApps.length) {
      nextApps[editIndex] = entry
    } else {
      nextApps.push(entry)
    }

    clearUndo()
    closeEditorOnSuccess = true
    runCtl("save", { apps: nextApps })
  }

  function toggleManagedApp(index) {
    if (busy || index < 0 || index >= managedApps.length) return
    var nextApps = cloneAppsList(managedApps)
    nextApps[index].enabled = nextApps[index].enabled === false
    closeEditorOnSuccess = false
    runCtl("save", { apps: nextApps })
  }

  function deleteManagedApp(index) {
    if (busy || index < 0 || index >= managedApps.length) return
    var previous = cloneAppsList(managedApps)
    var removed = previous[index]
    var nextApps = cloneAppsList(managedApps)
    nextApps.splice(index, 1)

    pendingUndoOnSuccess = {
      apps: previous,
      deletedName: String((removed && (removed.name || removed.command)) || strings.t("panel.unnamed"))
    }
    closeEditorOnSuccess = false
    if (!runCtl("save", { apps: nextApps })) {
      pendingUndoOnSuccess = null
    }
  }

  function undoDelete() {
    if (busy || !undoSnapshot || !Array.isArray(undoSnapshot.apps)) return
    pendingRestoreUndoOnSuccess = true
    closeEditorOnSuccess = false
    if (!runCtl("save", { apps: undoSnapshot.apps })) {
      pendingRestoreUndoOnSuccess = false
    }
  }

  function adoptManualApp(entry) {
    if (busy || !entry) return
    clearUndo()
    closeEditorOnSuccess = false
    runCtl("adopt", {
      lineNumber: Number(entry.lineNumber || 0),
      rawLine: String(entry.rawLine || "")
    })
  }

  function removeManualApp(entry) {
    if (busy || !entry) return
    clearUndo()
    closeEditorOnSuccess = false
    runCtl("remove-manual", {
      lineNumber: Number(entry.lineNumber || 0),
      rawLine: String(entry.rawLine || "")
    })
  }

  function testLaunch(entry) {
    if (busy || !entry) return
    closeEditorOnSuccess = false
    runCtl("launch", entry)
  }

  function runCtl(op, payloadObj) {
    if (actionProcess.running) return false
    activeOp = op
    busy = true
    clearErrorBanner()
    actionStderr = ""
    var jsonPayload = JSON.stringify(payloadObj || {})
    actionProcess.command = [
      "sh",
      "-c",
      "printf '%s' \"$3\" | python3 \"$1\" \"$2\"",
      "startup-apps-ctl",
      ctlScript,
      op,
      jsonPayload
    ]
    actionProcess.running = true
    return true
  }

  function handleActionOutput(raw) {
    var op = activeOp
    try {
      var parsed = JSON.parse(String(raw || "{}"))
      if (parsed && parsed.ok === true) {
        if (op === "launch") {
          showInfo("panel.launchedInfo")
          return
        }
        if (hostWidget && typeof hostWidget.applyStatusPayload === "function") {
          hostWidget.applyStatusPayload(parsed, true)
        }
        if (pendingUndoOnSuccess) {
          undoSnapshot = pendingUndoOnSuccess
          pendingUndoOnSuccess = null
          undoTimer.restart()
        } else if (pendingRestoreUndoOnSuccess) {
          clearUndo()
          pendingRestoreUndoOnSuccess = false
          showInfo("panel.restoredInfo")
        }
        if (closeEditorOnSuccess) {
          closeEditorOnSuccess = false
          editing = false
          keyCatcher.forceActiveFocus()
        }
        return
      }
      if (parsed && parsed.error) setErrorBanner("", "", String(parsed.error))
      else setErrorBanner("err.commandFailed", "", "")
    } catch (error) {
      if (actionStderr !== "") setErrorBanner("", "", actionStderr)
      else setErrorBanner("err.invalidResponse", "", "")
    }
    pendingUndoOnSuccess = null
    pendingRestoreUndoOnSuccess = false
    closeEditorOnSuccess = false
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(450))
    contentHeight: panel.fittedContentHeight(
      topChrome.implicitHeight + Style.space(10) + (root.editing ? editorColumn.implicitHeight : listColumn.implicitHeight),
      Style.space(600)
    )

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: root.hasFocusedInput

      onMoveRequested: function(dx, dy) {
        if (dy === 0) return
        bodyFlick.contentY = root.clamp(
          bodyFlick.contentY + dy * Style.space(52),
          0,
          Math.max(0, bodyFlick.contentHeight - bodyFlick.height)
        )
      }
      onCloseRequested: {
        if (root.editing) root.cancelEditor()
        else root.close()
      }
      onTabRequested: function(direction) {
        if (!root.editing) root.switchPanel(direction)
      }
      onTextKey: function(text) {
        if (!root.editing && (text === "r" || text === "R")) root.refresh()
      }

      Column {
        id: topChrome
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Style.space(8)

        // ---------- Header (List mode) ----------
        Item {
          visible: !root.editing
          width: parent.width
          implicitHeight: Math.max(headerTitleRow.implicitHeight, headerActionsRow.implicitHeight)

          Row {
            id: headerTitleRow
            anchors.left: parent.left
            anchors.right: headerActionsRow.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(8)

            Text {
              textFormat: Text.PlainText
              anchors.verticalCenter: parent.verticalCenter
              // nf-md-rocket_launch, U+F14DE
              text: "\udb85\udcde"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.iconLarge
            }

            Text {
              textFormat: Text.PlainText
              anchors.verticalCenter: parent.verticalCenter
              text: strings.t("panel.title")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
            }

            BorderSurface {
              anchors.verticalCenter: parent.verticalCenter
              radius: Style.cornerRadius > 0 ? height / 2 : 0
              color: root.selectedFill
              borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
              implicitWidth: activeCountLabel.implicitWidth + Style.space(12)
              implicitHeight: activeCountLabel.implicitHeight + Style.space(4)

              Text {
                id: activeCountLabel
                anchors.centerIn: parent
                textFormat: Text.PlainText
                elide: Text.ElideRight
                text: strings.tn("panel.activeCount", root.activeCount).arg(Commons.I18n.formatNumber(root.activeCount))
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }
          }

          Row {
            id: headerActionsRow
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)

            PanelActionButton {
              anchors.verticalCenter: parent.verticalCenter
              // nf-md-refresh, U+F0450
              iconText: "\udb81\udc50"
              tooltipText: strings.t("panel.refresh")
              foreground: root.foreground
              fontFamily: root.fontFamily
              enabled: !root.busy && !root.statusLoading
              onClicked: root.refresh()
            }

            Button {
              anchors.verticalCenter: parent.verticalCenter
              // nf-md-plus, U+F0415
              iconText: "\udb81\udc15"
              text: strings.t("panel.addApp")
              bordered: true
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              verticalPadding: Style.space(4)
              horizontalPadding: Style.space(8)
              onClicked: root.openAddForm()
            }
          }
        }

        // ---------- Header (Editor mode) ----------
        Item {
          visible: root.editing
          width: parent.width
          implicitHeight: Math.max(backBtn.implicitHeight, editorTitleText.implicitHeight)

          PanelActionButton {
            id: backBtn
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            // nf-md-arrow_right (U+F0054) in RTL, nf-md-arrow_left (U+F004D) in LTR
            iconText: Commons.I18n.rightToLeft ? "\udb80\udc54" : "\udb80\udc4d"
            tooltipText: strings.t("panel.backToList")
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.cancelEditor()
          }

          Text {
            id: editorTitleText
            anchors.left: backBtn.right
            anchors.leftMargin: Style.space(8)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: root.editIndex >= 0 ? strings.t("panel.editTitle") : strings.t("panel.addTitle")
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
            font.bold: true
          }
        }

        // ---------- Error Banner ----------
        BorderSurface {
          visible: root.effectiveError !== ""
          width: parent.width
          radius: Style.cornerRadius
          color: Style.hoverFillFor(root.urgent, root.urgent)
          borderSpec: Border.controlSpec("normal", root.urgent, root.urgent)
          implicitHeight: errorBannerRow.implicitHeight + Style.space(12)

          Row {
            id: errorBannerRow
            anchors.fill: parent
            anchors.margins: Style.space(6)
            spacing: Style.space(6)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              // nf-md-alert, U+F0028
              text: "\udb80\udc28"
              color: root.urgent
              font.family: root.fontFamily
              font.pixelSize: Style.font.icon
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - Style.space(50)
              textFormat: Text.PlainText
              wrapMode: Text.WordWrap
              text: root.effectiveError
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            PanelActionButton {
              anchors.verticalCenter: parent.verticalCenter
              // nf-md-close, U+F0156
              iconText: "\udb80\udd56"
              tooltipText: strings.t("panel.dismiss")
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.clearErrorBanner()
            }
          }
        }

        // ---------- Inline Undo Banner ----------
        BorderSurface {
          visible: !root.editing && root.undoSnapshot !== null
          width: parent.width
          radius: Style.cornerRadius
          color: root.selectedFill
          borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
          implicitHeight: undoBannerRow.implicitHeight + Style.space(12)

          Item {
            id: undoBannerRow
            anchors.fill: parent
            anchors.margins: Style.space(6)
            implicitHeight: Math.max(undoText.implicitHeight, undoActions.implicitHeight)

            Text {
              id: undoText
              anchors.left: parent.left
              anchors.right: undoActions.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              elide: Text.ElideRight
              text: root.undoSnapshot
                ? strings.t("panel.removedBanner").arg(String(root.undoSnapshot.deletedName || ""))
                : ""
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Row {
              id: undoActions
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(4)

              Button {
                anchors.verticalCenter: parent.verticalCenter
                // nf-md-undo, U+F054C
                iconText: "\udb81\udd4c"
                text: strings.t("panel.undo")
                bordered: true
                foreground: root.foreground
                accent: root.accent
                fontFamily: root.fontFamily
                fontSize: Style.font.bodySmall
                verticalPadding: Style.space(3)
                horizontalPadding: Style.space(8)
                onClicked: root.undoDelete()
              }

              PanelActionButton {
                anchors.verticalCenter: parent.verticalCenter
                // nf-md-close, U+F0156
                iconText: "\udb80\udd56"
                tooltipText: strings.t("panel.dismiss")
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.clearUndo()
              }
            }
          }
        }

        // ---------- Info Banner ----------
        BorderSurface {
          visible: !root.editing && root.infoBanner !== ""
          width: parent.width
          radius: Style.cornerRadius
          color: root.hoverFill
          borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
          implicitHeight: infoText.implicitHeight + Style.space(10)

          Text {
            id: infoText
            anchors.fill: parent
            anchors.margins: Style.space(5)
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: root.infoBanner
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }
        }

        PanelSeparator { foreground: root.foreground }
      }

      Flickable {
        id: bodyFlick
        anchors.top: topChrome.bottom
        anchors.topMargin: Style.space(10)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        contentWidth: width
        contentHeight: root.editing ? editorColumn.implicitHeight : listColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        // ============================================================
        // LIST VIEW
        // ============================================================
        Column {
          id: listColumn
          visible: !root.editing
          width: bodyFlick.width
          spacing: Style.space(10)

          // Loading indicator on initial fetch
          Text {
            visible: !root.statusLoaded && root.statusLoading
            width: parent.width
            topPadding: Style.space(18)
            bottomPadding: Style.space(18)
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: strings.t("panel.loading")
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
          }

          // Empty state
          Column {
            visible: root.statusLoaded && root.managedApps.length === 0 && root.manualApps.length === 0
            width: parent.width
            topPadding: Style.space(16)
            bottomPadding: Style.space(16)
            spacing: Style.space(8)

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              textFormat: Text.PlainText
              // nf-md-rocket_launch, U+F14DE
              text: "\udb85\udcde"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              wrapMode: Text.WordWrap
              text: strings.t("panel.emptyTitle")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              width: parent.width - Style.space(24)
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              wrapMode: Text.WordWrap
              text: strings.t("panel.emptyBody")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Item {
              width: parent.width
              height: Style.space(4)
            }

            Button {
              anchors.horizontalCenter: parent.horizontalCenter
              // nf-md-plus, U+F0415
              iconText: "\udb81\udc15"
              text: strings.t("panel.emptyAddButton")
              bordered: true
              selected: true
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              onClicked: root.openAddForm()
            }
          }

          // Managed section
          PanelSectionHeader {
            visible: root.managedApps.length > 0
            width: parent.width
            text: strings.t("panel.managedHeader").arg(Commons.I18n.formatNumber(root.managedApps.length))
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Repeater {
            model: root.managedApps

            delegate: BorderSurface {
              id: managedRow
              required property var modelData
              required property int index

              readonly property bool entryEnabled: modelData.enabled !== false
              readonly property string placementText: {
                var _lang = strings.strings
                return Store.placementSummary(modelData, strings.t)
              }
              readonly property string defaultPlacementLabel: strings.t("place.default")
              readonly property string iconSource: root.resolveIconSource(modelData.icon, modelData.desktopId, modelData.name)

              width: listColumn.width
              radius: Style.cornerRadius
              color: rowHover.containsMouse ? root.hoverFill : Style.normalFillFor(root.foreground, root.accent)
              borderSpec: Border.controlSpec(rowHover.containsMouse ? "hover-cursor" : "normal", root.foreground, root.accent)
              implicitHeight: managedInner.implicitHeight + Style.space(14)

              MouseArea {
                id: rowHover
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
              }

              Item {
                id: managedInner
                anchors.fill: parent
                anchors.margins: Style.space(7)
                implicitHeight: Math.max(managedIconWrap.height, managedInfoCol.implicitHeight, managedControls.implicitHeight)

                Item {
                  id: managedIconWrap
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(28)
                  height: Style.space(28)
                  opacity: managedRow.entryEnabled ? 1.0 : 0.48

                  Image {
                    id: managedAppImage
                    anchors.fill: parent
                    source: managedRow.iconSource
                    sourceSize.width: width
                    sourceSize.height: height
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    asynchronous: true
                    visible: status === Image.Ready
                  }

                  Text {
                    anchors.centerIn: parent
                    visible: managedAppImage.status !== Image.Ready
                    textFormat: Text.PlainText
                    // nf-md-application, U+F0614
                    text: "\udb81\ude14"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.iconLarge
                  }
                }

                Column {
                  id: managedInfoCol
                  anchors.left: managedIconWrap.right
                  anchors.leftMargin: Style.space(8)
                  anchors.right: managedControls.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)
                  opacity: managedRow.entryEnabled ? 1.0 : 0.55

                  Row {
                    width: parent.width
                    spacing: Style.space(6)

                    Text {
                      id: managedNameText
                      anchors.verticalCenter: parent.verticalCenter
                      width: Math.min(implicitWidth, Math.max(Style.space(40), parent.width - placementBadge.width - Style.space(6)))
                      textFormat: Text.PlainText
                      elide: Text.ElideRight
                      text: String(managedRow.modelData.name || managedRow.modelData.command || strings.t("panel.unnamed"))
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                      font.bold: true
                    }

                    BorderSurface {
                      id: placementBadge
                      anchors.verticalCenter: parent.verticalCenter
                      radius: Style.cornerRadius > 0 ? Style.space(4) : 0
                      color: managedRow.placementText === managedRow.defaultPlacementLabel
                        ? Style.normalFillFor(root.foreground, root.accent)
                        : root.selectedFill
                      borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
                      width: Math.min(placementBadgeText.implicitWidth + Style.space(10), Math.max(Style.space(48), parent.width * 0.52))
                      height: placementBadgeText.implicitHeight + Style.space(4)

                      Text {
                        id: placementBadgeText
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, parent.width - Style.space(8))
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        text: managedRow.placementText
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                      }
                    }
                  }

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: {
                      var cmd = String(managedRow.modelData.command || managedRow.modelData.desktopId || "")
                      return managedRow.modelData.runInTerminal
                        ? strings.t("panel.terminalPrefix").arg(cmd)
                        : cmd
                    }
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }
                }

                Row {
                  id: managedControls
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)

                  ToggleSwitch {
                    anchors.verticalCenter: parent.verticalCenter
                    checked: managedRow.entryEnabled
                    busy: root.busy
                    trackHeight: Style.space(18)
                    cursorPad: Style.space(3)
                    foreground: root.foreground
                    accent: root.accent
                    onToggled: root.toggleManagedApp(managedRow.index)
                  }

                  PanelActionButton {
                    anchors.verticalCenter: parent.verticalCenter
                    // nf-md-play, U+F040A
                    iconText: "\udb81\udc0a"
                    tooltipText: strings.t("panel.testLaunch")
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    enabled: !root.busy
                    onClicked: root.testLaunch(managedRow.modelData)
                  }

                  PanelActionButton {
                    anchors.verticalCenter: parent.verticalCenter
                    // nf-md-pencil, U+F03EB
                    iconText: "\udb80\udfeb"
                    tooltipText: strings.t("panel.edit")
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    enabled: !root.busy
                    onClicked: root.openEditForm(managedRow.index, managedRow.modelData)
                  }

                  PanelActionButton {
                    anchors.verticalCenter: parent.verticalCenter
                    // nf-md-delete, U+F01B4
                    iconText: "\udb80\uddb4"
                    hoverColor: root.urgent
                    tooltipText: strings.t("panel.delete")
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    enabled: !root.busy
                    onClicked: root.deleteManagedApp(managedRow.index)
                  }
                }
              }
            }
          }

          PanelSeparator {
            visible: root.managedApps.length > 0 && root.manualApps.length > 0
            foreground: root.foreground
          }

          // Existing manual entries from autostart.lua
          PanelSectionHeader {
            visible: root.manualApps.length > 0
            width: parent.width
            text: strings.t("panel.manualHeader").arg(Commons.I18n.formatNumber(root.manualApps.length))
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Repeater {
            model: root.manualApps

            delegate: BorderSurface {
              id: manualRow
              required property var modelData
              required property int index

              readonly property string sourceBadge: String(modelData.source || "autostart.lua")
              readonly property string placementText: {
                var _lang = strings.strings
                return Store.placementSummary(modelData, strings.t)
              }
              readonly property string defaultPlacementLabel: strings.t("place.default")
              readonly property string iconSource: root.resolveIconSource("", modelData.command, modelData.name)

              width: listColumn.width
              radius: Style.cornerRadius
              color: manualHover.containsMouse ? root.hoverFill : Style.normalFillFor(root.foreground, root.accent)
              borderSpec: Border.controlSpec(manualHover.containsMouse ? "hover-cursor" : "normal", root.foreground, root.accent)
              implicitHeight: manualInner.implicitHeight + Style.space(14)

              MouseArea {
                id: manualHover
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
              }

              Item {
                id: manualInner
                anchors.fill: parent
                anchors.margins: Style.space(7)
                implicitHeight: Math.max(manualIconWrap.height, manualInfoCol.implicitHeight, manualControls.implicitHeight)

                Item {
                  id: manualIconWrap
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(28)
                  height: Style.space(28)

                  Image {
                    id: manualAppImage
                    anchors.fill: parent
                    source: manualRow.iconSource
                    sourceSize.width: width
                    sourceSize.height: height
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    asynchronous: true
                    visible: status === Image.Ready
                  }

                  Text {
                    anchors.centerIn: parent
                    visible: manualAppImage.status !== Image.Ready
                    textFormat: Text.PlainText
                    // nf-md-cog, U+F0493
                    text: "\udb81\udc93"
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.iconLarge
                  }
                }

                Column {
                  id: manualInfoCol
                  anchors.left: manualIconWrap.right
                  anchors.leftMargin: Style.space(8)
                  anchors.right: manualControls.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)

                  Row {
                    width: parent.width
                    spacing: Style.space(6)

                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Math.min(implicitWidth, Math.max(Style.space(40), parent.width - sourceBadgeRect.width - Style.space(6)))
                      textFormat: Text.PlainText
                      elide: Text.ElideRight
                      text: String(manualRow.modelData.name || manualRow.modelData.command || strings.t("panel.manualEntry"))
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                      font.bold: true
                    }

                    BorderSurface {
                      id: sourceBadgeRect
                      anchors.verticalCenter: parent.verticalCenter
                      radius: Style.cornerRadius > 0 ? Style.space(4) : 0
                      color: Style.normalFillFor(root.foreground, root.accent)
                      borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
                      width: sourceBadgeLabel.implicitWidth + Style.space(10)
                      height: sourceBadgeLabel.implicitHeight + Style.space(4)

                      Text {
                        id: sourceBadgeLabel
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        text: manualRow.sourceBadge
                        color: root.dim
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                      }
                    }
                  }

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: (manualRow.placementText !== manualRow.defaultPlacementLabel ? (manualRow.placementText + " · ") : "")
                      + String(manualRow.modelData.command || manualRow.modelData.rawLine || "")
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }
                }

                Row {
                  id: manualControls
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)

                  PanelActionButton {
                    anchors.verticalCenter: parent.verticalCenter
                    // nf-md-play, U+F040A
                    iconText: "\udb81\udc0a"
                    tooltipText: strings.t("panel.testLaunch")
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    enabled: !root.busy
                    onClicked: root.testLaunch(manualRow.modelData)
                  }

                  PanelActionButton {
                    anchors.verticalCenter: parent.verticalCenter
                    // nf-md-import, U+F02FA
                    iconText: "\udb80\udefa"
                    tooltipText: strings.t("panel.adopt")
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    enabled: !root.busy
                    onClicked: root.adoptManualApp(manualRow.modelData)
                  }

                  PanelActionButton {
                    anchors.verticalCenter: parent.verticalCenter
                    // nf-md-delete, U+F01B4
                    iconText: "\udb80\uddb4"
                    hoverColor: root.urgent
                    tooltipText: strings.t("panel.removeManual")
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    enabled: !root.busy
                    onClicked: root.removeManualApp(manualRow.modelData)
                  }
                }
              }
            }
          }
        }

        // ============================================================
        // ADD / EDIT VIEW
        // ============================================================
        Column {
          id: editorColumn
          visible: root.editing
          width: bodyFlick.width
          spacing: Style.space(10)

          // Mode switch: Installed App | Custom Command
          Row {
            width: parent.width
            spacing: Style.space(6)

            Button {
              width: (parent.width - Style.space(6)) / 2
              text: strings.t("editor.installedApp")
              bordered: true
              selected: root.formKind === "desktop"
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              onClicked: root.setFormKind("desktop")
            }

            Button {
              width: (parent.width - Style.space(6)) / 2
              text: strings.t("editor.customCommand")
              bordered: true
              selected: root.formKind === "custom"
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              onClicked: root.setFormKind("custom")
            }
          }

          // Installed App Picker
          Column {
            visible: root.formKind === "desktop"
            width: parent.width
            spacing: Style.space(8)

            TextField {
              id: appSearchField
              width: parent.width
              foreground: root.foreground
              accent: root.accent
              placeholderText: strings.t("editor.searchPlaceholder")
              onTextChanged: if (root.formKind === "desktop") root.appSearchQuery = text
              Keys.onEscapePressed: {
                keyCatcher.forceActiveFocus()
                root.cancelEditor()
              }
            }

            // Selected summary bar
            BorderSurface {
              visible: root.formDesktopId !== ""
              width: parent.width
              radius: Style.cornerRadius
              color: root.selectedFill
              borderSpec: Border.controlSpec("selected", root.foreground, root.accent)
              implicitHeight: selectedSummaryRow.implicitHeight + Style.space(10)

              Row {
                id: selectedSummaryRow
                anchors.fill: parent
                anchors.margins: Style.space(5)
                spacing: Style.space(8)

                Item {
                  width: Style.space(22)
                  height: Style.space(22)
                  anchors.verticalCenter: parent.verticalCenter

                  Image {
                    id: selectedAppImg
                    anchors.fill: parent
                    source: root.resolveIconSource(root.formIcon, root.formDesktopId, root.formName)
                    sourceSize.width: width
                    sourceSize.height: height
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    asynchronous: true
                    visible: status === Image.Ready
                  }

                  Text {
                    anchors.centerIn: parent
                    visible: selectedAppImg.status !== Image.Ready
                    textFormat: Text.PlainText
                    // nf-md-application, U+F0614
                    text: "\udb81\ude14"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.icon
                  }
                }

                Column {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width - Style.space(54)

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: root.formName
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                  }

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: root.formDesktopId
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  // nf-md-check, U+F012C
                  text: "\udb80\udd2c"
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.icon
                }
              }
            }

            // Scrollable installed apps list
            BorderSurface {
              width: parent.width
              radius: Style.cornerRadius
              color: Style.normalFillFor(root.foreground, root.accent)
              borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
              implicitHeight: root.filteredDesktopApps.length === 0
                ? emptySearchText.implicitHeight + Style.space(20)
                : Math.min(Style.space(180), Math.max(Style.space(80), desktopAppList.contentHeight + Style.space(8)))

              Text {
                id: emptySearchText
                visible: root.filteredDesktopApps.length === 0
                anchors.centerIn: parent
                width: parent.width - Style.space(16)
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                elide: Text.ElideRight
                text: strings.t("editor.noMatches")
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              ListView {
                id: desktopAppList
                visible: root.filteredDesktopApps.length > 0
                anchors.fill: parent
                anchors.margins: Style.space(4)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                spacing: Style.space(2)
                model: root.filteredDesktopApps
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                delegate: BorderSurface {
                  id: appPickerDelegate
                  required property var modelData
                  required property int index

                  readonly property bool isChosen: root.formDesktopId === String(modelData.desktopId || "")
                  readonly property string iconSource: root.resolveIconSource(modelData.icon, modelData.desktopId, modelData.name)

                  width: desktopAppList.width - Style.space(4)
                  implicitHeight: pickerRow.implicitHeight + Style.space(8)
                  radius: Style.cornerRadius
                  color: isChosen ? root.selectedFill : (pickerMouse.containsMouse ? root.hoverFill : "transparent")
                  borderSpec: isChosen
                    ? Border.controlSpec("selected", root.foreground, root.accent)
                    : (pickerMouse.containsMouse ? Border.controlSpec("hover-cursor", root.foreground, root.accent) : Border.none())

                  MouseArea {
                    id: pickerMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selectDesktopApp(appPickerDelegate.modelData)
                  }

                  Row {
                    id: pickerRow
                    anchors.fill: parent
                    anchors.margins: Style.space(4)
                    spacing: Style.space(8)

                    Item {
                      width: Style.space(22)
                      height: Style.space(22)
                      anchors.verticalCenter: parent.verticalCenter

                      Image {
                        id: pickerImg
                        anchors.fill: parent
                        source: appPickerDelegate.iconSource
                        sourceSize.width: width
                        sourceSize.height: height
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        asynchronous: true
                        visible: status === Image.Ready
                      }

                      Text {
                        anchors.centerIn: parent
                        visible: pickerImg.status !== Image.Ready
                        textFormat: Text.PlainText
                        // nf-md-application, U+F0614
                        text: "\udb81\ude14"
                        color: root.dim
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.icon
                      }
                    }

                    Column {
                      anchors.verticalCenter: parent.verticalCenter
                      width: parent.width - Style.space(46)

                      Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        text: String(appPickerDelegate.modelData.name || "")
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                        font.bold: appPickerDelegate.isChosen
                      }

                      Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        text: String(appPickerDelegate.modelData.subtext || appPickerDelegate.modelData.desktopId || "")
                        color: root.dim
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                      }
                    }

                    Text {
                      visible: appPickerDelegate.isChosen
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      // nf-md-check, U+F012C
                      text: "\udb80\udd2c"
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.icon
                    }
                  }
                }
              }
            }
          }

          // Custom Command Inputs
          Column {
            visible: root.formKind === "custom"
            width: parent.width
            spacing: Style.space(6)

            Text {
              textFormat: Text.PlainText
              text: strings.t("editor.nameLabel")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            TextField {
              id: customNameField
              width: parent.width
              foreground: root.foreground
              accent: root.accent
              placeholderText: strings.t("editor.namePlaceholder")
              onTextChanged: {
                if (root.formKind === "custom") {
                  root.formName = text
                  root.formValidationError = ""
                }
              }
              Keys.onEscapePressed: {
                keyCatcher.forceActiveFocus()
                root.cancelEditor()
              }
            }

            Text {
              textFormat: Text.PlainText
              text: strings.t("editor.commandLabel")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            TextField {
              id: customCommandField
              width: parent.width
              foreground: root.foreground
              accent: root.accent
              placeholderText: strings.t("editor.commandPlaceholder")
              onTextChanged: {
                if (root.formKind === "custom") {
                  root.formCommand = text
                  root.formValidationError = ""
                }
              }
              Keys.onEscapePressed: {
                keyCatcher.forceActiveFocus()
                root.cancelEditor()
              }
            }
          }

          // Inline Validation Error
          Text {
            visible: root.formValidationError !== ""
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            text: root.formValidationError
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          PanelSeparator { foreground: root.foreground }

          // Where to open section
          PanelSectionHeader {
            width: parent.width
            text: strings.t("editor.whereToOpen")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          // Workspace selector pills
          Column {
            width: parent.width
            spacing: Style.space(4)

            Text {
              textFormat: Text.PlainText
              text: strings.t("editor.workspace")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            Flow {
              width: parent.width
              spacing: Style.space(5)

              Repeater {
                model: root.workspaceChoices

                delegate: Button {
                  required property var modelData
                  text: String(modelData.label)
                  bordered: true
                  selected: root.formWorkspace === String(modelData.value)
                  foreground: root.foreground
                  accent: root.accent
                  fontFamily: root.fontFamily
                  fontSize: Style.font.bodySmall
                  horizontalPadding: Style.space(8)
                  verticalPadding: Style.space(4)
                  onClicked: {
                    root.formWorkspace = String(modelData.value)
                    if (root.formWorkspace === "") root.formSilent = false
                  }
                }
              }
            }
          }

          // Monitor selector pills
          Column {
            width: parent.width
            spacing: Style.space(4)

            Text {
              textFormat: Text.PlainText
              text: strings.t("editor.monitor")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            Flow {
              width: parent.width
              spacing: Style.space(5)

              Repeater {
                model: root.monitorChoices

                delegate: Button {
                  required property var modelData
                  text: String(modelData.label)
                  bordered: true
                  selected: root.formMonitor === String(modelData.value)
                  foreground: root.foreground
                  accent: root.accent
                  fontFamily: root.fontFamily
                  fontSize: Style.font.bodySmall
                  horizontalPadding: Style.space(8)
                  verticalPadding: Style.space(4)
                  onClicked: root.formMonitor = String(modelData.value)
                }
              }
            }
          }

          // Silent & Floating switches
          Column {
            width: parent.width
            spacing: Style.space(6)

            Item {
              width: parent.width
              implicitHeight: Math.max(silentLabelCol.implicitHeight, silentSwitch.implicitHeight)
              opacity: root.formWorkspace !== "" ? 1.0 : 0.45

              Column {
                id: silentLabelCol
                anchors.left: parent.left
                anchors.right: silentSwitch.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: strings.t("editor.silentTitle")
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: root.formWorkspace !== ""
                    ? strings.t("editor.silentEnabledHint")
                    : strings.t("editor.silentDisabledHint")
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }

              ToggleSwitch {
                id: silentSwitch
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                checked: root.formWorkspace !== "" && root.formSilent
                interactive: root.formWorkspace !== ""
                trackHeight: Style.space(18)
                cursorPad: Style.space(4)
                foreground: root.foreground
                accent: root.accent
                onToggled: if (root.formWorkspace !== "") root.formSilent = !root.formSilent
              }
            }

            Item {
              width: parent.width
              implicitHeight: Math.max(floatLabel.implicitHeight, floatSwitch.implicitHeight)

              Text {
                id: floatLabel
                anchors.left: parent.left
                anchors.right: floatSwitch.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                elide: Text.ElideRight
                text: strings.t("editor.floating")
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              ToggleSwitch {
                id: floatSwitch
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                checked: root.formFloating
                trackHeight: Style.space(18)
                cursorPad: Style.space(4)
                foreground: root.foreground
                accent: root.accent
                onToggled: root.formFloating = !root.formFloating
              }
            }
          }

          PanelSeparator { foreground: root.foreground }

          // Cancel + Save/Update
          Row {
            width: parent.width
            spacing: Style.space(8)

            Button {
              width: (parent.width - Style.space(8)) / 2
              text: strings.t("editor.cancel")
              bordered: true
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              onClicked: root.cancelEditor()
            }

            Button {
              width: (parent.width - Style.space(8)) / 2
              // nf-md-check, U+F012C
              iconText: "\udb80\udd2c"
              text: root.busy && root.activeOp === "save"
                ? strings.t("editor.saving")
                : (root.editIndex >= 0 ? strings.t("editor.update") : strings.t("editor.save"))
              bordered: true
              selected: true
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              onClicked: root.submitForm()
            }
          }
        }
      }
    }
  }

  Process {
    id: actionProcess

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.handleActionOutput(text)
    }

    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.actionStderr = String(text || "").trim()
    }

    onExited: function(exitCode) {
      root.busy = false
      if (exitCode !== 0 && root.errorBanner === "") {
        if (root.actionStderr !== "") {
          root.setErrorBanner("", "", root.actionStderr)
        } else {
          root.setErrorBanner("err.exitCode", Commons.I18n.formatNumber(exitCode), "")
        }
      }
      root.activeOp = ""
    }
  }

  Timer {
    id: undoTimer
    interval: 6000
    onTriggered: root.undoSnapshot = null
  }

  Timer {
    id: infoTimer
    interval: 2600
    onTriggered: root.infoBannerKey = ""
  }
}
