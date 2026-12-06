# <img src="assets/logo.svg" width="40" height="40" align="top" alt=""> Reboot into

[![Built for Omarchy: Plugin](https://raw.githubusercontent.com/tcballard/omarchy-badges/75975e5b5bf75e7ede3764bcd2950046f7abfe2c/badges/v1/omarchy-plugin.svg)](https://github.com/tcballard/omarchy-badges) [![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

An [Omarchy](https://omarchy.org/) bar plugin. The restart glyph sits in the top bar. Open it and the menu lists the operating systems in the firmware boot menu, plus a plugged-in removable USB drive that can boot. Pick one and the panel counts down, then reboots into that system for the next boot only.

![The Reboot into menu, listing firmware systems and a USB drive](assets/screenshot.jpg)

![The countdown after a system is chosen](screenshots/countdown.png)

- The popup uses the shell theme: the same surface, type, and hover fills as the built-in panels.
- Choosing a system does not reboot on the click. A short countdown lets you stay here or go now.
- Next boot is one-shot. The saved firmware boot order stays as it is.
- Rename or hide a firmware row in this plugin. The firmware menu is not rewritten.
- Listing USB drives reads disk metadata and mounts nothing. The loader is checked on the stick you pick. After a timeout or an interrupted mount, the volume is left mounted and next boot is not changed.

The menu reads the firmware boot list, so it works with Limine and with systemd-boot. It also works after Omarchy's Secure Boot switch, where that entry is called Omarchy Boot. With Secure Boot on, a USB stick only starts if its loader is signed. If it is not, the computer starts normally.

## Install

Omarchy with the Quickshell shell and UEFI firmware, plus `efibootmgr` and `jq`. Both ship with Omarchy.

```bash
omarchy plugin add https://github.com/07dcolem/omarchy-target-boot.git --enable
```

The icon lands on the right of the bar. Move it with:

```bash
omarchy bar move io.github.07dcolem.target-boot --section right
```

Setting the next boot needs a root-owned helper. The menu can list the firmware without it. A partitionless USB drive that does not already have an entry also needs the USB helper installed beside it. Install both once, in a terminal. The policy asks for the password every time. It does not remember it.

```bash
plugin=~/.config/omarchy/plugins/io.github.07dcolem.target-boot
sudo install -d -o root -g root -m 0755 /usr/local/libexec/io.github.07dcolem.target-boot
sudo install -o root -g root -m 0755 "$plugin/bin/supervise" /usr/local/libexec/io.github.07dcolem.target-boot/supervise
sudo install -o root -g root -m 0755 "$plugin/bin/arm-usb" /usr/local/libexec/io.github.07dcolem.target-boot/arm-usb
sudo install -o root -g root -m 0644 "$plugin/polkit/io.github.07dcolem.target-boot.policy" /usr/share/polkit-1/actions/io.github.07dcolem.target-boot.policy
```

`omarchy plugin update` does not replace those root-owned files. Run the same commands again after an update that changes `bin/supervise`, `bin/arm-usb`, or the policy file, and compare them with the installed copies if you are unsure. Opening the menu compares those three installed files with the copies in the plugin. If one is missing or the checksum differs, the menu shows the commands above. If a file cannot be read, the menu does not treat that as out of date. The helper creates `/var/lib/io.github.07dcolem.target-boot` when it records an entry. That directory is not installed by the commands above.

## Remove

```bash
omarchy plugin remove io.github.07dcolem.target-boot
```

That removes the plugin and its bar entry. The root-owned helpers, the polkit policy, and the creation record in `/var/lib/io.github.07dcolem.target-boot` are outside the plugin directory and stay until you delete them:

```bash
sudo rm -f /usr/local/libexec/io.github.07dcolem.target-boot/supervise /usr/local/libexec/io.github.07dcolem.target-boot/arm-usb /usr/share/polkit-1/actions/io.github.07dcolem.target-boot.policy
sudo rmdir /usr/local/libexec/io.github.07dcolem.target-boot
sudo rm -f /var/lib/io.github.07dcolem.target-boot/created.json
sudo rmdir /var/lib/io.github.07dcolem.target-boot
```

## Compatibility

- Supported Omarchy versions: Omarchy 4.5 and 4.6 with the Quickshell shell. UEFI firmware, and a computer with an x86_64, aarch64, or i386 CPU for the USB list.
- Last tested: Omarchy 4.6.0-1 with Qt 6.12.1 and Quickshell 0.3.2 on the author's MSI laptop, 2026-12-05. The plugin loaded and read the firmware list. The menu was last opened in an Omarchy 4.5.0-3 virtual machine, and `omarchy plugin validate .` passed there with Qt 6.12.0-3 on 2026-12-03.
- Known limitations: the USB pick-time check in 1.4.12 is covered by the script tests with saved disk listings and a stand-in for `udisksctl`. It has not yet been run against a physical stick. Qt 6.12 hides the shell palette unless colors are qualified, which 1.4.3 fixed. A stick whose only volume is NTFS or exFAT is not listed, because firmware boots from FAT.

## Usage

| Where | Action |
|---|---|
| Bar icon | left click opens the menu, right click reads the firmware and USB drives again |
| Operating system row | starts the countdown for that system |
| USB row | starts the countdown for that drive. There is no rename or hide |
| ⋮ on a firmware row | Rename or Hide |
| Hidden | lists the systems you hid, and shows one again |
| Stay here | cancels the countdown. Esc always does this too |
| Go now | skips the rest of the countdown. Shift+Enter does this too |
| Clear next boot | drops a next boot that is already armed |

The ⋮ menu sits at the end of each firmware row. **Rename** edits the name shown in this plugin. **Hide** takes that system off the list. **Hidden** at the bottom of the menu lists the systems you hid that are still in the firmware menu, and **Unhide** puts one back. A saved name or a hidden mark for an entry the firmware no longer has is dropped after a successful read. Rename and hide are saved on the widget. The firmware menu stays as it is. An inactive system shows in the main list again when **Show inactive entries** is on. A USB row has no ⋮ menu. A firmware row has no ⋮ menu when it points at the same partitioned stick. A firmware entry for a stick with no partition table keeps the menu.

A USB row appears when the stick is removable USB and its disk metadata could be UEFI media: an EFI system partition, a FAT, ISO, or UDF volume, or a partitionless stick of one of those types. Discovery reads that metadata and does not mount anything. The loader is checked on the stick you pick. A volume that is already mounted is read in place and left mounted. Otherwise that volume is mounted read-only for the check. Only a mount this process confirmed by its own successful `Mounted` line is unmounted. After a timeout or an interrupted mount, the volume is left mounted and next boot is not changed. The name is the volume label. The line under it is the size, and it says the loader is checked when you pick the stick. Right-click and `r` look again. Nothing is written until the countdown finishes.

The first time the menu opens, and the first time `target-boot list` is run in a terminal, it asks whether the system you are in should be shown as **Omarchy**. Either answer is remembered on the widget. Esc closes the menu without answering, so the question comes back next time. A list captured by another program, including the panel's own refresh, is not a terminal and is never asked. Windows keeps its own glyph. An Omarchy name uses the square Omarchy mark, in the menu color, at the same size.

Opening the menu puts a large circular restart arrow in the center and spins it. The arrow then settles faint behind the operating systems as they wipe in. A hovered or highlighted operating system gets one slanted shine. **Stay here** and **Go now** grow corner ticks and a star instead.

Keyboard, while the menu is open:

| Key | Action |
|---|---|
| `j` `k` ↑ ↓ | move. During the countdown, down and `j` highlight Go now, up and `k` highlight Stay here |
| `h` `l` ← → | leave the ⋮ button, or move onto it. During the countdown, left highlights Stay here and right highlights Go now |
| `Enter` `Space` | start the countdown, or run the highlighted Stay here / Go now button |
| `Shift+Enter` | during the countdown, go now |
| `.` | open Rename and Hide for the highlighted firmware system. A USB row has no menu |
| `Esc` | close that menu, leave Hidden, cancel the countdown, or close the menu |
| `r` | read the firmware and USB drives again |
| `Tab` | move to the next bar panel |

In the ⋮ menu, `j` and `k` move between Rename and Hide, and Enter runs the highlighted one. In Hidden, Enter shows the highlighted system again. A renamed name is what the countdown and the bar tooltip use. Clearing the field puts the firmware name back.

The current system is marked **This boot**. A system already chosen for the
following boot is marked **Next boot**.

### The countdown

Choosing a system does not reboot on the click. The menu crossfades into a
hold of about six seconds:

1. **4** — “Next boot will be …, just this once.” types out under the name.
2. **3** — “Setting next boot to …”
3. **2** — “The saved boot order stays as it is.”
4. **1** — “Rebooting into …”

The numeral fades and settles on each step. **Stay here** and **Go now** sit
side by side, each half the row. The highlight starts on Stay here. Arrow
keys move it from one button to the other, and Enter or Space runs the
highlighted one. Esc always returns to the list. At that point the firmware
has not been touched.

When the hold ends, the restart glyph pulses, next boot is set, and Omarchy
runs its own reboot (the “Rebooting” indicator, then windows close).

**Go now**, or Shift+Enter, runs the remaining numerals down in a blink, then
a short text cloud, “˚ ✦ poof ✦ ˚”, blooms and fades where the numeral was.
The reboot starts as that cloud disappears. A held key does not repeat that
skip, or the cancel, so each press counts once. From the moment Go now is
pressed, Stay here no longer cancels, and closing the menu does not either.
The firmware is still untouched until the cloud finishes and next boot is written.
On a machine without passwordless sudo, the polkit prompt appears after the
cloud.

Dismissing the menu during the hold cancels it, unless Go now was already
pressed. Once next boot has been written, the reboot continues.

## Files, settings, and what gets written

### What gets written

Picking a firmware system writes the one-shot **BootNext** variable
(`efibootmgr --bootnext`). The firmware consumes it on the next boot and then
drops it, so the boot after that follows the saved order again.

Picking a USB drive does that too. When the stick has a partition, and no
firmware entry already points at that partition and the fallback loader, the
helper creates one temporary entry with `efibootmgr --create-only`. That
flag adds the entry without putting it in the saved boot order. The helper
records the entry only when the stored load option matches that partition
and loader, and only then sets BootNext to the new id. An entry that already
points at that partition is selected instead, and no second entry is created.

A stick with no partition table, such as a copied installer image, has no
partition for that command to name. If this plugin already has one entry
whose stored vendor, product, interface, and full serial are that stick, the
next boot only selects that entry. The firmware text drops the last character
of the serial, so that text is not used to choose the entry. That is
one password prompt. Otherwise one root-owned helper writes the temporary
entry and selects it in the same prompt. The load option names the USB
device by its vendor, product, interface, and serial, and the fallback
loader. The helper checks that shape again before it writes. Those bytes are
the helper's standard input. They are not a path argument, and they are not
a file in the plugin directory. The saved boot order is not an argument of
either command. Some firmware adds the USB
device to the saved order on its own while that boot happens.

The label in firmware is always “Reboot into USB”. The operating-system list
leaves that entry out, including after firmware adds it to the saved order.
The USB section, the countdown, and the bar keep the volume label.

The helper records every boot entry it creates in
`/var/lib/io.github.07dcolem.target-boot/created.json`. The directory is mode
0700 and the file is mode 0600, both owned by root. The helper creates the
directory. Each record is the boot number, the exact stored load-option
bytes, a nonce, and the time the entry was written. Root deletes a boot
entry only when that record still names it and the live load option matches
those bytes. A label or a path supplied by the menu does not authorize a
delete. Entries created by earlier versions have no record and are left
alone. Older “Reboot into USB” entries can be removed by the user with
efibootmgr.

A previous “Reboot into USB” entry is removed only when that record matches,
it is not in the saved boot order, and the new next boot has been read back.
The saved order has to be the same one captured before that write. If it
changed, or the new entry is already in it, the helper deletes nothing. If
the new selection does not stick and the order is unchanged, the new entry
is removed only when BootNext does not name it and the record still matches,
and the entry BootNext already names stays. When a new partitionless entry
is written, that removal is part of the same prompt and comes after the new
BootNext. An entry you have put in the boot order yourself is left alone.

The saved boot order, the active flag on each entry, and the firmware
timeout stay as they are. After every write, the helper reads the menu back.
The reboot starts only when next boot matches what you picked, that entry
still identifies the selected drive, and the boot order is unchanged. If the
order changed, or the entry is a different drive, it stops and does not reboot.

Clearing an armed next boot is `efibootmgr --delete-bootnext`, which removes
that same one-shot variable. It does not delete the temporary USB entry.

Rename and hide are saved on the widget entry in `shell.json`.

Writing next boot needs root. The plugin drops the caller’s environment and
runs the installed supervisor. That supervisor is the program `pkexec` runs.
It then runs only the system copy of `efibootmgr`, or the root-owned USB
helper. It accepts setting BootNext, clearing BootNext, and the helper's
operations: arm a partitionless stick, create one partitioned USB entry,
delete one entry the helper recorded, and restore BootNext. It refuses
every other argument. The helper creates the partitioned entry and records
the stored load option. It deletes a boot entry only when that record names
the entry and the stored load option still matches. A label is not enough.
The partitionless helper receives boot ids only. Each of those operations
holds an exclusive lock from the firmware read until the program exits, so
one cannot rearm an entry while another is still deciding whether to delete
it. The helper holds that same lock itself, because it reads, records, and
deletes across several commands. The supervisor does not take the lock again
while the helper is running. The plugin does not hand `pkexec` a shell
string or a file from its own directory. The supervisor
kills that firmware program if the menu is closed or the wait runs out,
including after the password prompt has started it as root. Passwordless
`sudo` is used when the machine already allows that program without a
password. Otherwise `pkexec` asks through Omarchy’s polkit prompt, and that
prompt appears at the end of the countdown. The reboot itself runs as you,
through `omarchy system reboot`, because the logged-in session is already
allowed to reboot.

### Settings

Set these on the widget entry in `~/.config/omarchy/shell.json`, or in
Setup → Plugins.

| Key | Default | What it does |
|---|---|---|
| `showInactive` | `false` | Also list firmware entries marked inactive |
| `names` | none | Boot id to the name shown in the menu. Written by Rename |
| `hidden` | none | Boot ids left out of the main list. Written by Hide |

`names` and `hidden` are edited from the menu. A boot id is four hex digits, the same id `list` prints. A name is at most 80 characters, and at most 64 names and 64 hidden ids are kept. Example:

```json
{
  "id": "io.github.07dcolem.target-boot",
  "names": { "0001": "Windows" },
  "hidden": ["0007"]
}
```

### Scripting

The panel talks to `bin/target-boot`. From a shell:

```bash
~/.config/omarchy/plugins/io.github.07dcolem.target-boot/bin/target-boot list
~/.config/omarchy/plugins/io.github.07dcolem.target-boot/bin/target-boot reboot-into 0001
~/.config/omarchy/plugins/io.github.07dcolem.target-boot/bin/target-boot bootnext 0001
~/.config/omarchy/plugins/io.github.07dcolem.target-boot/bin/target-boot clear-next
~/.config/omarchy/plugins/io.github.07dcolem.target-boot/bin/target-boot reboot-into-usb KEY
```

`list` is JSON. Plugged-in drives are under `usb`, and each `key` is what
`reboot-into-usb` and `bootnext-usb` accept. The panel sends that key only.
The key is a hash of that drive's disk, partition, serial, partuuid, and
loader, so two drives do not share one. The write looks the key up again
and refuses it unless it names exactly one drive that is still removable
USB with the same serial. A duplicate key does not change next boot.

`reboot-into` sets next boot and reboots. `bootnext` sets next
boot and returns, which is the way to arm a system without leaving this one.
`clear-next` removes it. `--dry-run` prints the exact argv and does not touch
the firmware. A saved listing (`--fixture`, `--usb-fixture`) is refused when
the command would actually write.

From the running shell:

```bash
omarchy-shell io.github.07dcolem.target-boot toggle
omarchy-shell io.github.07dcolem.target-boot list
omarchy-shell io.github.07dcolem.target-boot rebootInto 0001
```

`rebootInto` opens the menu and starts the same countdown. It does not skip
the hold. Go now and Shift+Enter do that from the panel.

### How it works

`Panel.qml` is the bar widget and the popup. `Model.js` is the countdown copy,
the row text, the name map, the hidden list, the USB rows, and the JSON parsing, with no
processes in it. `bin/target-boot` decides what to write. The installed
supervisor is the program that runs `efibootmgr` as root. The USB list is
built from disk metadata and does not mount anything. The loader is checked
on the stick you pick, just before next boot changes. A volume that is
already mounted is read in place and left mounted. Otherwise that one volume
is mounted read-only (`ro,nosuid,nodev,noexec`) for the check. Only a mount
this process confirmed by its own successful `Mounted` line is unmounted.
After a timeout or an interrupted mount, the volume is left mounted and next
boot is not changed. The loader
path written to firmware is only `\EFI\BOOT\BOOTX64.EFI`, `\EFI\BOOT\BOOTIA32.EFI`,
or `\EFI\BOOT\BOOTAA64.EFI`.

Device paths and labels are firmware data. Every line of text in the panel is
plain text, and labels are passed to `jq` as arguments, so a name cannot
become a command or markup.

A saved `efibootmgr` listing can be passed with `--fixture` for tests. A
fixture is refused when the command would actually write.

```bash
node test/model.test.js
bash test/script.test.sh
omarchy plugin validate .
```

## Changelog

### 1.4.18

- The menu works after Omarchy's systemd-boot and Secure Boot switch. The new "Omarchy Boot" entry shows with the Omarchy icon.
- When Secure Boot is on and a USB stick is listed, the menu notes that the stick only starts if its loader is signed. If it is not, the computer starts normally.
- Saved names and hidden entries for boot entries that no longer exist are dropped after a successful firmware read.
- The root helper is unchanged, so it does not need to be reinstalled.
- USB sticks that have a partition table now show in the menu. The drive list was read in a form that dropped partitions on current util-linux.

### 1.4.17

- Opening the panel checks the installed root helper and the polkit policy against the copies shipped with this plugin. If a file is missing or its checksum differs, the panel shows the reinstall commands, which can be copied by clicking them. `omarchy plugin update` still does not refresh those root-owned files.
- A file that exists but cannot be read is left unchecked. The panel does not call that missing or out of date, and it does not show the reinstall commands.

### 1.4.16

- A USB entry on a partition is recorded only when the stored entry exactly matches what was asked for (label, partition, and loader), checked under the firmware lock. Otherwise it is not recorded, next boot is not changed, and the entry is left in place.
- Next boot is set only after the new entry is verified and recorded. If that then fails, next boot is put back only while it still names the new entry and its stored bytes still match. A selection made by something else is left alone.
- The partitionless path records the bytes it wrote and refuses when the stored entry differs.
- Reinstall the root helper after this update. Changed file: `bin/arm-usb`. `bin/supervise` and polkit are unchanged.

### 1.4.15

- Root deletes a boot entry only when this helper's own root-owned record (`/var/lib/io.github.07dcolem.target-boot/created.json`) names that entry and the stored load option matches the recorded bytes exactly. Caller-supplied identity no longer authorizes a delete.
- If a partitioned entry is created and the creation record cannot be written, or the readback does not match, next boot is restored or cleared only while it still names that entry. A missing previous entry clears next boot. The new entry is left in place, and the saved boot order is not changed.
- Entries created by earlier versions have no record, so they are left alone. Older "Reboot into USB" entries can be removed by the user with efibootmgr.
- Reinstall the root helper after this update. The files that changed are `bin/arm-usb` and `bin/supervise`. The polkit policy did not change. The helper creates the record directory itself.

### 1.4.14

- Recovery changes next boot only while it still holds the value this operation set and the entry still has this operation's exact load-option identity. Otherwise next boot is left as is and reported.
- A selection is treated as retained only when its stored load option matches exactly.
- The root helper accepts `arm-usb --restore`, and the supervisor accepts that one shape. Compare and restore run under the firmware lock. Reinstall the root helper after this update.

### 1.4.13

- The bar icon, the panel header, the countdown mark, and the open-menu background animation now use the logo glyph (restart arrow around a target dot) in theme colors, with no tile.
- The previous one-shot boot entry is not removed until the new next boot is set and verified. If a restore would point at a missing entry, next boot is cleared instead.

### 1.4.12

- After a timeout or an interrupted mount, the volume is left mounted and next boot is not changed. Only a mount this process confirmed by its own successful `Mounted` line is unmounted.

### 1.4.11

- The USB list is built from disk metadata and does not mount anything. The loader is checked on the stick you pick, just before next boot changes. A volume that is already mounted is read in place and left mounted. Otherwise that one volume is mounted read-only (`ro,nosuid,nodev,noexec`) for the check and unmounted again. Only a mount this plugin made and confirmed is unmounted.

### 1.4.10

- A USB row key is a hash of that drive's disk, partition, serial, partuuid, and loader. Two drives no longer share a key. The countdown and the firmware write both require the key to name exactly one drive, and a duplicate is refused before next boot changes.
- If a check fails after next boot was changed, BootNext is put back to the value from before that write, and a boot entry created by that write is removed when the saved boot order is unchanged. The restore is read back. If it did not stick, the failure says next boot could not be restored.
- A USB volume is mounted during discovery only to read the fallback loader, and only when it is not already mounted. The mount is read-only (`ro,nosuid,nodev,noexec`). The process that mounted it unmounts it when the scan ends or is stopped. A volume that was already mounted is left mounted.

### 1.4.9

- A partitioned stick is named by its HD() partition, the GPT uuid or the MBR disk signature, before next boot changes. A label and a loader are not that name. A partition that cannot be named is refused before the firmware write. The partitionless helper reads the stored load option back and requires those bytes before it sets next boot and again before it removes the previous entry. If that check fails, the previous entry stays.

### 1.4.8

- A partitionless stick is selected again only when the stored load option has that stick's vendor, product, interface, and full serial. The firmware text drops the last serial character, so that text is not the identity. After the write, next boot has to name an entry that still identifies the selected drive.

### 1.4.7

- Next-boot operations take one exclusive lock and hold it from the firmware read through the following delete. Another operation from this plugin cannot rearm an entry in that gap.

### 1.4.6

- After a partitionless USB write, cleanup compares the saved boot order with the order from before that write. If the order changed, or the new entry is already in it, the helper deletes nothing.

### 1.4.5

- Switching USB drives no longer removes the armed entry before the new next boot is read back. If the new selection does not stick, that armed entry stays. The supervisor also refuses to delete the entry BootNext names.

### 1.4.4

- The installed supervisor refuses any firmware argument that is not a one-shot next boot. It can set BootNext, clear BootNext, add one temporary “Reboot into USB” entry that stays out of the saved order, or remove such an entry when it is not in that order. A partitionless drive still receives boot ids only.

### 1.4.3

- Theme colors come from `Commons.Color`. Qt 6.12 has its own `Color` type, and a bare `Color.foreground` no longer reads the shell palette.

### 1.4.2

- Setting next boot runs a root-owned helper. If the menu is closed or the wait runs out, that helper kills the firmware program, including after the password prompt has started it as root.
- The menu still lists firmware without the helper. Install the helper once. The partitionless USB helper installs beside it.

### 1.4.1

- The boot menu stops waiting after 20 seconds. A reboot or a clear of next boot stops waiting after 3 minutes, which leaves time to answer the password prompt, and the menu is usable again after that.
- Closing the menu stops the helper and the programs it started, including a password prompt that is still open.
- A helper that fails to start no longer leaves the menu busy.
- A finished firmware read is applied, so the menu does not stay on “Reading firmware…”.

### 1.4.0

- A plugged-in removable USB drive with `\EFI\BOOT\BOOTX64.EFI`, or the 32-bit or ARM fallback, is listed in its own section. Choosing it counts down, then sets next boot to that drive.
- A partitioned stick gets a temporary `efibootmgr --create-only` entry, so the saved boot order is not changed. A stick with no partition table is armed in one password prompt by a root-owned helper, or the existing entry for that stick is selected. The menu shows the volume label.
- USB rows have no rename or hide menu. A firmware row has no menu when it points at the same partitioned stick.
- The temporary “Reboot into USB” entry stays out of the operating-system list.

### 1.3.2

- The menu loads on a shell that does not already provide a scrollbar type. The list scrollbar comes from Qt Quick Controls.

### 1.3.1

- Rename uses a one-line editor that handles typing itself. It is created only while the menu is open and that row is being renamed. The name stays within 80 characters.

### 1.3.0

- The menu opens on a large spinning circular restart arrow. It then sits faint behind the operating systems.
- The first time you open the menu, or run `target-boot list` in a terminal, you can name the current boot Omarchy. That row uses the square Omarchy mark. Windows keeps its own glyph.
- Hovering an operating system runs a slanted shine. Stay here and Go now use corner ticks and a star.

### 1.2.1

- Rename opens one plain-text field for the row being edited, and only while that field is open.

### 1.2.0

- The countdown is four beats, about six seconds. The new first line is “Next boot will be …, just this once.”
- **Stay here** and **Go now** share one row. Arrow keys move the highlight between them, and Enter or Space runs the highlighted button. The highlight starts on Stay here. Go now ticks the remaining numerals down, plays a short “poof” cloud, and starts the reboot. Shift+Enter does the same from either button. Esc still cancels, until Go now has been pressed.

### 1.1.0

- Each operating system row has a ⋮ menu with Rename and Hide.
- Rename stores a display name on the widget as `names` in `shell.json`. The firmware name is unchanged, and clearing the field restores it. The list, the countdown, and the bar tooltip use the display name.
- Hide stores boot ids as `hidden` on that same entry. Hidden lists them, including an id the firmware no longer has, and Unhide puts one back in the main list.

### 1.0.1

- Reboot still runs when passwordless `sudo` is unavailable. Elevation is `pkexec /usr/bin/efibootmgr`, without a leading `--`.

## License

[MIT](LICENSE). Copyright (c) 2026 Dylan Coleman.
