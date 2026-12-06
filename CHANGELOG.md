# Changelog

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
