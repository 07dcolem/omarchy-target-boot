import QtQuick
// ScrollBar is a Controls type. The alias keeps qs.Ui.Button as Button.
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Io
import qs.Commons
// Qt 6.12 defines Color, which hides the theme palette.
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Restart glyph in the bar. The popup lists firmware operating systems and,
// after a countdown, sets BootNext and reboots. Colors, type, and the popup
// surface all come from the shell theme the way the built-in panels do.
Panel {
  id: root

  moduleName: "io.github.07dcolem.target-boot"
  ipcTarget: "io.github.07dcolem.target-boot"
  manageIpc: false

  readonly property string cli: {
    var url = Qt.resolvedUrl("bin/target-boot").toString()
    if (url.indexOf("file://") === 0) url = url.substring(7)
    try { return decodeURIComponent(url) } catch (e) { return url }
  }
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.45)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property bool showInactive: setting("showInactive", false) === true
  readonly property var nameMap: Model.sanitizeNames(setting("names", null))
  readonly property var hiddenIds: Model.sanitizeHidden(setting("hidden", null))
  readonly property color hoverFill: Style.hoverFillFor(foreground, Commons.Color.accent)
  readonly property color selectedFill: Style.selectedFillFor(foreground, Commons.Color.accent)

  property var firmware: ({ ok: false, entries: [], bootCurrent: null, bootNext: null, bootOrder: [] })
  property string payloadText: ""
  property string errorText: ""
  // "" until the read-only helper check finishes. "stale" shows the fixed
  // reinstall commands. "unknown" is a quiet note. "ok" shows nothing.
  // The check does not gate the firmware list, and the script text is not
  // rendered: only ok, stale, or unknown is used.
  property string helperStatus: ""
  property string helperBuf: ""
  property int helperUsed: 0
  property bool helperOverflow: false
  property int helperGen: 0
  property int helperStartedGen: -1
  property int helperRunningGen: -1
  property int helperSettledGen: -1
  readonly property int helperDeadlineMs: Model.helperDeadlineMs()
  readonly property string helperInstallText:
      "plugin=~/.config/omarchy/plugins/io.github.07dcolem.target-boot\n"
      + "sudo install -d -o root -g root -m 0755 /usr/local/libexec/io.github.07dcolem.target-boot\n"
      + "sudo install -o root -g root -m 0755 \"$plugin/bin/supervise\" /usr/local/libexec/io.github.07dcolem.target-boot/supervise\n"
      + "sudo install -o root -g root -m 0755 \"$plugin/bin/arm-usb\" /usr/local/libexec/io.github.07dcolem.target-boot/arm-usb\n"
      + "sudo install -o root -g root -m 0644 \"$plugin/polkit/io.github.07dcolem.target-boot.policy\" /usr/share/polkit-1/actions/io.github.07dcolem.target-boot.policy"
  // The helper caps its own output. This ceiling is the shell-side stop,
  // measured in UTF-16 units, so a runaway child cannot fill the process.
  readonly property int outputCap: 262144
  // List is unprivileged. Reboot and clear wait for the password prompt.
  readonly property int listDeadlineMs: Model.listDeadlineMs()
  readonly property int actionDeadlineMs: Model.actionDeadlineMs()
  property int listGen: 0
  property int actionGen: 0
  property int clearGen: 0
  property int listStartedGen: -1
  property int actionStartedGen: -1
  property int clearStartedGen: -1
  property int listRunningGen: -1
  property int actionRunningGen: -1
  property int clearRunningGen: -1
  property int listSettledGen: -1
  property int actionSettledGen: -1
  property int clearSettledGen: -1
  property string listBuf: ""
  property string actionBuf: ""
  property string clearBuf: ""
  property int listUsed: 0
  property int actionUsed: 0
  property int clearUsed: 0
  property bool listOverflow: false
  property bool actionOverflow: false
  property bool clearOverflow: false
  // null copies that variable from the session when it is set. PATH is fixed
  // so a caller cannot put another directory in front of the helper.
  readonly property var sessionEnvironment: ({
    PATH: "/usr/bin:/bin",
    HOME: null,
    USER: null,
    LOGNAME: null,
    XDG_RUNTIME_DIR: null,
    XDG_CONFIG_HOME: null,
    DBUS_SESSION_BUS_ADDRESS: null,
    WAYLAND_DISPLAY: null,
    DISPLAY: null,
    XAUTHORITY: null,
    LANG: null,
    LC_ALL: null
  })
  property bool holdError: false
  property bool cursorActive: false
  property int selectedIndex: 0
  property bool cursorReady: false
  property bool actionFocused: false
  property bool showingHidden: false
  property string menuEntryId: ""
  property int menuAction: 0
  property string renamingId: ""
  property bool renameFieldActive: false
  property bool suppressActivate: false
  readonly property bool offerSeen: setting("offerSeen", false) === true
  property bool offering: false
  property string offerId: ""
  property string offerLabel: ""
  property string offerTyped: ""
  property int offerShown: 0
  property int offerChoice: 0
  // 0 is the start of the open. 1 is the settled menu.
  property real boot: 1
  readonly property real arrowScale: {
    if (boot < 0.34) return 0.28 + (boot / 0.34) * 0.56
    if (boot < 0.74) return 0.84 - ((boot - 0.34) / 0.4) * 0.4
    return 0.44
  }
  readonly property real arrowOpacity: {
    if (boot < 0.16) return boot / 0.16
    if (boot < 0.58) return 1
    if (boot < 0.9) return 1 - ((boot - 0.58) / 0.32) * 0.84
    return 0.16
  }
  readonly property real arrowTurn: {
    var t = Math.min(1, boot / 0.7)
    return (1 - Math.pow(1 - t, 3)) * 720
  }
  readonly property real listReveal: {
    var t = (boot - 0.48) / 0.42
    if (t <= 0) return 0
    if (t >= 1) return 1
    return t
  }

  property bool departing: false
  property int departChoice: 0
  property bool rushing: false
  property bool poofing: false
  property bool shiftHeld: false
  property bool enterRepeat: false
  property bool busy: false
  property bool committed: false
  property string departingId: ""
  property bool departingUsb: false
  property string departingLabel: ""
  property int countdown: Model.countdownStart()
  property int pendingCountdown: Model.countdownStart()
  property string shownLine: ""

  readonly property int poofInMs: Math.round(Model.poofMs() * 0.35)
  readonly property int poofOutMs: Model.poofMs() - poofInMs

  readonly property var visibleEntries: Model.visibleEntries(firmware, showInactive, hiddenIds)
  readonly property var hiddenEntries: Model.hiddenEntries(firmware, hiddenIds)
  readonly property int hiddenCount: hiddenEntries && hiddenEntries.length > 0 ? hiddenEntries.length : 0
  readonly property string secureBootNote: Model.secureBootNote(firmware)
  readonly property var listedEntries: showingHidden ? hiddenEntries : visibleEntries
  readonly property var usbEntries: Model.presentUsb(firmware, showingHidden)
  readonly property string bootNextId: firmware && firmware.bootNext ? String(firmware.bootNext) : ""
  readonly property string bootNextLabel: Model.nextBootLabel(firmware, nameMap)
  readonly property string statusLine: Model.departingLine(rushing ? 1 : countdown, departingLabel)
  readonly property string caption: {
    if (showingHidden)
      return "These stay out of the list until you show them again."
    if (bootNextLabel !== "")
      return "Next boot is " + bootNextLabel + ". Pick another operating system to replace it."
    if (usbEntries && usbEntries.length > 0)
      return "Pick an operating system or a USB drive. It counts down, sets next boot, and reboots."
    return "Pick an operating system. It counts down, sets next boot, and reboots."
  }
  readonly property string emptyText: {
    if (!(firmware && firmware.ok)) return "Reading firmware…"
    if (showingHidden) return "No hidden operating systems"
    if (hiddenCount > 0 && visibleEntries && visibleEntries.length === 0)
      return "Every operating system is hidden"
    return "No EFI operating systems"
  }

  readonly property int barSlot: Style.bar.iconSlot
  implicitWidth: bar && bar.vertical ? bar.barSize : barSlot
  implicitHeight: bar && bar.vertical ? barSlot : (bar ? bar.barSize : Style.bar.sizeHorizontal)

  function refresh() {
    listGen += 1
    listDeadline.stop()
    listBuf = ""
    listUsed = 0
    listOverflow = false
    listKill.stop()
    listProc.running = false
    listProc.command = [cli, "list"]
    listProc.running = true
    // Parallel with the list. A closed widget does not start the check.
    if (opened) checkHelper()
  }

  function checkHelper() {
    helperGen += 1
    helperDeadline.stop()
    helperBuf = ""
    helperUsed = 0
    helperOverflow = false
    helperKill.stop()
    helperProc.running = false
    helperProc.command = [cli, "helper-status"]
    helperProc.running = true
  }

  function stopHelper() {
    helperGen += 1
    helperDeadline.stop()
    if (helperProc.running) {
      helperProc.signal(15)
      helperKill.restart()
    } else {
      helperKill.stop()
    }
  }

  function noteHelper(text, keep) {
    var chunk = String(text || "")
    if (helperOverflow) return
    if (helperUsed + chunk.length > 4096) {
      helperOverflow = true
      helperBuf = ""
      helperUsed = 0
      if (helperProc.running) helperProc.signal(15)
      helperKill.restart()
      return
    }
    helperUsed += chunk.length
    if (keep) helperBuf += chunk
  }

  function applyHelper(code, text) {
    if (code !== 0) {
      helperStatus = "unknown"
      return
    }
    helperStatus = Model.parseHelperStatus(text)
  }

  function osCount() {
    var rows = listedEntries
    return rows && rows.length > 0 ? rows.length : 0
  }

  function usbCount() {
    if (showingHidden) return 0
    var rows = usbEntries
    return rows && rows.length > 0 ? rows.length : 0
  }

  function cursorCount() {
    var extra = !showingHidden && hiddenCount > 0 ? 1 : 0
    return osCount() + usbCount() + extra
  }

  function onUsbRow() {
    return !showingHidden && selectedIndex >= osCount() && selectedIndex < osCount() + usbCount()
  }

  function usbAtCursor() {
    if (!onUsbRow()) return null
    var rows = usbEntries
    return rows ? rows[selectedIndex - osCount()] : null
  }

  function rowIsRemovable(index) {
    var rows = listedEntries
    if (!rows || index < 0 || index >= rows.length) return false
    var entry = rows[index]
    return !!(entry && (entry.removable === true || entry.owned === true))
  }

  function onHiddenButton() {
    return !showingHidden && hiddenCount > 0 && selectedIndex === osCount() + usbCount()
  }

  function syncCursor() {
    var count = cursorCount()
    if (!cursorReady) {
      if (showingHidden) selectedIndex = 0
      else {
        var current = Model.indexOfCurrent(visibleEntries)
        selectedIndex = current >= 0 ? current : 0
      }
      cursorReady = true
    } else if (count === 0) {
      selectedIndex = 0
    } else if (selectedIndex >= count) {
      selectedIndex = count - 1
    }
    if (menuEntryId !== "") {
      var rows = listedEntries
      var still = false
      for (var i = 0; i < rows.length; i++) {
        if (rows[i] && Model.normalizeId(rows[i].id) === menuEntryId) still = true
      }
      if (!still) menuEntryId = ""
    }
  }

  function moveCursor(dx, dy) {
    if (renamingId !== "") return
    if (offering) {
      if (Number(dx) < 0 || Number(dy) < 0) offerChoice = 0
      else if (Number(dx) > 0 || Number(dy) > 0) offerChoice = 1
      return
    }
    if (departing) {
      if (busy || committed || rushing) return
      cursorActive = true
      departChoice = Model.moveDepartChoice(departChoice, dx, dy)
      return
    }
    cursorActive = true
    if (menuEntryId !== "") {
      if (dy > 0) menuAction = 1
      else if (dy < 0) menuAction = 0
      else if (dx < 0) {
        menuEntryId = ""
        actionFocused = true
      }
      return
    }
    if (dx > 0) {
      if (!onHiddenButton() && !onUsbRow() && !rowIsRemovable(selectedIndex)) actionFocused = true
      return
    }
    if (dx < 0) {
      actionFocused = false
      return
    }
    if (dy === 0) return
    actionFocused = false
    menuEntryId = ""
    selectedIndex = Model.moveIndex(selectedIndex, dy, cursorCount())
  }

  function activateCursor() {
    if (renamingId !== "" || suppressActivate) return
    if (offering) {
      if (offerChoice === 0) acceptOffer()
      else declineOffer()
      return
    }
    if (departing) {
      if (!busy && !committed && !rushing) onCountdownEnter(false)
      return
    }
    if (busy || committed) return
    if (menuEntryId !== "") {
      runMenuAction()
      return
    }
    if (onHiddenButton()) {
      openHidden()
      return
    }
    if (onUsbRow()) {
      var stick = usbAtCursor()
      if (stick) beginUsbDeparture(stick.key)
      return
    }
    var rows = listedEntries
    if (selectedIndex < 0 || selectedIndex >= rows.length) return
    if (actionFocused) {
      if (!rowIsRemovable(selectedIndex)) toggleRowMenu(rows[selectedIndex].id)
      return
    }
    if (showingHidden) unhideEntry(rows[selectedIndex].id)
    else beginDeparture(rows[selectedIndex].id)
  }

  function playArrive() {
    countLabel.opacity = 0
    countLabel.scale = 0.9
    countLabel.y = Style.space(6)
    lineLabel.opacity = 0
    nameLabel.opacity = 0
    arrive.restart()
  }

  function beginUsbDeparture(key) {
    if (offering || busy || committed || rushing) return
    // One key is one drive. The last row with a shared key is not a
    // different choice from the first. Ambiguous keys do not count down.
    var found = Model.usbMatch(firmware, key)
    if (!found) {
      errorText = "That USB drive is not available"
      return
    }
    errorText = ""
    var already = departing
    resetCountVisual()
    departingUsb = true
    departingId = found.key
    departingLabel = found.label
    countdown = Model.countdownStart()
    pendingCountdown = countdown
    shownLine = ""
    departChoice = 0
    departing = true
    countdownTimer.restart()
    if (already) playArrive()
    if (!opened) open()
  }

  function beginDeparture(id) {
    if (offering || busy || committed || rushing) return
    var clean = Model.normalizeId(id)
    if (!clean) {
      errorText = "Boot id must be four hex digits"
      return
    }
    var entry = Model.entryById(firmware ? firmware.entries : [], clean)
    if (!entry) {
      errorText = "That operating system is not in the firmware list"
      return
    }
    errorText = ""
    var already = departing
    resetCountVisual()
    departingUsb = false
    departingId = clean
    departingLabel = Model.displayLabel(entry, nameMap)
    countdown = Model.countdownStart()
    pendingCountdown = countdown
    shownLine = ""
    departChoice = 0
    departing = true
    countdownTimer.restart()
    if (already) playArrive()
    if (!opened) open()
  }

  function cancelDeparture() {
    if (busy || committed || rushing) return
    countdownTimer.stop()
    flickTimer.stop()
    countSwap.stop()
    countPop.stop()
    arrive.stop()
    poofAnim.stop()
    resetCountVisual()
    departing = false
    departingUsb = false
  }

  function advanceDeparture() {
    if (!departing || busy || committed || rushing) return
    var step = Model.stepCountdown(countdown)
    if (step.commit) {
      commitReboot()
      return
    }
    pendingCountdown = step.countdown
    countSwap.restart()
  }

  // Enter or Space runs the highlighted button. Shift+Enter always skips.
  // Accepting the key from both the shortcut override and the key catcher
  // is safe: the second call sees rushing, or a countdown that is already gone.
  function onCountdownEnter(shifted) {
    if (enterRepeat) return
    if (!departing || busy || committed || rushing || renameFieldActive) return
    suppressActivate = true
    if (shifted || departChoice === 1) skipDeparture()
    else cancelDeparture()
    Qt.callLater(function() { suppressActivate = false })
  }

  function skipDeparture() {
    if (!departing || busy || committed || rushing || departingId === "") return
    rushing = true
    countdownTimer.stop()
    countSwap.stop()
    arrive.stop()
    shownLine = Model.departingLine(1, departingLabel)
    countLabel.y = 0
    lineLabel.opacity = 1
    nameLabel.opacity = 1
    advanceFlick()
  }

  function advanceFlick() {
    if (!rushing || busy || committed) return
    var step = Model.stepCountdown(countdown)
    if (step.commit) {
      startPoof()
      return
    }
    countdown = step.countdown
    pendingCountdown = countdown
    countPop.restart()
    flickTimer.restart()
  }

  function startPoof() {
    if (!rushing || busy || committed) return
    flickTimer.stop()
    countPop.stop()
    poofing = true
    poofAnim.restart()
  }

  function finishPoof() {
    if (!poofing || !rushing) return
    poofing = false
    commitReboot()
  }

  function resetCountVisual() {
    rushing = false
    poofing = false
    countLabel.opacity = 1
    countLabel.scale = 1
    countLabel.y = 0
  }

  function applyPendingStep() {
    countdown = pendingCountdown
  }

  function commitReboot() {
    if (busy || committed || departingId === "") return
    countdownTimer.stop()
    busy = true
    actionGen += 1
    actionDeadline.stop()
    actionBuf = ""
    actionUsed = 0
    actionOverflow = false
    actionKill.stop()
    actionProc.running = false
    actionProc.command = departingUsb
      ? [cli, "reboot-into-usb", departingId]
      : [cli, "reboot-into", departingId]
    actionProc.running = true
  }

  function finishAction(code, stdout) {
    var parsed = Model.parsePayload(stdout)
    if (code !== 0 || !parsed.ok) {
      busy = false
      committed = false
      departing = false
      resetCountVisual()
      holdError = true
      errorText = parsed.error || "Could not set next boot"
      if (!opened) open()
      refresh()
      return
    }
    committed = true
  }

  function clearNext() {
    if (busy || committed) return
    busy = true
    clearGen += 1
    clearDeadline.stop()
    clearBuf = ""
    clearUsed = 0
    clearOverflow = false
    clearKill.stop()
    clearProc.running = false
    clearProc.command = [cli, "clear-next"]
    clearProc.running = true
  }

  // The shell replaces the whole widget entry on write, so keys other than
  // the name map and the hidden list have to be copied across.
  function persistPreferences(names, hidden, seen) {
    var entry = { id: moduleName }
    var current = settings || {}
    for (var key in current) {
      if (key === "id" || key === "names" || key === "hidden" || key === "offerSeen") continue
      entry[key] = current[key]
    }
    if (seen === true || current.offerSeen === true) entry.offerSeen = true
    var cleanNames = Model.sanitizeNames(names)
    var cleanHidden = Model.sanitizeHidden(hidden)
    var named = false
    for (var nameKey in cleanNames) {
      named = true
      break
    }
    if (named) entry.names = cleanNames
    if (cleanHidden.length > 0) entry.hidden = cleanHidden
    settings = entry
    var shell = bar && bar.shell
    if (shell && typeof shell.updateEntryInline === "function")
      shell.updateEntryInline(moduleName, entry)
  }

  function openHidden() {
    if (departing || busy || committed) return
    showingHidden = true
    menuEntryId = ""
    menuAction = 0
    actionFocused = false
    renamingId = ""
    cursorActive = true
    cursorReady = false
    syncCursor()
  }

  function closeHidden() {
    showingHidden = false
    menuEntryId = ""
    menuAction = 0
    actionFocused = false
    cursorReady = false
    syncCursor()
  }

  function toggleRowMenu(id) {
    var rows = listedEntries
    var clean = Model.normalizeId(id)
    if (rows) {
      for (var i = 0; i < rows.length; i++) {
        if (rows[i] && Model.normalizeId(rows[i].id) === clean && (rows[i].removable === true || rows[i].owned === true))
          return
      }
    }
    if (!clean || departing || renamingId !== "") return
    if (menuEntryId === clean) {
      menuEntryId = ""
      return
    }
    var rows = listedEntries
    for (var i = 0; i < rows.length; i++) {
      if (rows[i] && Model.normalizeId(rows[i].id) === clean) selectedIndex = i
    }
    menuEntryId = clean
    menuAction = 0
    actionFocused = true
    cursorActive = true
  }

  function runMenuAction() {
    var id = menuEntryId
    if (!id) return
    if (menuAction === 0) startRename(id)
    else if (showingHidden) unhideEntry(id)
    else hideEntry(id)
  }

  function startRename(id) {
    var clean = Model.normalizeId(id)
    if (!clean || departing || busy || committed) return
    menuEntryId = ""
    actionFocused = false
    renamingId = clean
  }

  function cancelRename() {
    renamingId = ""
    renameFieldActive = false
    Qt.callLater(function() { if (keyCatcher) keyCatcher.forceActiveFocus() })
  }

  function commitRename(id, text) {
    var clean = Model.normalizeId(id)
    if (!clean || renamingId !== clean) return
    renamingId = ""
    renameFieldActive = false
    suppressActivate = true
    var entry = Model.entryById(firmware ? firmware.entries : [], clean)
    var stored = Model.storedName(entry ? entry.label : "", text)
    var nextNames = Model.withName(nameMap, clean, stored)
    var keptHidden = hiddenIds
    Qt.callLater(function() {
      persistPreferences(nextNames, keptHidden)
      suppressActivate = false
      if (keyCatcher) keyCatcher.forceActiveFocus()
    })
  }

  function hideEntry(id) {
    var clean = Model.normalizeId(id)
    if (!clean || departing || busy || committed) return
    menuEntryId = ""
    actionFocused = false
    var nextHidden = Model.withHidden(hiddenIds, clean, true)
    var keptNames = nameMap
    Qt.callLater(function() { persistPreferences(keptNames, nextHidden) })
  }

  function unhideEntry(id) {
    var clean = Model.normalizeId(id)
    if (!clean || departing || busy || committed) return
    menuEntryId = ""
    actionFocused = false
    var nextHidden = Model.withHidden(hiddenIds, clean, false)
    var keptNames = nameMap
    Qt.callLater(function() { persistPreferences(keptNames, nextHidden) })
  }

  function syncOffer() {
    if (offerSeen) {
      offering = false
      offerType.stop()
      return
    }
    var target = Model.offerTarget(firmware, nameMap, offerSeen)
    if (!target) {
      offering = false
      offerType.stop()
      return
    }
    offerId = target.id
    offerLabel = target.label
    if (!offering) {
      offering = true
      offerChoice = 0
      offerShown = 0
      offerTyped = ""
      offerType.restart()
    }
  }

  function acceptOffer() {
    if (!offering || offerId === "") return
    var nextNames = Model.withName(nameMap, offerId, "Omarchy")
    offering = false
    offerType.stop()
    persistPreferences(nextNames, hiddenIds, true)
  }

  function declineOffer() {
    if (!offering) return
    offering = false
    offerType.stop()
    persistPreferences(nameMap, hiddenIds, true)
  }

  function applyList(code, stdout) {
    var parsed = Model.parsePayload(stdout)
    if (code !== 0 || !parsed.ok || !Array.isArray(parsed.bootOrder)) {
      holdError = false
      errorText = parsed.error || "Could not read the EFI boot entries"
      return
    }
    // A failed reboot refreshes the list. That read must not wipe the reason.
    if (holdError) holdError = false
    else if (errorText !== "" && !departing) errorText = ""
    firmware = parsed
    payloadText = stdout
    syncCursor()
    if (opened) syncOffer()
    // Only a finished, non-empty firmware read. A failure leaves names alone.
    // A countdown, a pick, or a clear is still using the saved lists.
    var pruned = Model.prunePreferences(parsed, nameMap, hiddenIds, offerSeen, departing || busy || committed)
    if (pruned) persistPreferences(pruned.names, pruned.hidden, pruned.offerSeen === true)
  }

  onStatusLineChanged: if (departing && !rushing) shownLine = ""
  onDepartingChanged: if (departing) playArrive()
  // Settings can change while the item is still being created. Defer the
  // cursor update so the name map and hidden list exist first.
  onSettingsChanged: Qt.callLater(function() { syncCursor(); syncOffer() })
  onOpenedChanged: {
    if (opened) {
      bootAnim.restart()
      syncOffer()
      refresh()
      return
    }
    offering = false
    offerType.stop()
    renamingId = ""
    renameFieldActive = false
    suppressActivate = false
    menuEntryId = ""
    menuAction = 0
    actionFocused = false
    showingHidden = false
    if (!committed) cancelDeparture()
    stopHelper()
  }
  Component.onCompleted: refresh()
  // TERM asks the script to stop. Quickshell then SIGKILLs the script if it
  // is still running. That signal does not reach a root child: pkexec is
  // setuid, so the parent-death signal set beforehand was cleared. The
  // installed supervisor sets the signal again after it is root and kills
  // the firmware program when this script exits. The escalation timers die
  // with this panel, so they are not the cleanup.
  Component.onDestruction: {
    if (listProc.running) listProc.signal(15)
    if (actionProc.running) actionProc.signal(15)
    if (clearProc.running) clearProc.signal(15)
    if (helperProc.running) helperProc.signal(15)
  }

  IpcHandler {
    target: root.ipcTarget

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function list(): string { return root.payloadText }
    function rebootInto(id: string): string {
      root.beginDeparture(id)
      return root.errorText === "" ? "ok" : root.errorText
    }
  }

  Timer {
    id: countdownTimer
    interval: Model.holdMs()
    repeat: true
    running: root.departing && !root.busy && !root.committed && !root.rushing
    onTriggered: root.advanceDeparture()
  }

  Timer {
    id: flickTimer
    interval: Model.flickMs()
    repeat: false
    onTriggered: root.advanceFlick()
  }

  Timer {
    id: offerType
    interval: Model.typeMs()
    repeat: true
    onTriggered: {
      var line = Model.offerLine(root.offerLabel)
      if (root.offerShown >= line.length) {
        stop()
        return
      }
      root.offerShown += 1
      root.offerTyped = line.slice(0, root.offerShown)
    }
  }

  NumberAnimation {
    id: bootAnim
    target: root
    property: "boot"
    from: 0
    to: 1
    duration: 1100
    easing.type: Easing.Linear
  }

  Timer {
    id: typeTimer
    interval: Model.typeMs()
    repeat: true
    running: root.departing && !root.rushing && root.shownLine.length < root.statusLine.length
    onTriggered: root.shownLine = root.statusLine.slice(0, root.shownLine.length + 1)
  }

  ParallelAnimation {
    id: arrive
    NumberAnimation { target: countLabel; property: "opacity"; from: 0; to: 1; duration: 280; easing.type: Easing.OutCubic }
    NumberAnimation { target: countLabel; property: "scale"; from: 0.9; to: 1; duration: 280; easing.type: Easing.OutCubic }
    NumberAnimation { target: countLabel; property: "y"; from: Style.space(6); to: 0; duration: 280; easing.type: Easing.OutCubic }
    NumberAnimation { target: lineLabel; property: "opacity"; from: 0; to: 1; duration: 320; easing.type: Easing.OutQuad }
    NumberAnimation { target: nameLabel; property: "opacity"; from: 0; to: 1; duration: 320; easing.type: Easing.OutQuad }
  }

  SequentialAnimation {
    id: countPop
    alwaysRunToEnd: false
    ScriptAction {
      script: {
        countLabel.opacity = 0.35
        countLabel.scale = 0.9
      }
    }
    ParallelAnimation {
      NumberAnimation {
        target: countLabel
        property: "opacity"
        to: 1
        duration: Model.flickMs()
        easing.type: Easing.OutQuad
      }
      NumberAnimation {
        target: countLabel
        property: "scale"
        to: 1
        duration: Model.flickMs()
        easing.type: Easing.OutCubic
      }
    }
  }

  SequentialAnimation {
    id: poofAnim
    alwaysRunToEnd: false
    ScriptAction {
      script: {
        countLabel.opacity = 0
        countLabel.scale = 0.62
      }
    }
    ParallelAnimation {
      NumberAnimation {
        target: countLabel
        property: "opacity"
        to: 1
        duration: root.poofInMs
        easing.type: Easing.OutCubic
      }
      NumberAnimation {
        target: countLabel
        property: "scale"
        to: 1.08
        duration: root.poofInMs
        easing.type: Easing.OutCubic
      }
    }
    ParallelAnimation {
      NumberAnimation {
        target: countLabel
        property: "opacity"
        to: 0
        duration: root.poofOutMs
        easing.type: Easing.InQuad
      }
      NumberAnimation {
        target: countLabel
        property: "scale"
        to: 1.34
        duration: root.poofOutMs
        easing.type: Easing.OutQuad
      }
    }
    ScriptAction { script: root.finishPoof() }
  }

  SequentialAnimation {
    id: countSwap
    ParallelAnimation {
      NumberAnimation { target: countLabel; property: "opacity"; to: 0; duration: 140; easing.type: Easing.InQuad }
      NumberAnimation { target: countLabel; property: "scale"; to: 0.88; duration: 140; easing.type: Easing.InQuad }
      NumberAnimation { target: lineLabel; property: "opacity"; to: 0; duration: 140; easing.type: Easing.InQuad }
    }
    ScriptAction { script: root.applyPendingStep() }
    ParallelAnimation {
      NumberAnimation { target: countLabel; property: "opacity"; to: 1; duration: 240; easing.type: Easing.OutCubic }
      NumberAnimation { target: countLabel; property: "scale"; to: 1; duration: 240; easing.type: Easing.OutCubic }
      NumberAnimation { target: lineLabel; property: "opacity"; to: 1; duration: 280; easing.type: Easing.OutQuad }
    }
  }

  function noteStream(which, data, keep) {
    var text = String(data || "")
    var overflow = which === "action" ? actionOverflow : which === "clear" ? clearOverflow : listOverflow
    if (overflow) return
    var buf = which === "action" ? actionBuf : which === "clear" ? clearBuf : listBuf
    var used = which === "action" ? actionUsed : which === "clear" ? clearUsed : listUsed
    if (used + text.length > outputCap) {
      if (which === "action") { actionOverflow = true; actionBuf = ""; actionUsed = 0 }
      else if (which === "clear") { clearOverflow = true; clearBuf = ""; clearUsed = 0 }
      else { listOverflow = true; listBuf = ""; listUsed = 0 }
      var proc = which === "action" ? actionProc : which === "clear" ? clearProc : listProc
      if (proc.running) proc.signal(15)
      var timer = which === "action" ? actionKill : which === "clear" ? clearKill : listKill
      timer.restart()
      return
    }
    if (which === "action") actionUsed = used + text.length
    else if (which === "clear") clearUsed = used + text.length
    else listUsed = used + text.length
    if (!keep) return
    if (which === "action") actionBuf = buf + text
    else if (which === "clear") clearBuf = buf + text
    else listBuf = buf + text
  }

  function takeStream(which) {
    var overflow = which === "action" ? actionOverflow : which === "clear" ? clearOverflow : listOverflow
    var text = which === "action" ? actionBuf : which === "clear" ? clearBuf : listBuf
    if (which === "action") { actionBuf = ""; actionUsed = 0; actionOverflow = false; actionKill.stop() }
    else if (which === "clear") { clearBuf = ""; clearUsed = 0; clearOverflow = false; clearKill.stop() }
    else { listBuf = ""; listUsed = 0; listOverflow = false; listKill.stop() }
    return overflow ? "" : text
  }

  function noteStop(which) {
    if (which !== "list" && which !== "action" && which !== "clear") return
    var proc = which === "action" ? actionProc : which === "clear" ? clearProc : listProc
    var gen = which === "action" ? actionGen : which === "clear" ? clearGen : listGen
    if (gen === 0) return
    var startedGen = which === "action" ? actionStartedGen : which === "clear" ? clearStartedGen : listStartedGen
    var settledGen = which === "action" ? actionSettledGen : which === "clear" ? clearSettledGen : listSettledGen
    if (Model.processStop(proc.running, gen, startedGen, settledGen) !== "failed-start") return
    Qt.callLater(function() {
      if (which === "action" && gen !== root.actionGen) return
      if (which === "clear" && gen !== root.clearGen) return
      if (which === "list" && gen !== root.listGen) return
      var current = which === "action" ? actionProc : which === "clear" ? clearProc : listProc
      var startedNow = which === "action" ? actionStartedGen : which === "clear" ? clearStartedGen : listStartedGen
      var settledNow = which === "action" ? actionSettledGen : which === "clear" ? clearSettledGen : listSettledGen
      if (Model.processStop(current.running, gen, startedNow, settledNow) !== "failed-start") return
      root.failStart(which)
    })
  }

  function failStart(which) {
    if (which === "list") {
      if (listSettledGen === listGen) return
      listSettledGen = listGen
      listDeadline.stop()
      applyList(1, "{\"ok\":false,\"error\":\"The boot menu did not start\"}")
      return
    }
    if (which === "action") {
      if (actionSettledGen === actionGen) return
      actionSettledGen = actionGen
      actionDeadline.stop()
      finishAction(1, "{\"ok\":false,\"error\":\"The reboot helper did not start\"}")
      return
    }
    if (clearSettledGen === clearGen) return
    clearSettledGen = clearGen
    clearDeadline.stop()
    busy = false
    errorText = "Could not clear next boot"
  }

  function expireProcess(which) {
    var proc = which === "action" ? actionProc : which === "clear" ? clearProc : listProc
    var timer = which === "action" ? actionKill : which === "clear" ? clearKill : listKill
    var gen = which === "action" ? actionGen : which === "clear" ? clearGen : listGen
    var settled = which === "action" ? actionSettledGen : which === "clear" ? clearSettledGen : listSettledGen
    if (gen === 0 || settled === gen) return
    if (which === "action") { actionSettledGen = gen; actionDeadline.stop() }
    else if (which === "clear") { clearSettledGen = gen; clearDeadline.stop() }
    else { listSettledGen = gen; listDeadline.stop() }
    // This reaches the script only. The supervisor watches that process and
    // kills the firmware program when the script exits.
    if (proc.running) proc.signal(15)
    timer.restart()
    if (which === "list") {
      applyList(1, "{\"ok\":false,\"error\":\"Reading the boot menu timed out\"}")
      return
    }
    if (which === "action") {
      busy = false
      committed = false
      departing = false
      resetCountVisual()
      holdError = true
      errorText = "Next boot timed out"
      if (!opened) open()
      refresh()
      return
    }
    busy = false
    holdError = true
    errorText = "Clearing next boot timed out"
    refresh()
  }

  Timer { id: helperKill; interval: 2000; repeat: false; onTriggered: if (helperProc.running) helperProc.signal(9) }
  Timer { id: listKill; interval: 2000; repeat: false; onTriggered: if (listProc.running) listProc.signal(9) }
  Timer { id: actionKill; interval: 2000; repeat: false; onTriggered: if (actionProc.running) actionProc.signal(9) }
  Timer { id: clearKill; interval: 2000; repeat: false; onTriggered: if (clearProc.running) clearProc.signal(9) }
  Timer {
    id: helperDeadline
    interval: root.helperDeadlineMs
    repeat: false
    onTriggered: {
      var gen = root.helperGen
      if (gen === 0 || root.helperSettledGen === gen) return
      root.helperSettledGen = gen
      if (helperProc.running) helperProc.signal(15)
      helperKill.restart()
      root.helperStatus = "unknown"
    }
  }
  Timer { id: listDeadline; interval: root.listDeadlineMs; repeat: false; onTriggered: root.expireProcess("list") }
  Timer { id: actionDeadline; interval: root.actionDeadlineMs; repeat: false; onTriggered: root.expireProcess("action") }
  Timer { id: clearDeadline; interval: root.actionDeadlineMs; repeat: false; onTriggered: root.expireProcess("clear") }

  // Read-only. Started with the firmware list and does not delay it.
  Process {
    id: helperProc
    clearEnvironment: true
    environment: root.sessionEnvironment
    stdout: SplitParser { splitMarker: ""; onRead: function(data) { root.noteHelper(data, true) } }
    stderr: SplitParser { splitMarker: ""; onRead: function(data) { root.noteHelper(data, false) } }
    onStarted: {
      root.helperStartedGen = root.helperGen
      root.helperRunningGen = root.helperGen
      helperDeadline.restart()
    }
    onRunningChanged: {
      if (helperProc.running) return
      var gen = root.helperGen
      if (gen === 0) return
      if (Model.processStop(false, gen, root.helperStartedGen, root.helperSettledGen) !== "failed-start") return
      Qt.callLater(function() {
        if (gen !== root.helperGen || helperProc.running) return
        if (Model.processStop(false, gen, root.helperStartedGen, root.helperSettledGen) !== "failed-start") return
        root.helperSettledGen = gen
        helperDeadline.stop()
        root.helperStatus = "unknown"
      })
    }
    onExited: function(code) {
      var gen = root.helperRunningGen
      if (gen !== root.helperGen || root.helperSettledGen === gen) return
      helperDeadline.stop()
      var overflow = root.helperOverflow
      var text = root.helperBuf
      root.helperBuf = ""
      root.helperUsed = 0
      root.helperOverflow = false
      helperKill.stop()
      Qt.callLater(function() {
        if (gen !== root.helperGen || root.helperSettledGen === gen) return
        root.helperSettledGen = gen
        root.applyHelper(overflow ? 1 : code, text)
      })
    }
  }

  Process {
    id: listProc
    clearEnvironment: true
    environment: root.sessionEnvironment
    stdout: SplitParser { splitMarker: ""; onRead: function(data) { root.noteStream("list", data, true) } }
    stderr: SplitParser { splitMarker: ""; onRead: function(data) { root.noteStream("list", data, false) } }
    onStarted: {
      root.listStartedGen = root.listGen
      root.listRunningGen = root.listGen
      listDeadline.restart()
    }
    onRunningChanged: root.noteStop("list")
    onExited: function(code) {
      var gen = root.listRunningGen
      if (gen !== root.listGen || root.listSettledGen === gen) return
      listDeadline.stop()
      var overflow = root.listOverflow
      var text = root.takeStream("list")
      Qt.callLater(function() {
        if (gen !== root.listGen || root.listSettledGen === gen) return
        root.listSettledGen = gen
        root.applyList(overflow ? 1 : code, text)
      })
    }
  }

  // The deadline starts when the process does, and it is long enough for
  // the password prompt. A failed start never emits exited.
  Process {
    id: actionProc
    clearEnvironment: true
    environment: root.sessionEnvironment
    stdout: SplitParser { splitMarker: ""; onRead: function(data) { root.noteStream("action", data, true) } }
    stderr: SplitParser { splitMarker: ""; onRead: function(data) { root.noteStream("action", data, false) } }
    onStarted: {
      root.actionStartedGen = root.actionGen
      root.actionRunningGen = root.actionGen
      actionDeadline.restart()
    }
    onRunningChanged: root.noteStop("action")
    onExited: function(code) {
      var gen = root.actionRunningGen
      if (gen !== root.actionGen || root.actionSettledGen === gen) return
      actionDeadline.stop()
      var overflow = root.actionOverflow
      var text = root.takeStream("action")
      Qt.callLater(function() {
        if (gen !== root.actionGen || root.actionSettledGen === gen) return
        root.actionSettledGen = gen
        root.finishAction(overflow ? 1 : code, text)
      })
    }
  }

  Process {
    id: clearProc
    clearEnvironment: true
    environment: root.sessionEnvironment
    stdout: SplitParser { splitMarker: ""; onRead: function(data) { root.noteStream("clear", data, true) } }
    stderr: SplitParser { splitMarker: ""; onRead: function(data) { root.noteStream("clear", data, false) } }
    onStarted: {
      root.clearStartedGen = root.clearGen
      root.clearRunningGen = root.clearGen
      clearDeadline.restart()
    }
    onRunningChanged: root.noteStop("clear")
    onExited: function(code) {
      var gen = root.clearRunningGen
      if (gen !== root.clearGen || root.clearSettledGen === gen) return
      clearDeadline.stop()
      var overflow = root.clearOverflow
      var text = root.takeStream("clear")
      Qt.callLater(function() {
        if (gen !== root.clearGen || root.clearSettledGen === gen) return
        root.clearSettledGen = gen
        root.busy = false
        var parsed = Model.parsePayload(text)
        if (overflow || code !== 0 || !parsed.ok) {
          root.errorText = parsed.error || "Could not clear next boot"
          return
        }
        root.errorText = ""
        root.refresh()
      })
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    slotSize: root.barSlot
    // BarIconContent fits iconComponent to the 12px icon slot. An empty
    // component keeps that slot; the glyph below is drawn a little heavier.
    iconComponent: Component {
      Item {}
    }
    tooltipText: Model.plain(root.bootNextLabel !== "" ? "Next boot · " + root.bootNextLabel : "Reboot into…")
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) root.refresh()
      else root.toggle()
    }

    LogoGlyph {
      anchors.centerIn: parent
      width: Style.bar.iconSize * 1.5
      height: Style.bar.iconSize * 1.5
      fillContent: true
      enabled: false
      color: button.active && button.useActiveColor ? button.activeColor : button.foreground
      scale: button.pressScale
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Style.space(520))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: root.renameFieldActive

      onMoveRequested: function(dx, dy) { root.moveCursor(dx, dy) }
      onActivateRequested: root.activateCursor()
      onReturnRequested: root.onCountdownEnter(root.shiftHeld)
      onCloseRequested: {
        if (root.offering) root.close()
        else if (root.renamingId !== "") root.cancelRename()
        else if (root.menuEntryId !== "") root.menuEntryId = ""
        else if (root.showingHidden) root.closeHidden()
        else if (root.departing && !root.busy && !root.committed) root.cancelDeparture()
        else root.close()
      }
      Keys.onShortcutOverride: function(event) {
        var enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter
        if (!enter) return
        root.enterRepeat = event.isAutoRepeat === true
        if (event.isAutoRepeat) {
          if (root.departing && !root.renameFieldActive) event.accepted = true
          return
        }
        root.shiftHeld = (event.modifiers & Qt.ShiftModifier) !== 0
        if (!root.departing || root.busy || root.committed || root.rushing || root.renameFieldActive) return
        event.accepted = true
        root.onCountdownEnter(root.shiftHeld)
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(text) {
        if (root.offering || root.renamingId !== "" || root.departing) return
        if (text === "r") root.refresh()
        else if (text === "." && !root.onHiddenButton() && !root.onUsbRow() && !root.rowIsRemovable(root.selectedIndex)) {
          var rows = root.listedEntries
          if (root.selectedIndex >= 0 && root.selectedIndex < rows.length)
            root.toggleRowMenu(rows[root.selectedIndex].id)
        }
      }

      Item {
        id: screen
        anchors.fill: parent

        // Same box, spin, and fade as the old arrow. The dot turns with it.
        LogoGlyph {
          anchors.centerIn: parent
          width: Math.min(parent.width, parent.height) * root.arrowScale
          height: width
          rotation: root.arrowTurn
          opacity: root.arrowOpacity
          fillContent: true
          color: root.foreground
        }

        Item {
          id: listMask
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          height: Math.max(0, parent.height * root.listReveal)
          clip: true
          z: 1

      Flickable {
        id: scroller
        width: screen.width
        height: screen.height
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }

        Column {
          id: column
          width: scroller.width
          spacing: Style.spacing.panelGap

          Column {
            width: parent.width
            spacing: Style.spacing.xs
            visible: !root.departing

            Item {
              width: parent.width
              implicitHeight: titleText.implicitHeight

              LogoGlyph {
                id: titleMark
                width: Style.font.title
                height: Style.font.title
                anchors.verticalCenter: parent.verticalCenter
                fillContent: true
                color: Commons.Color.accent
              }

              Text {
                id: titleText
                anchors.left: titleMark.right
                anchors.leftMargin: Style.spacing.sm
                anchors.right: parent.right
                text: "Reboot into"
                textFormat: Text.PlainText
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
                elide: Text.ElideRight
              }
            }

            Text {
              width: parent.width
              text: root.caption
              textFormat: Text.PlainText
              wrapMode: Text.WordWrap
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Column {
              width: parent.width
              spacing: Style.spacing.xs
              visible: root.helperStatus === "stale"

              Text {
                width: parent.width
                text: "The root helper is missing / out of date"
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
              }

              Text {
                width: parent.width
                text: root.helperInstallText
                textFormat: Text.PlainText
                wrapMode: Text.WrapAnywhere
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall

                // Click writes the commands to the clipboard. It does
                // not read the clipboard, and it does not use a text field.
                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: Quickshell.clipboardText = root.helperInstallText
                }
              }

              Text {
                width: parent.width
                text: "Click the commands to copy them"
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }
            }

            Text {
              width: parent.width
              visible: root.helperStatus === "unknown"
              text: "Couldn't check the root helper"
              textFormat: Text.PlainText
              wrapMode: Text.WordWrap
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
          }

          PanelSeparator {
            visible: !root.departing
            foreground: root.foreground
          }

          Item {
            id: stage
            width: parent.width
            clip: true
            implicitHeight: root.departing ? departBlock.implicitHeight : (root.offering ? offerBlock.implicitHeight : listBlock.implicitHeight)

            Behavior on implicitHeight {
              NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }

            Column {
              id: offerBlock
              width: parent.width
              spacing: Style.spacing.md
              visible: root.offering && !root.departing

              Row {
                spacing: Style.space(10)
                anchors.horizontalCenter: parent.horizontalCenter

                Repeater {
                  model: 3

                  Text {
                    required property int index
                    text: index === 1 ? "✦" : "✧"
                    textFormat: Text.PlainText
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: index === 1 ? Style.font.heading : Style.font.body
                    opacity: root.offerShown > 0 ? (index === 1 ? 0.95 : 0.45) : 0
                    scale: root.offerShown > 0 ? 1 : 0.2
                    transformOrigin: Item.Center

                    Behavior on opacity { NumberAnimation { duration: 240 } }
                    Behavior on scale { NumberAnimation { duration: 320; easing.type: Easing.OutBack } }
                  }
                }
              }

              Text {
                width: parent.width
                text: root.offerTyped
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
              }

              Row {
                width: parent.width
                spacing: Style.spacing.sm

                Item {
                  width: (parent.width - parent.spacing) / 2
                  implicitHeight: callColumn.implicitHeight
                  height: callColumn.implicitHeight

                  Column {
                    id: callColumn
                    width: parent.width
                    spacing: Style.space(4)

                    Text {
                      width: parent.width
                      text: "Call it Omarchy"
                      textFormat: Text.PlainText
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                      font.bold: root.offerChoice === 0
                    }

                    Rectangle {
                      height: 2
                      width: root.offerChoice === 0 ? parent.width : 0
                      color: root.foreground
                      Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    }
                  }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    onContainsMouseChanged: if (containsMouse) root.offerChoice = 0
                    onClicked: root.acceptOffer()
                  }
                }

                Item {
                  width: (parent.width - parent.spacing) / 2
                  implicitHeight: keepColumn.implicitHeight
                  height: keepColumn.implicitHeight

                  Column {
                    id: keepColumn
                    width: parent.width
                    spacing: Style.space(4)

                    Text {
                      width: parent.width
                      text: "Keep this name"
                      textFormat: Text.PlainText
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                      font.bold: root.offerChoice === 1
                    }

                    Rectangle {
                      height: 2
                      width: root.offerChoice === 1 ? parent.width : 0
                      color: root.foreground
                      Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    }
                  }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    onContainsMouseChanged: if (containsMouse) root.offerChoice = 1
                    onClicked: root.declineOffer()
                  }
                }
              }
            }

            Column {
              id: listBlock
              width: parent.width
              spacing: Style.spacing.xs
              opacity: root.departing || root.offering ? 0 : 1
              visible: opacity > 0

              Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutQuad } }

              Button {
                width: parent.width
                visible: root.showingHidden
                text: "Operating systems"
                tooltipText: "Or press Esc"
                leftAlign: true
                foreground: root.foreground
                fontFamily: root.fontFamily
                fontSize: Style.font.body
                onClicked: root.closeHidden()
              }

              PanelSectionHeader {
                text: root.showingHidden ? "HIDDEN" : "OPERATING SYSTEMS"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              Text {
                width: parent.width
                visible: !root.listedEntries || root.listedEntries.length === 0
                text: root.emptyText
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Repeater {
                model: root.listedEntries

                OsRow {
                  required property var modelData
                  required property int index
                  width: listBlock.width
                  entry: modelData
                  rowIndex: index
                }
              }

              PanelSectionHeader {
                text: "USB"
                visible: root.usbEntries && root.usbEntries.length > 0
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              Text {
                width: parent.width
                visible: !root.showingHidden && root.secureBootNote !== ""
                text: root.secureBootNote
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Repeater {
                model: root.usbEntries

                UsbRow {
                  required property var modelData
                  required property int index
                  width: listBlock.width
                  entry: modelData
                  rowIndex: root.osCount() + index
                }
              }

              Button {
                width: parent.width
                visible: !root.showingHidden && root.hiddenCount > 0
                text: "Hidden (" + root.hiddenCount + ")"
                tooltipText: "Operating systems you hid"
                leftAlign: true
                foreground: root.foreground
                fontFamily: root.fontFamily
                fontSize: Style.font.body
                hasCursor: root.cursorActive && root.onHiddenButton()
                onClicked: root.openHidden()
                onHovered: function(isHovered) {
                  if (!isHovered || root.departing) return
                  root.cursorActive = true
                  root.selectedIndex = root.osCount() + root.usbCount()
                  root.actionFocused = false
                  root.menuEntryId = ""
                }
              }
            }

            Column {
              id: departBlock
              width: parent.width
              spacing: Style.spacing.lg
              opacity: root.departing ? 1 : 0
              visible: opacity > 0

              Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutQuad } }

              PanelSectionHeader {
                text: "NEXT BOOT"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              Item {
                width: parent.width
                implicitHeight: Math.max(countLabel.implicitHeight, rebootMark.implicitHeight) + Style.space(root.poofing ? 12 : 4)

                Text {
                  id: countLabel
                  visible: !root.busy && !root.committed
                  text: root.poofing ? Model.poofText() : String(root.countdown)
                  textFormat: Text.PlainText
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: root.poofing ? Style.font.display : Style.font.displayLarge
                  font.bold: true
                  transformOrigin: Item.Left
                  y: 0
                }

                LogoGlyph {
                  id: rebootMark
                  visible: root.busy || root.committed
                  width: Style.font.display
                  height: Style.font.display
                  implicitWidth: width
                  implicitHeight: height
                  fillContent: true
                  color: root.foreground
                  anchors.verticalCenter: parent.verticalCenter

                  SequentialAnimation on opacity {
                    running: rebootMark.visible
                    loops: Animation.Infinite
                    alwaysRunToEnd: false
                    NumberAnimation { from: 1.0; to: 0.4; duration: 700; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.4; to: 1.0; duration: 700; easing.type: Easing.InOutSine }
                  }
                }
              }

              Text {
                id: nameLabel
                width: parent.width
                text: Model.plain(root.departingLabel)
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.heading
                font.bold: true
              }

              Text {
                id: lineLabel
                width: parent.width
                height: Style.font.body * 3
                text: root.shownLine
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
              }

              Row {
                id: departActions
                width: parent.width
                spacing: Style.spacing.sm
                visible: root.departing && !root.rushing && !root.busy && !root.committed

                BracketButton {
                  width: (departActions.width - departActions.spacing) / 2
                  label: "Stay here"
                  tip: "Enter when highlighted"
                  hot: root.departChoice === 0
                  onTriggered: root.cancelDeparture()
                  onHoveredIn: root.departChoice = 0
                }

                BracketButton {
                  width: (departActions.width - departActions.spacing) / 2
                  label: "Go now"
                  tip: "Or press Shift+Enter"
                  hot: root.departChoice === 1
                  onTriggered: root.skipDeparture()
                  onHoveredIn: root.departChoice = 1
                }
              }
            }
          }

          Text {
            width: parent.width
            visible: root.errorText !== "" && !root.departing
            text: root.errorText
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Commons.Color.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Button {
            width: parent.width
            visible: root.bootNextId !== "" && !root.departing && !root.busy && !root.showingHidden
            text: "Clear next boot"
            bordered: true
            foreground: root.foreground
            fontFamily: root.fontFamily
            fontSize: Style.font.body
            onClicked: root.clearNext()
          }
        }
      }
        }
      }
    }
  }

  // The square Omarchy mark at the same size as the other row glyphs.
  component OmarchyMark: Canvas {
    id: mark
    property color ink: root.foreground
    readonly property var rows: Model.omarchyMarkRows()
    readonly property real cell: 1
    width: 15 * cell
    height: 15 * cell
    antialiasing: false

    onPaint: {
      var ctx = getContext("2d")
      if (!ctx) return
      ctx.clearRect(0, 0, width, height)
      ctx.fillStyle = mark.ink
      var bits = mark.rows
      var size = mark.cell
      for (var y = 0; y < bits.length; y++) {
        var line = bits[y]
        for (var x = 0; x < line.length; x++) {
          if (line.charAt(x) === "1") ctx.fillRect(x * size, y * size, size, size)
        }
      }
    }
    onInkChanged: requestPaint()
    Component.onCompleted: requestPaint()
  }

  // Corner ticks and one star. The operating-system rows use a shine instead.
  component BracketButton: Item {
    id: bracket
    property string label: ""
    property string tip: ""
    property bool hot: false
    signal triggered()
    signal hoveredIn()
    implicitHeight: button.implicitHeight

    Button {
      id: button
      anchors.left: parent.left
      anchors.right: parent.right
      text: bracket.label
      tooltipText: bracket.tip
      bordered: true
      hasCursor: bracket.hot
      foreground: root.foreground
      fontFamily: root.fontFamily
      fontSize: Style.font.body
      onClicked: bracket.triggered()
      onHovered: function(isHovered) { if (isHovered) bracket.hoveredIn() }
    }

    Rectangle {
      width: Style.space(8)
      height: 2
      color: root.foreground
      opacity: bracket.hot ? 1 : 0
      anchors.left: parent.left
      anchors.top: parent.top
      Behavior on opacity { NumberAnimation { duration: 140 } }
    }
    Rectangle {
      width: 2
      height: Style.space(8)
      color: root.foreground
      opacity: bracket.hot ? 1 : 0
      anchors.left: parent.left
      anchors.top: parent.top
      Behavior on opacity { NumberAnimation { duration: 140 } }
    }
    Rectangle {
      width: Style.space(8)
      height: 2
      color: root.foreground
      opacity: bracket.hot ? 1 : 0
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      Behavior on opacity { NumberAnimation { duration: 140 } }
    }
    Rectangle {
      width: 2
      height: Style.space(8)
      color: root.foreground
      opacity: bracket.hot ? 1 : 0
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      Behavior on opacity { NumberAnimation { duration: 140 } }
    }
    Text {
      text: "✦"
      textFormat: Text.PlainText
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      opacity: bracket.hot ? 1 : 0
      scale: bracket.hot ? 1 : 0.4
      transformOrigin: Item.Center
      anchors.right: parent.right
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      Behavior on opacity { NumberAnimation { duration: 140 } }
      Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
    }
  }

  component OsRow: CursorSurface {
    id: row

    property var entry: null
    property int rowIndex: 0

    readonly property string entryId: Model.normalizeId(entry && entry.id)
    readonly property string shownLabel: Model.displayLabel(entry, root.nameMap)
    readonly property string firmwareText: Model.firmwareLabel(entry)
    readonly property bool rowSelected: root.cursorActive && root.selectedIndex === rowIndex && !root.departing
    readonly property bool menuOpen: root.menuEntryId === entryId && root.renamingId === ""
    readonly property bool renaming: root.renamingId === entryId
    readonly property bool omarchy: Model.iconFor(entry, root.nameMap) === Model.omarchyIcon()
    readonly property bool noMenu: !!(entry && (entry.removable === true || entry.owned === true))

    hasCursor: rowSelected
    onRowSelectedChanged: if (rowSelected && !renaming) shineSweep.restart()
    current: !!(entry && entry.current)
    foreground: root.foreground
    fill: root.hoverFill
    currentFill: root.selectedFill
    implicitHeight: rowBody.implicitHeight + Style.spacing.xl

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onContainsMouseChanged: if (containsMouse && !root.departing) {
        root.cursorActive = true
        if (root.selectedIndex !== row.rowIndex) {
          root.selectedIndex = row.rowIndex
          root.actionFocused = false
          if (root.menuEntryId !== "" && root.menuEntryId !== row.entryId) root.menuEntryId = ""
        }
      }
      onClicked: {
        if (root.departing || root.renamingId !== "" || root.suppressActivate) return
        if (root.menuEntryId === row.entryId) {
          root.menuEntryId = ""
          return
        }
        root.actionFocused = false
        if (root.showingHidden) root.unhideEntry(row.entryId)
        else root.beginDeparture(row.entryId)
      }
    }

    PanelToolTip {
      visible: rowMouse.containsMouse && !root.departing && !root.actionFocused && !row.menuOpen && !row.renaming
      text: root.showingHidden
        ? "Show " + Model.plain(row.shownLabel) + " again"
        : "Reboot into " + Model.plain(row.shownLabel)
      fontFamily: root.fontFamily
    }

    Column {
      id: rowBody
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.spacing.rowPaddingX
      anchors.rightMargin: Style.spacing.rowPaddingX
      spacing: Style.spacing.xs

      Item {
        id: mainLine
        width: parent.width
        implicitHeight: Math.max(osIcon.height, info.implicitHeight, moreBtn.implicitHeight)

        Item {
          id: osIcon
          width: row.omarchy ? omarchyGlyph.width : osGlyph.implicitWidth
          height: row.omarchy ? omarchyGlyph.height : osGlyph.implicitHeight
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter

          Text {
            id: osGlyph
            visible: !row.omarchy
            text: row.omarchy ? "" : Model.iconFor(row.entry, root.nameMap)
            textFormat: Text.PlainText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.heading
          }

          OmarchyMark {
            id: omarchyGlyph
            visible: row.omarchy
            ink: root.foreground
          }
        }

        Column {
          id: info
          anchors.left: osIcon.right
          anchors.leftMargin: Style.spacing.lg
          anchors.right: moreBtn.left
          anchors.rightMargin: Style.spacing.sm
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(1)

          Text {
            width: parent.width
            visible: !row.renaming
            text: Model.plain(row.shownLabel)
            textFormat: Text.PlainText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
          }

          // One editor, and only while this row is being renamed.
          Loader {
            id: nameLoader
            active: root.opened && row.renaming
            visible: active
            width: parent.width
            height: item ? item.implicitHeight : 0
            sourceComponent: renameEditor
          }

          Component {
            id: renameEditor
            PlainLine {
              id: nameField
              property bool renameArmed: false
              width: nameLoader.width
              maximumLength: 80
              placeholderText: "Name"
              foreground: root.foreground
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              fontPixelSize: Style.font.body

              Component.onCompleted: {
                Qt.callLater(function() {
                  if (root.renamingId !== row.entryId) return
                  nameField.load(row.shownLabel, true)
                  nameField.renameArmed = true
                  nameField.forceActiveFocus()
                })
              }
              onActiveFocusChanged: {
                if (!renameArmed || root.renamingId !== row.entryId) return
                root.renameFieldActive = activeFocus
                if (!activeFocus) nameField.commit()
              }
              onAccepted: function(value) { root.commitRename(row.entryId, value) }
              onRejected: root.cancelRename()
            }
          }

          Text {
            width: parent.width
            visible: detail !== ""
            text: detail
            textFormat: Text.PlainText
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight

            readonly property string detail: Model.rowDetail(row.entry, root.nameMap)
          }
        }

        PanelActionButton {
          id: moreBtn
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          visible: !row.noMenu
          iconText: "⋮"
          tooltipText: root.showingHidden ? "Rename or unhide" : "Rename or hide"
          foreground: root.foreground
          hoverColor: root.foreground
          fontFamily: root.fontFamily
          fontSize: Style.font.body
          hasCursor: row.rowSelected && root.actionFocused && !row.menuOpen
          onHovered: function(isHovered) {
            if (!isHovered) {
              if (rowMouse.containsMouse) root.actionFocused = false
              return
            }
            if (root.departing) return
            root.cursorActive = true
            root.selectedIndex = row.rowIndex
            root.actionFocused = true
            if (root.menuEntryId !== "" && root.menuEntryId !== row.entryId) root.menuEntryId = ""
          }
          onClicked: if (!root.departing) root.toggleRowMenu(row.entryId)
        }
      }

      Column {
        width: parent.width
        spacing: Style.spacing.xs
        visible: row.menuOpen

        Button {
          width: parent.width
          text: "Rename"
          leftAlign: true
          foreground: root.foreground
          fontFamily: root.fontFamily
          fontSize: Style.font.bodySmall
          verticalPadding: Style.space(4)
          horizontalPadding: Style.space(8)
          hasCursor: row.menuOpen && root.menuAction === 0
          onClicked: root.startRename(row.entryId)
          onHovered: function(isHovered) { if (isHovered) root.menuAction = 0 }
        }

        Button {
          width: parent.width
          text: root.showingHidden ? "Unhide" : "Hide"
          leftAlign: true
          foreground: root.foreground
          fontFamily: root.fontFamily
          fontSize: Style.font.bodySmall
          verticalPadding: Style.space(4)
          horizontalPadding: Style.space(8)
          hasCursor: row.menuOpen && root.menuAction === 1
          onClicked: {
            if (root.showingHidden) root.unhideEntry(row.entryId)
            else root.hideEntry(row.entryId)
          }
          onHovered: function(isHovered) { if (isHovered) root.menuAction = 1 }
        }
      }
    }

    Item {
      anchors.fill: parent
      clip: true

      Rectangle {
        id: beam
        width: Style.space(18)
        height: parent.height * 2
        y: -parent.height * 0.5
        rotation: -28
        transformOrigin: Item.Center
        color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.22)
      }

      NumberAnimation {
        id: shineSweep
        target: beam
        property: "x"
        from: -beam.width
        to: row.width
        duration: 520
        easing.type: Easing.OutCubic
      }
    }
  }

  component UsbRow: CursorSurface {
    id: stick

    property var entry: null
    property int rowIndex: 0

    readonly property string stickKey: entry && entry.key ? String(entry.key) : ""
    readonly property string shownLabel: entry && entry.label ? String(entry.label) : "USB drive"
    readonly property bool rowSelected: root.cursorActive && root.selectedIndex === rowIndex && !root.departing

    hasCursor: rowSelected
    onRowSelectedChanged: if (rowSelected) shineSweep.restart()
    foreground: root.foreground
    fill: root.hoverFill
    currentFill: root.selectedFill
    implicitHeight: rowBody.implicitHeight + Style.spacing.xl

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onContainsMouseChanged: if (containsMouse && !root.departing) {
        root.cursorActive = true
        if (root.selectedIndex !== stick.rowIndex) {
          root.selectedIndex = stick.rowIndex
          root.actionFocused = false
          if (root.menuEntryId !== "") root.menuEntryId = ""
        }
      }
      onClicked: {
        if (root.departing || root.renamingId !== "" || root.suppressActivate) return
        root.actionFocused = false
        root.beginUsbDeparture(stick.stickKey)
      }
    }

    PanelToolTip {
      visible: rowMouse.containsMouse && !root.departing
      text: "Reboot into " + Model.plain(stick.shownLabel)
      fontFamily: root.fontFamily
    }

    Column {
      id: rowBody
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.spacing.rowPaddingX
      anchors.rightMargin: Style.spacing.rowPaddingX
      spacing: Style.spacing.xs

      Item {
        id: mainLine
        width: parent.width
        implicitHeight: Math.max(usbGlyph.implicitHeight, info.implicitHeight)

        Text {
          id: usbGlyph
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: Model.usbIcon()
          textFormat: Text.PlainText
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.heading
        }

        Column {
          id: info
          anchors.left: usbGlyph.right
          anchors.leftMargin: Style.spacing.lg
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(1)

          Text {
            width: parent.width
            text: Model.plain(stick.shownLabel)
            textFormat: Text.PlainText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
          }

          Text {
            width: parent.width
            visible: detail !== ""
            text: detail
            textFormat: Text.PlainText
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight

            readonly property string detail: Model.usbDetail(stick.entry)
          }
        }
      }
    }

    Item {
      anchors.fill: parent
      clip: true

      Rectangle {
        id: beam
        width: Style.space(18)
        height: parent.height * 2
        y: -parent.height * 0.5
        rotation: -28
        transformOrigin: Item.Center
        color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.22)
      }

      NumberAnimation {
        id: shineSweep
        target: beam
        property: "x"
        from: -beam.width
        to: stick.width
        duration: 520
        easing.type: Easing.OutCubic
      }
    }
  }
}
