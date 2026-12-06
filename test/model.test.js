"use strict"

const assert = require("assert")
const Model = require("../Model.js")

function entry(partial) {
  return Object.assign({
    id: "0001",
    active: true,
    label: "Example",
    file: "",
    path: "",
    current: false,
    next: false
  }, partial)
}

assert.strictEqual(Model.normalizeId("000a"), "000A")
assert.strictEqual(Model.normalizeId(" 0005 "), "0005")
assert.strictEqual(Model.normalizeId("00015"), "")
assert.strictEqual(Model.normalizeId("0001;reboot"), "")
assert.strictEqual(Model.normalizeId("next"), "")

assert.strictEqual(Model.plain("Windows <img>"), "Windows img")
assert.strictEqual(Model.plain("A & B <x>"), "A  B x")

assert.strictEqual(Model.iconFor(entry({ label: "Windows Boot Manager" })), "󰖳")
assert.strictEqual(Model.iconFor(entry({ file: "\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI", label: "OS" })), "󰖳")
assert.strictEqual(Model.iconFor(entry({ label: "Limine" })), "󰋊")
assert.strictEqual(Model.iconFor(entry({ label: "Omarchy" })), Model.omarchyIcon())
assert.strictEqual(Model.iconFor(entry({ id: "0005", label: "Limine" }), { "0005": "Omarchy" }), Model.omarchyIcon())
assert.strictEqual(Model.iconFor(entry({ label: "Windows", file: "omarchy" })), "󰖳")

assert.strictEqual(Model.omarchyIcon(), "omarchy")
assert.notStrictEqual(Model.iconFor(entry({ label: "Limine" })), Model.omarchyIcon())
const mark = Model.omarchyMarkRows()
assert.strictEqual(mark.length, 15)
assert.ok(mark.every((row) => row.length === 15 && /^[01]+$/.test(row)))
assert.ok(mark[0].includes("1") && mark[13].includes("0"))

const limine = { entries: [entry({ id: "0005", label: "Limine", current: true })] }
assert.deepStrictEqual(Model.offerTarget(limine, {}, false), { id: "0005", label: "Limine" })
assert.strictEqual(Model.offerTarget(limine, {}, true), null)
assert.strictEqual(Model.offerTarget(limine, { "0005": "Omarchy" }, false), null)
assert.strictEqual(Model.offerTarget({ entries: [entry({ id: "0001", label: "Windows", current: false })] }, {}, false), null)
assert.strictEqual(Model.offerLine("Limine"), "This boot is Limine. Call it Omarchy in this menu?")
assert.ok(!Model.offerLine("x".repeat(200)).includes("x".repeat(81)))

const firmware = {
  entries: [
    entry({ id: "0005", label: "Limine", current: true }),
    entry({ id: "0001", label: "Windows Boot Manager" }),
    entry({ id: "0007", label: "Hidden", active: false })
  ]
}
assert.deepStrictEqual(Model.visibleEntries(firmware, false).map((item) => item.id), ["0005", "0001"])
assert.deepStrictEqual(Model.visibleEntries(firmware, true).map((item) => item.id), ["0005", "0001", "0007"])
assert.deepStrictEqual(
  Model.visibleEntries(firmware, true, ["0001", "nope", "0001"]).map((item) => item.id),
  ["0005", "0007"]
)
assert.deepStrictEqual(Model.hiddenEntries(firmware, ["0001", "9999", "0007"]).map((item) => item.id), ["0001", "0007"])
assert.deepStrictEqual(Model.hiddenEntries(firmware, ["9999"]), [])
assert.strictEqual(Model.entryById(firmware.entries, "0001").label, "Windows Boot Manager")
assert.strictEqual(Model.entryById(firmware.entries, "nope"), null)
assert.strictEqual(Model.indexOfCurrent(Model.visibleEntries(firmware, false)), 0)
assert.strictEqual(Model.moveIndex(0, -1, 3), 0)
assert.strictEqual(Model.moveIndex(2, 1, 3), 2)
assert.strictEqual(Model.moveIndex(1, 1, 3), 2)

assert.strictEqual(
  Model.rowDetail(entry({ current: true, file: "\\EFI\\LIMINE\\LIMINE_X64.EFI" })),
  "This boot  ·  \\EFI\\LIMINE\\LIMINE_X64.EFI"
)
assert.strictEqual(Model.rowDetail(entry({ active: false, next: true })), "Next boot  ·  Inactive")
assert.strictEqual(
  Model.rowDetail(entry({ id: "0001", label: "Windows Boot Manager", current: true }), { "0001": "Work" }),
  "This boot  ·  Windows Boot Manager"
)
assert.strictEqual(
  Model.rowDetail({ id: "9999", label: "", missing: true, active: false }),
  "Not in the firmware menu"
)

assert.strictEqual(Model.cleanName("  Work\n<box>  "), "Workbox")
assert.strictEqual(Model.cleanName("A & B"), "A  B")
assert.strictEqual(Model.cleanName("x".repeat(90)).length, 80)
assert.strictEqual(Model.displayLabel(entry({ id: "0001", label: "Windows Boot Manager" }), { "0001": "Work" }), "Work")
assert.strictEqual(Model.displayLabel(entry({ id: "0001", label: "Windows Boot Manager" }), {}), "Windows Boot Manager")
assert.strictEqual(Model.displayLabel({ id: "9999", label: "", missing: true }, {}), "9999")
assert.strictEqual(Model.storedName("Windows Boot Manager", "  Windows Boot Manager "), "")
assert.strictEqual(Model.storedName("Windows Boot Manager", "Work"), "Work")
assert.strictEqual(Model.storedName("", "   "), "")

assert.deepStrictEqual(Model.sanitizeNames({ "0001": "Work", "bad": "Nope", "0002": 4, "0003": "  " }), { "0001": "Work" })
assert.deepStrictEqual(Model.sanitizeHidden(["0001", "0001", "zz", "000A"]), ["0001", "000A"])
assert.deepStrictEqual(Model.withName({ "0001": "Work" }, "0001", ""), {})
assert.deepStrictEqual(Model.withName({}, "0001", "Work"), { "0001": "Work" })
assert.deepStrictEqual(Model.withName({}, "next", "Work"), {})
assert.deepStrictEqual(Model.withHidden(["0001"], "0005", true), ["0001", "0005"])
assert.deepStrictEqual(Model.withHidden(["0001", "0005"], "0001", false), ["0005"])
assert.deepStrictEqual(Model.withHidden(["0001"], "0001", true), ["0001"])

const many = {}
for (let n = 0; n < 64; n++) many[n.toString(16).toUpperCase().padStart(4, "0")] = "Name"
assert.strictEqual(Object.keys(Model.withName(many, "0040", "Extra")).length, 64)
assert.strictEqual(Model.withName(many, "0000", "Renamed")["0000"], "Renamed")
assert.strictEqual(Model.withHidden(Object.keys(many), "0040", true).length, 64)

assert.strictEqual(Model.departingLine(4, "Windows Boot Manager"), "Next boot will be Windows Boot Manager, just this once")
assert.strictEqual(Model.departingLine(3, "Windows Boot Manager"), "Setting next boot to Windows Boot Manager")
assert.strictEqual(Model.departingLine(2, "Windows Boot Manager"), "The saved boot order stays as it is")
assert.strictEqual(Model.departingLine(1, "Windows Boot Manager"), "Rebooting into Windows Boot Manager")
assert.strictEqual(Model.departingLine(0, "Windows Boot Manager"), "Rebooting into Windows Boot Manager")
assert.strictEqual(Model.departingLine(4, "  "), "Next boot will be this operating system, just this once")
assert.strictEqual(Model.departingLine(3, "  "), "Setting next boot to this operating system")

let step = { countdown: Model.countdownStart(), commit: false }
const seen = [step.countdown]
while (!step.commit) {
  step = Model.stepCountdown(step.countdown)
  seen.push(step.countdown)
}
assert.deepStrictEqual(seen, [4, 3, 2, 1, 0])
assert.strictEqual(step.commit, true)
assert.strictEqual(Model.countdownStart(), 4)
assert.strictEqual(Model.holdMs(), 1500)
assert.strictEqual(Model.flickMs(), 90)
assert.strictEqual(Model.poofMs(), 400)
assert.strictEqual(Model.poofText(), "˚ ✦ poof ✦ ˚")
assert.deepStrictEqual(Model.rushPlan(4), [3, 2, 1])
assert.deepStrictEqual(Model.rushPlan(2), [1])
assert.deepStrictEqual(Model.rushPlan(1), [])
assert.strictEqual(Model.moveDepartChoice(0, -1, 0), 0)
assert.strictEqual(Model.moveDepartChoice(1, -1, 0), 0)
assert.strictEqual(Model.moveDepartChoice(0, 1, 0), 1)
assert.strictEqual(Model.moveDepartChoice(1, 0, -1), 0)
assert.strictEqual(Model.moveDepartChoice(0, 0, 1), 1)
assert.strictEqual(Model.moveDepartChoice(1, 0, 0), 1)
assert.strictEqual(Model.moveDepartChoice(0, 0, 0), 0)
assert.ok(Model.typeMs() > 0)

const payload = Model.parsePayload('{"ok":true,"bootOrder":["0005"],"entries":[{"id":"0005"}]}')
assert.strictEqual(payload.ok, true)
assert.strictEqual(payload.entries[0].id, "0005")
assert.strictEqual(Model.parsePayload('{"ok":false,"error":"nope"}').error, "nope")
assert.strictEqual(Model.parsePayload("").ok, false)
assert.strictEqual(Model.parsePayload("{").ok, false)

assert.strictEqual(Model.offerTarget({
  entries: [entry({ id: "0005", label: "Limine", current: true, removable: true })]
}, {}, false), null)
assert.strictEqual(Model.offerTarget({
  entries: [entry({ id: "0005", label: "Reboot into USB", current: true, owned: true })]
}, {}, false), null)

const ownedFirmware = {
  entries: [
    entry({ id: "0005", label: "Limine", current: true, owned: false, inOrder: true }),
    entry({ id: "0008", label: "Reboot into USB", owned: true, inOrder: false }),
    entry({ id: "0009", label: "Reboot into USB", owned: true, inOrder: true })
  ]
}
assert.deepStrictEqual(Model.visibleEntries(ownedFirmware, true).map((item) => item.id), ["0005"])

const rawUsb = []
for (let n = 0; n < 9; n++) {
  rawUsb.push({
    key: "STICK" + n + "-1",
    label: n === 0 ? "  DVD_ROM<img>  " : "Drive " + n,
    size: n === 0 ? "28.7G" : "1G",
    loaderName: "BOOTX64.EFI",
    disk: "/dev/sda",
    serial: "SECRET",
    existingId: n === 1 ? "0006" : "",
    next: false
  })
}
rawUsb.push({ key: "../sda", label: "Bad", size: "1G", loaderName: "BOOTX64.EFI" })
rawUsb.push({ key: "OTHER-1", label: "Windows", size: "1G", loaderName: "bootmgfw.efi" })
const usb = Model.sanitizeUsb(rawUsb)
assert.strictEqual(usb.length, 8)
assert.strictEqual(usb[0].label, "DVD_ROMimg")
assert.strictEqual(usb[0].size, "28.7G")
assert.strictEqual(usb[0].disk, undefined)
assert.strictEqual(usb[0].serial, undefined)
assert.strictEqual(usb[1].existingId, "0006")
assert.ok(!usb.some((item) => item.key === "../sda" || item.key === "OTHER-1"))

const oneStick = {
  bootNext: "0008",
  entries: [entry({ id: "0008", label: "Reboot into USB", owned: true, next: true })],
  usb: [{ key: "ABCD1234-1", label: "DVD_ROM", size: "28.7G", loaderName: "BOOTX64.EFI", existingId: "", next: false }]
}
assert.strictEqual(Model.nextBootLabel(oneStick, {}), "DVD_ROM")
assert.strictEqual(Model.presentUsb(oneStick, false)[0].next, true)
assert.deepStrictEqual(Model.presentUsb(oneStick, true), [])
assert.strictEqual(Model.usbDetail(Model.presentUsb(oneStick, false)[0]), "Next boot  ·  28.7G  ·  Checked when picked")

const twoSticks = {
  bootNext: "0008",
  entries: [entry({ id: "0008", label: "Reboot into USB", owned: true, next: true })],
  usb: [
    { key: "AAAA-1", label: "One", size: "1G", loaderName: "BOOTX64.EFI" },
    { key: "BBBB-1", label: "Two", size: "2G", loaderName: "BOOTIA32.EFI" }
  ]
}
assert.strictEqual(Model.nextBootLabel(twoSticks, {}), "USB drive")
assert.strictEqual(Model.usbMatch(twoSticks, "BBBB-1").label, "Two")
assert.strictEqual(Model.usbMatch(twoSticks, "AAAA-1").label, "One")
assert.strictEqual(Model.usbMatch(twoSticks, "MISSING-1"), null)

const ambiguousUsb = {
  usb: [
    { key: "SAME-1", label: "One", size: "1G", loaderName: "BOOTX64.EFI" },
    { key: "SAME-1", label: "Two", size: "2G", loaderName: "BOOTX64.EFI" },
    { key: "ONLY-1", label: "Three", size: "3G", loaderName: "BOOTX64.EFI" }
  ]
}
assert.strictEqual(Model.usbMatch(ambiguousUsb, "SAME-1"), null)
assert.strictEqual(Model.usbMatch(ambiguousUsb, "ONLY-1").label, "Three")
assert.deepStrictEqual(Model.sanitizeUsb(ambiguousUsb.usb).map((item) => item.key), ["ONLY-1"])
assert.strictEqual(Model.nextBootLabel({
  bootNext: "0001",
  entries: [entry({ id: "0001", label: "Windows Boot Manager", next: true })],
  usb: []
}, { "0001": "Windows" }), "Windows")

const matched = {
  bootNext: "0006",
  entries: [entry({ id: "0006", label: "UEFI OS", next: true })],
  usb: [{ key: "ABCD1234-1", label: "DVD_ROM", size: "28.7G", loaderName: "BOOTX64.EFI", existingId: "0006", next: true }]
}
assert.strictEqual(Model.nextBootLabel(matched, {}), "DVD_ROM")
assert.strictEqual(Model.usbIcon(), "󰕓")

assert.strictEqual(Model.listDeadlineMs(), 20000)
assert.strictEqual(Model.actionDeadlineMs(), 180000)
assert.strictEqual(Model.helperDeadlineMs(), 20000)
assert.strictEqual(Model.parseHelperStatus('{"ok":true,"status":"ok"}\n'), "ok")
assert.strictEqual(Model.parseHelperStatus('{"ok":true,"status":"stale"}'), "stale")
assert.strictEqual(Model.parseHelperStatus('{"ok":true,"status":"unknown"}'), "unknown")
assert.strictEqual(Model.parseHelperStatus('{"ok":true,"status":"missing"}'), "unknown")
assert.strictEqual(Model.parseHelperStatus('{"ok":false,"status":"stale"}'), "unknown")
assert.strictEqual(Model.parseHelperStatus('{"ok":true,"status":"stale","commands":"sudo install"}'), "stale")
assert.strictEqual(Model.parseHelperStatus(""), "unknown")
assert.strictEqual(Model.parseHelperStatus("not json"), "unknown")
assert.strictEqual(Model.parseHelperStatus('{"ok":true}'), "unknown")
assert.strictEqual(Model.parseHelperStatus("[1,2]"), "unknown")
assert.strictEqual(Model.processStop(true, 1, 1, -1), "running")
assert.strictEqual(Model.processStop(false, 1, -1, -1), "failed-start")
assert.strictEqual(Model.processStop(false, 2, 1, 1), "failed-start")
assert.strictEqual(Model.processStop(false, 1, 1, -1), "exited")
assert.strictEqual(Model.processStop(false, 1, 1, 1), "settled")

const omarchyBoot = entry({
  id: "0000",
  label: "Omarchy Boot",
  file: "\\EFI\\systemd\\systemd-bootx64.efi",
  path: "HD(1,GPT,0a8bf0ff-1cba-46c1-8769-bc6557984e51,0x800,0x400000)/\\EFI\\systemd\\systemd-bootx64.efi",
  current: true
})
const windowsBoot = entry({
  id: "0001",
  label: "Windows Boot Manager",
  file: "\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI"
})
const uefiOs = entry({
  id: "0006",
  label: "UEFI OS",
  file: "\\EFI\\BOOT\\BOOTX64.EFI"
})
assert.strictEqual(Model.iconFor(omarchyBoot), Model.omarchyIcon())
assert.strictEqual(Model.iconFor(windowsBoot), "󰖳")
assert.strictEqual(Model.iconFor(uefiOs), "󰋊")
assert.strictEqual(Model.offerTarget({ entries: [omarchyBoot, windowsBoot, uefiOs] }, {}, false), null)

const secureNote = "Secure Boot is on. A USB stick only starts if its loader is signed. If it is not, this computer starts normally."
const secureUsb = {
  secureBoot: true,
  entries: [omarchyBoot],
  usb: [{ key: "ABCD1234-1", label: "DVD_ROM", size: "28.7G", loaderName: "BOOTX64.EFI" }]
}
assert.strictEqual(Model.secureBootNote(secureUsb), secureNote)
assert.strictEqual(Model.secureBootNote(Object.assign({}, secureUsb, { secureBoot: false })), "")
assert.strictEqual(Model.secureBootNote({ entries: [omarchyBoot], usb: secureUsb.usb }), "")
assert.strictEqual(Model.secureBootNote({ secureBoot: true, entries: [omarchyBoot], usb: [] }), "")
assert.strictEqual(Model.secureBootNote({ secureBoot: true, entries: [omarchyBoot] }), "")

const bootEntries = [omarchyBoot, windowsBoot]
assert.deepStrictEqual(
  Model.pruneStale({ "0000": "Home", "0005": "Old Limine" }, ["0001", "0007"], bootEntries),
  { names: { "0000": "Home" }, hidden: ["0001"] }
)
const goodFirmware = { ok: true, entries: bootEntries }
const pruned = Model.prunePreferences(
  goodFirmware,
  { "0000": "Home", "0005": "Old Limine" },
  ["0001", "0007"],
  true,
  false
)
assert.deepStrictEqual(pruned.names, { "0000": "Home" })
assert.deepStrictEqual(pruned.hidden, ["0001"])
assert.strictEqual(pruned.offerSeen, true)
const failedRead = Model.parsePayload('{"ok":false,"error":"Could not read the EFI boot entries. efibootmgr failed"}')
assert.strictEqual(Model.prunePreferences(failedRead, { "0005": "Keep me" }, ["0007"], true, false), null)
assert.strictEqual(Model.prunePreferences({ ok: true, entries: [] }, { "0005": "Keep me" }, ["0007"], true, false), null)
assert.strictEqual(Model.prunePreferences({ ok: true }, { "0005": "Keep me" }, ["0007"], true, false), null)
assert.strictEqual(Model.prunePreferences(goodFirmware, { "0005": "Keep me" }, ["0007"], true, true), null)
assert.strictEqual(Model.prunePreferences(goodFirmware, { "0000": "Home" }, ["0001"], true, false), null)
const dropped = Model.prunePreferences(goodFirmware, { "0005": "Gone" }, [], false, false)
assert.strictEqual(dropped.offerSeen, false)
assert.deepStrictEqual(dropped.names, {})
assert.deepStrictEqual(dropped.hidden, [])

console.log("model.test.js ok")
