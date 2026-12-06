#!/usr/bin/env bash
# Parser and safety checks for bin/target-boot. No firmware writes.
set -euo pipefail

root=$(cd -- "$(dirname -- "$0")/.." && pwd)
cli=$root/bin/target-boot
fix=$root/test/fixtures/sample.txt

[[ -x $cli ]] || chmod +x "$cli"
[[ $("$cli" --version) == "$(jq -r .version "$root/manifest.json")" ]]

mkdir -p -- "$root/test/fixtures"
# Real tabs, matching efibootmgr. The Windows line carries the optional-data
# tail that must not leak into the file path.
printf '%s\n' \
  'BootCurrent: 0005' \
  'BootNext: 0001' \
  'Timeout: 1 seconds' \
  'BootOrder: 0005,0001,0006' \
  $'Boot0001* Windows Boot Manager\tHD(1,GPT,fb2c4c40-17fc-01d9-2022-967dfe8bec00,0x800,0x12ab9b)/\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI57494e444f5753' \
  $'Boot0005* Limine\tHD(1,GPT,0a8bf0ff-1cba-46c1-8769-bc6557984e51,0x800,0x400000)/\\EFI\\LIMINE\\LIMINE_X64.EFI' \
  $'Boot0006* UEFI OS\tHD(1,GPT,0a8bf0ff-1cba-46c1-8769-bc6557984e51,0x800,0x400000)/\\EFI\\BOOT\\BOOTX64.EFI0000424f' \
  $'Boot0007  Hidden Loader\tHD(1,GPT,aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee,0x800,0x1000)/\\EFI\\HIDDEN\\BOOTX64.EFI' \
  $'Boot0008* Reboot into USB\tHD(1,GPT,11111111-2222-3333-4444-555555555555,0x800,0x1000)/\\EFI\\BOOT\\BOOTX64.EFI' \
  >"$fix"

usb=$root/test/fixtures/usb.json
match=$root/test/fixtures/usb-match.json
cat >"$usb" <<'EOF'
[
  {
    "key": "ABCD1234-1",
    "label": "DVD_ROM",
    "size": "28.7G",
    "loader": "\\EFI\\BOOT\\BOOTX64.EFI",
    "loaderName": "BOOTX64.EFI",
    "disk": "/dev/sdz",
    "part": 1,
    "partuuid": "cccccccc-dddd-eeee-ffff-000000000001",
    "model": "SanDisk Cruzer",
    "serial": "ABCD1234"
  }
]
EOF
cat >"$match" <<'EOF'
[
  {
    "key": "MATCHSTICK-2",
    "label": "VENTOY",
    "size": "57G",
    "loader": "\\EFI\\BOOT\\BOOTX64.EFI",
    "loaderName": "BOOTX64.EFI",
    "disk": "/dev/sdy",
    "part": 1,
    "partuuid": "0a8bf0ff-1cba-46c1-8769-bc6557984e51",
    "model": "SanDisk",
    "serial": "MATCHSTICK"
  }
]
EOF

list=$("$cli" list --fixture "$fix")
jq -e '
  .ok == true
  and .bootCurrent == "0005"
  and .bootNext == "0001"
  and .bootOrder == ["0005","0001","0006"]
  and ([.entries[].id] == ["0005","0001","0006","0007","0008"])
  and (.entries[0].label == "Limine" and .entries[0].current == true and .entries[0].active == true)
  and (.entries[1].label == "Windows Boot Manager" and .entries[1].next == true)
  and (.entries[1].file == "\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI")
  and (.entries[2].file == "\\EFI\\BOOT\\BOOTX64.EFI")
  and (.entries[3].active == false and .entries[3].label == "Hidden Loader")
  and (.entries[4].label == "Reboot into USB" and .entries[4].owned == true and .entries[4].inOrder == false and .entries[4].removable == true)
  and .usb == []
' <<<"$list" >/dev/null

boot=$root/test/fixtures/systemd-boot.txt
parsed=$("$cli" list --fixture "$boot")
jq -e '
  .ok == true
  and .bootCurrent == "0000"
  and .bootOrder == ["0000","0001","0006"]
  and ([.entries[].id] == ["0000","0001","0006"])
  and (.entries[0].label == "Omarchy Boot" and .entries[0].current == true)
  and (.entries[0].file == "\\EFI\\systemd\\systemd-bootx64.efi")
  and (.entries[1].label == "Windows Boot Manager")
  and (.entries[1].file == "\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI")
  and (.entries[2].label == "UEFI OS")
  and (.entries[2].file == "\\EFI\\BOOT\\BOOTX64.EFI")
  and .secureBoot == false
' <<<"$parsed" >/dev/null

# SecureBoot is the sibling efivar of a fixture. Missing, off, garbage,
# short, long, a symlink, or an unreadable file stays false and the list
# still succeeds.
sb=$(mktemp -d)
sb_list="$sb/listing.txt"
cp -- "$boot" "$sb_list"
sb_guid=8be4df61-93ca-11d2-aa0d-00e098032b8c
sb_dir="$sb_list.d"
sb_var="$sb_dir/SecureBoot-$sb_guid"
mkdir -p -- "$sb_dir"
write_sb() {
  python3 -c 'import pathlib, sys; pathlib.Path(sys.argv[1]).write_bytes(bytes.fromhex(sys.argv[2]))' "$sb_var" "$1"
}
expect_sb() {
  local want=$1
  local out
  out=$("$cli" list --fixture "$sb_list")
  jq -e --argjson secureBoot "$want" '
    .ok == true and .bootCurrent == "0000" and .secureBoot == $secureBoot
  ' <<<"$out" >/dev/null
}
expect_sb false
write_sb 0600000001
expect_sb true
write_sb 0600000000
expect_sb false
write_sb ffffffffff
expect_sb false
write_sb 06000000
expect_sb false
write_sb 060000000100
expect_sb false
rm -f -- "$sb_var"
python3 -c 'import pathlib, sys; pathlib.Path(sys.argv[1]).write_bytes(bytes.fromhex("0600000001"))' "$sb_dir/real"
ln -s real -- "$sb_var"
expect_sb false
rm -f -- "$sb_var"
write_sb 0600000001
chmod 000 -- "$sb_var"
expect_sb false
chmod 644 -- "$sb_var"
rm -rf -- "$sb_dir"
mkdir -p -- "$sb/real.d"
python3 -c 'import pathlib, sys; pathlib.Path(sys.argv[1]).write_bytes(bytes.fromhex("0600000001"))' "$sb/real.d/SecureBoot-$sb_guid"
ln -s "$sb/real.d" -- "$sb_dir"
expect_sb false
rm -rf -- "$sb"

# Opening SecureBoot must not leave stderr pointed at /dev/null.
# list writes no diagnostic after that read, so call the function and
# check that a later message still arrives.
sb_keep=$(mktemp -d)
sb_keep_list="$sb_keep/listing.txt"
printf '%s\n' 'BootCurrent: 0000' >"$sb_keep_list"
mkdir -p -- "${sb_keep_list}.d"
python3 -c 'import pathlib, sys; pathlib.Path(sys.argv[1]).write_bytes(bytes.fromhex("0600000001"))' \
  "${sb_keep_list}.d/SecureBoot-$sb_guid"
sb_keep_lib=$(mktemp)
sed -n \
  -e '/^trusted_path()/,/^}/p' \
  -e '/^trusted_executable()/p' \
  -e '/^secure_boot_on()/,/^}/p' \
  "$cli" >"$sb_keep_lib"
grep -q '^secure_boot_on()' "$sb_keep_lib"
sb_keep_err=$(mktemp)
bash -c '
  set -euo pipefail
  # shellcheck disable=SC1090
  source "$1"
  EFI_GUID=$2
  FIXTURE=$3
  OD=/usr/bin/od
  TR=/usr/bin/tr
  if ! secure_boot_on; then
    echo "secure boot read failed" >&2
    exit 1
  fi
  echo "stderr-after-secure-boot" >&2
' bash "$sb_keep_lib" "$sb_guid" "$sb_keep_list" >"$sb_keep/out" 2>"$sb_keep_err"
[[ ! -s $sb_keep/out ]]
grep -qx 'stderr-after-secure-boot' "$sb_keep_err"
rm -rf -- "$sb_keep"
rm -f -- "$sb_keep_lib" "$sb_keep_err"

usb_list=$("$cli" list --fixture "$fix" --usb-fixture "$usb")
jq -e '
  .ok == true
  and (.usb | length) == 1
  and .usb[0].key == "ABCD1234-1"
  and .usb[0].loader == "\\EFI\\BOOT\\BOOTX64.EFI"
  and .usb[0].loaderName == "BOOTX64.EFI"
  and .usb[0].part == 1
  and .usb[0].existingId == null
  and .usb[0].next == false
  and .usb[0].disk == "/dev/sdz"
' <<<"$usb_list" >/dev/null

usb_dry=$("$cli" reboot-into-usb ABCD1234-1 --dry-run --fixture "$fix" --usb-fixture "$usb")
jq -e '
  .ok == true and .dryRun == true and .action == "reboot-into-usb" and .key == "ABCD1234-1"
  and .argv == ["/usr/local/libexec/io.github.07dcolem.target-boot/arm-usb","--create-part","0000","/dev/sdz","1","\\EFI\\BOOT\\BOOTX64.EFI"]
  and .cleanup == ["0008"]
  and (.reboot == ["/usr/bin/omarchy-system-reboot"] or .reboot == ["/usr/bin/systemctl","reboot","--no-wall"])
' <<<"$usb_dry" >/dev/null

whole=$root/test/fixtures/usb-whole.json
cat >"$whole" <<'EOF'
[
  {
    "key": "WHOLEDISK-0",
    "label": "DVD_ROM",
    "size": "28.7G",
    "loader": "\\EFI\\BOOT\\BOOTX64.EFI",
    "loaderName": "BOOTX64.EFI",
    "disk": "/dev/sdz",
    "part": 0,
    "partuuid": "",
    "model": "SanDisk Cruzer",
    "serial": "WHOLEDISK",
    "usbVendor": "0781",
    "usbProduct": "5575",
    "usbInterface": "00"
  }
]
EOF
whole_dry=$("$cli" reboot-into-usb WHOLEDISK-0 --dry-run --fixture "$fix" --usb-fixture "$whole")
# A partitionless stick is one root-owned helper. The load option is that
# helper's standard input, so the dry-run argv has no path. BootNext is not
# a second pkexec. 0008 is owned and not in order, so it is an argument of
# that same helper.
whole_hex='0100000050005200650062006f006f007400200069006e0074006f002000550053004200000003101c00000081077555570048004f004c0045004400490053004b00040430005c004500460049005c0042004f004f0054005c0042004f004f0054005800360034002e0045004600490000007fff0400'
jq -e --arg hex "$whole_hex" '
  .ok == true and .dryRun == true
  and .argv == ["/usr/local/libexec/io.github.07dcolem.target-boot/arm-usb","0000","0008"]
  and (has("bootnext") | not)
  and .loadOption == $hex
  and .cleanup == ["0008"]
' <<<"$whole_dry" >/dev/null
python3 -I -S -c 'import sys; sys.stdout.buffer.write(bytes.fromhex(sys.stdin.read().strip()))' <<<"$whole_hex" \
  | python3 -I -S "$root/bin/arm-usb" --check | grep -qx ok
python3 -I -S -c 'import sys; sys.stdout.buffer.write(bytes.fromhex(sys.stdin.read().strip())[:-1])' <<<"$whole_hex" \
  | python3 -I -S "$root/bin/arm-usb" --check >/dev/null 2>&1 && { echo "short load option was accepted" >&2; exit 1; }
set +e
refused=$("$root/bin/arm-usb" 0000 /proc/1/fd/0 2>&1)
refused_status=$?
set -e
[[ $refused_status -ne 0 ]]
[[ $refused == *"not the installed copy"* ]]
whole_file=$(mktemp)
python3 -I -S -c 'import sys; sys.stdout.buffer.write(bytes.fromhex(sys.stdin.read().strip()))' <<<"$whole_hex" >"$whole_file"
whole_dump=$(/usr/bin/efibootdump -f "$whole_file")
rm -f -- "$whole_file"
[[ $whole_dump == *'Reboot into USB'* ]]
[[ $whole_dump == *'UsbWwid(781,5575,0,'* ]]
[[ $whole_dump == *'\EFI\BOOT\BOOTX64.EFI'* ]]

cat >"$whole" <<'EOF'
[
  {
    "key": "WHOLEDISK-0",
    "label": "DVD_ROM",
    "size": "28.7G",
    "loader": "\\EFI\\BOOT\\BOOTX64.EFI",
    "loaderName": "BOOTX64.EFI",
    "disk": "/dev/sdz",
    "part": 0,
    "partuuid": "",
    "model": "SanDisk Cruzer",
    "serial": "WHOLEDISK"
  }
]
EOF
set +e
whole_missing=$("$cli" reboot-into-usb WHOLEDISK-0 --dry-run --fixture "$fix" --usb-fixture "$whole" 2>/dev/null)
whole_missing_status=$?
set -e
[[ $whole_missing_status -ne 0 ]]
jq -e '.ok == false and (.error | test("identify"))' <<<"$whole_missing" >/dev/null

# The firmware text drops the last serial character, and a substring of that
# text used to select a different stick. Reuse requires the stored load
# option: vendor, product, interface, and the full serial. Text alone does
# not. A non-owned row is not selected even when its variable matches.
if grep -q 'contains($snip)' "$cli"; then
  echo "serial identity still uses a truncated substring" >&2
  exit 1
fi
reuse_fix=$(mktemp)
reuse_usb=$(mktemp)
other_usb=$(mktemp)
efi_guid=$(sed -n 's/^EFI_GUID="\([^"]*\)"$/\1/p' "$cli")
[[ $efi_guid =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]
printf '%s\n' \
  'BootCurrent: 0005' \
  'BootOrder: 0005,0000' \
  $'Boot0000* Reboot into USB\tUsbWwid(781,5575,0,ABCDEFGH1)/\\EFI\\BOOT\\BOOTX64.EFI' \
  $'Boot0005* Limine\tHD(1,GPT,0a8bf0ff-1cba-46c1-8769-bc6557984e51,0x800,0x400000)/\\EFI\\LIMINE\\LIMINE_X64.EFI' \
  $'Boot0007* UEFI: SanDisk\tPciRoot(0x0)/Pci(0x14,0x0)/USB(4,0)/CDROM(1,0x928,0x119b00)ABCDEFGH1' \
  >"$reuse_fix"
cat >"$reuse_usb" <<'EOF'
[
  {
    "key": "ABCDEFGH12-0",
    "label": "DVD_ROM",
    "size": "28.7G",
    "loader": "\\EFI\\BOOT\\BOOTX64.EFI",
    "loaderName": "BOOTX64.EFI",
    "disk": "/dev/sdz",
    "part": 0,
    "partuuid": "",
    "model": "Example Cruzer",
    "serial": "ABCDEFGH12",
    "usbVendor": "0781",
    "usbProduct": "5575",
    "usbInterface": "00"
  }
]
EOF
cat >"$other_usb" <<'EOF'
[
  {
    "key": "ABCDEFGH13-0",
    "label": "DVD_ROM",
    "size": "28.7G",
    "loader": "\\EFI\\BOOT\\BOOTX64.EFI",
    "loaderName": "BOOTX64.EFI",
    "disk": "/dev/sdz",
    "part": 0,
    "partuuid": "",
    "model": "Example Cruzer",
    "serial": "ABCDEFGH13",
    "usbVendor": "0781",
    "usbProduct": "5575",
    "usbInterface": "00"
  }
]
EOF
reuse_text=$("$cli" reboot-into-usb ABCDEFGH12-0 --dry-run --fixture "$reuse_fix" --usb-fixture "$reuse_usb")
jq -e '
  .ok == true and .dryRun == true
  and .argv == ["/usr/local/libexec/io.github.07dcolem.target-boot/arm-usb","0001"]
  and .cleanup == []
' <<<"$reuse_text" >/dev/null
good_hex=$(jq -r '.loadOption' <<<"$reuse_text")
[[ $good_hex =~ ^[0-9a-f]+$ ]]
other_hex=$(jq -r '.loadOption' <<<"$("$cli" reboot-into-usb ABCDEFGH13-0 --dry-run --fixture "$reuse_fix" --usb-fixture "$other_usb")")
[[ $other_hex =~ ^[0-9a-f]+$ ]]
[[ $good_hex != "$other_hex" ]]
mkdir -p -- "$reuse_fix.d"
write_var() {
  local id=$1 hex=$2
  python3 -I -S -c 'import sys; sys.stdout.buffer.write(b"\x07\x00\x00\x00" + bytes.fromhex(sys.argv[1]))' "$hex" \
    >"$reuse_fix.d/Boot${id}-${efi_guid}"
}
write_var 0000 "$good_hex"
reuse_dry=$("$cli" reboot-into-usb ABCDEFGH12-0 --dry-run --fixture "$reuse_fix" --usb-fixture "$reuse_usb")
jq -e '
  .ok == true and .dryRun == true
  and .argv == ["/usr/bin/efibootmgr","--bootnext","0000"]
  and .cleanup == []
' <<<"$reuse_dry" >/dev/null
write_var 0000 "$other_hex"
reuse_other=$("$cli" reboot-into-usb ABCDEFGH12-0 --dry-run --fixture "$reuse_fix" --usb-fixture "$reuse_usb")
jq -e '
  .ok == true and .dryRun == true
  and .argv == ["/usr/local/libexec/io.github.07dcolem.target-boot/arm-usb","0001"]
' <<<"$reuse_other" >/dev/null
rm -f -- "$reuse_fix.d/Boot0000-${efi_guid}"
write_var 0007 "$good_hex"
reuse_unowned=$("$cli" reboot-into-usb ABCDEFGH12-0 --dry-run --fixture "$reuse_fix" --usb-fixture "$reuse_usb")
jq -e '
  .ok == true and .dryRun == true
  and .argv == ["/usr/local/libexec/io.github.07dcolem.target-boot/arm-usb","0001"]
' <<<"$reuse_unowned" >/dev/null
rm -rf -- "$reuse_fix.d"
rm -f -- "$reuse_fix" "$reuse_usb" "$other_usb"

# The HD() prefix is how the menu recognizes a firmware row for this partition.
# Limine and the fallback loader share that partition, so both are removable.
# Windows on a different guid is not. The prefix is not part of the list output.
prefix_usb=$(mktemp)
jq -c 'map(. + {hdPrefix: "HD(1,GPT,0a8bf0ff-1cba-46c1-8769-bc6557984e51,"})' "$match" >"$prefix_usb"
prefix_list=$("$cli" list --fixture "$fix" --usb-fixture "$prefix_usb")
rm -f -- "$prefix_usb"
jq -e '
  .ok == true
  and (.usb[0].existingId == "0006")
  and (.usb[0] | has("hdPrefix") | not)
  and (.entries[] | select(.id == "0005" or .id == "0006") | .removable == true)
  and (.entries[] | select(.id == "0001") | .removable == false)
' <<<"$prefix_list" >/dev/null

match_dry=$("$cli" bootnext-usb MATCHSTICK-2 --dry-run --fixture "$fix" --usb-fixture "$match")
jq -e '
  .ok == true and .dryRun == true and .action == "bootnext-usb" and .key == "MATCHSTICK-2"
  and .argv == ["/usr/bin/efibootmgr","--bootnext","0006"]
  and .cleanup == ["0008"]
' <<<"$match_dry" >/dev/null

# Two sticks can share a serial. The key has to select the one that was
# named, and a repeated key has to be refused before any firmware argv.
twins=$root/test/fixtures/usb-twins.json
cat >"$twins" <<'EOF'
[
  {
    "key": "TWIN-A",
    "label": "ONE",
    "size": "1G",
    "loader": "\\EFI\\BOOT\\BOOTX64.EFI",
    "loaderName": "BOOTX64.EFI",
    "disk": "/dev/sdy",
    "part": 1,
    "partuuid": "cccccccc-dddd-eeee-ffff-000000000001",
    "model": "SanDisk",
    "serial": "SAMESERIAL"
  },
  {
    "key": "TWIN-B",
    "label": "TWO",
    "size": "2G",
    "loader": "\\EFI\\BOOT\\BOOTX64.EFI",
    "loaderName": "BOOTX64.EFI",
    "disk": "/dev/sdz",
    "part": 1,
    "partuuid": "cccccccc-dddd-eeee-ffff-000000000002",
    "model": "SanDisk",
    "serial": "SAMESERIAL"
  }
]
EOF
twin_dry=$("$cli" bootnext-usb TWIN-B --dry-run --fixture "$fix" --usb-fixture "$twins")
jq -e '
  .ok == true and .dryRun == true and .key == "TWIN-B"
  and .argv == ["/usr/local/libexec/io.github.07dcolem.target-boot/arm-usb","--create-part","0000","/dev/sdz","1","\\EFI\\BOOT\\BOOTX64.EFI"]
' <<<"$twin_dry" >/dev/null
dup=$root/test/fixtures/usb-dup.json
jq -c 'map(.key = "SAME-1")' "$twins" >"$dup"
dup_dry=$("$cli" bootnext-usb SAME-1 --dry-run --fixture "$fix" --usb-fixture "$dup" 2>/dev/null || true)
jq -e '
  .ok == false and (has("argv") | not) and (.error | test("not available"))
' <<<"$dup_dry" >/dev/null

# The live key is a hash of the whole identity. The same drive hashes the
# same way, including a partuuid that differs only by case. A second disk
# with the same serial does not.
key_lib=$(mktemp)
sed -n \
  -e '/^trusted_path()/,/^}/p' \
  -e '/^trusted_executable()/,/^}/p' \
  -e '/^usb_disk_path()/,/^}/p' \
  -e '/^usb_part_path()/,/^}/p' \
  -e '/^usb_key()/,/^}/p' \
  "$cli" >"$key_lib"
key_out=$(mktemp)
bash -c '
  set -euo pipefail
  # shellcheck disable=SC1090
  source "$1"
  SHA256=/usr/bin/sha256sum
  loader="\\EFI\\BOOT\\BOOTX64.EFI"
  uuid=cccccccc-dddd-eeee-ffff-000000000001
  one=$(usb_key /dev/sdb /dev/sdb1 ABCD1234 1 "$uuid" "$loader")
  two=$(usb_key /dev/sdc /dev/sdc1 ABCD1234 1 "$uuid" "$loader")
  again=$(usb_key /dev/sdb /dev/sdb1 ABCD1234 1 "${uuid^^}" "$loader")
  whole=$(usb_key /dev/sdb /dev/sdb ABCD1234 0 "" "$loader")
  [[ $one =~ ^[0-9a-f]{64}$ ]]
  [[ $one != "$two" && $one == "$again" && $one != "$whole" ]]
  printf "%s\n" "$one"
' bash "$key_lib" >"$key_out"
expect_key=$(printf '%s\n%s\n%s\n%s\n%s\n%s\n' \
  /dev/sdb /dev/sdb1 ABCD1234 1 cccccccc-dddd-eeee-ffff-000000000001 '\EFI\BOOT\BOOTX64.EFI' \
  | /usr/bin/sha256sum)
expect_key=${expect_key%% *}
[[ $(cat "$key_out") == "$expect_key" ]]
rm -f -- "$key_lib" "$key_out"

# Mount flags are a comma-separated list. errors=remount-ro is not read-only.
flag_lib=$(mktemp)
sed -n '/^mount_options_restricted()/,/^}/p' "$cli" >"$flag_lib"
bash -c '
  set -euo pipefail
  # shellcheck disable=SC1090
  source "$1"
  mount_options_restricted "ro,nosuid,nodev,noexec,relatime"
  if mount_options_restricted "rw,nosuid,nodev,noexec"; then
    echo "a read-write mount was accepted" >&2
    exit 1
  fi
  if mount_options_restricted "errors=remount-ro,nosuid,nodev,noexec"; then
    echo "remount-ro was treated as read-only" >&2
    exit 1
  fi
  if mount_options_restricted "ro,nosuid,nodev"; then
    echo "a mount without noexec was accepted" >&2
    exit 1
  fi
' bash "$flag_lib"
rm -f -- "$flag_lib"

# Recovery calls the root helper. It does not write BootNext itself. The
# helper's message is what the menu reports, including when something else
# changed next boot after a successful arm.
restore_lib=$(mktemp)
cmdlog=$(mktemp)
errfile=$(mktemp)
sed -n \
  -e '/^restore_boot_next()/,/^}/p' \
  -e '/^restore_usb_write()/,/^}/p' \
  -e '/^priv_restore()/,/^}/p' \
  "$cli" >"$restore_lib"
bash -c '
  set -euo pipefail
  # shellcheck disable=SC1090
  source "$1"
  ARM_USB=/usr/local/libexec/io.github.07dcolem.target-boot/arm-usb
  CHANGED_BY_OTHER="Next boot was changed by something else, so it was left as is."
  CAP_STATUS=0
  CAP_ERR=""
  CAP_OUT=""
  CAPTURE_FD=""
  cmdlog=$2
  errfile=$3
  : >"$cmdlog"
  fail() { printf "%s\n" "$1" >&2; exit 1; }
  require_arm() { return 0; }
  efi_detail() { printf "%s\n" "${CAP_ERR:-}"; }
  efi_exec() { printf "efi %s\n" "$*" >>"$cmdlog"; CAP_STATUS=0; }
  priv_exec() { printf "%s\n" "$*" >>"$cmdlog"; }
  commands() { mapfile -t got <"$cmdlog"; }
  ident="b 01010101010101010101010101010101 0005,0001"
  # Previous was unset. The helper is asked to compare and clear.
  restore_boot_next "" 0000 "$ident"
  commands
  [[ ${#got[@]} -eq 1 && ${got[0]} == "$ARM_USB --restore 0000 -" ]]
  # A created entry is the optional last argument. Still one helper call.
  : >"$cmdlog"
  restore_usb_write 0008 0000 0000 "$ident"
  commands
  [[ ${#got[@]} -eq 1 && ${got[0]} == "$ARM_USB --restore 0000 0008 0000" ]]
  # The helper says something else changed BootNext. Leave it, and do not
  # issue a BootNext command from this process.
  : >"$cmdlog"
  priv_exec() { printf "%s\n" "$*" >>"$cmdlog"; CAP_STATUS=2; CAP_ERR="$CHANGED_BY_OTHER"; }
  set +e
  (
    restore_boot_next 0008 0000 "$ident"
  ) 2>"$errfile"
  status=$?
  set -e
  [[ $status -ne 0 ]]
  [[ $(cat "$errfile") == "$CHANGED_BY_OTHER" ]]
  commands
  [[ ${#got[@]} -eq 1 && ${got[0]} == "$ARM_USB --restore 0000 0008" ]]
  if printf "%s\n" "${got[@]}" | grep -E -q "bootnext|bootorder|delete-boot"; then
    echo "the wrapper wrote BootNext while restoring" >&2
    exit 1
  fi
' bash "$restore_lib" "$cmdlog" "$errfile"
rm -f -- "$restore_lib" "$cmdlog" "$errfile"

# Discovery reads lsblk metadata only. It must not mount or unmount.
if grep -n -E '^(scan_cleanup|probe_device|probe_stop|collect_usb_scan|udisks_mount|mount_flags_ok)\(\)|SCAN_MOUNTED|SCAN_PENDING|SCAN_MOUNT_PID' "$cli"; then
  echo "discovery mount code is still in the script" >&2
  exit 1
fi
scan_body=$(sed -n '/^scan_usb()/,/^}/p' "$cli")
if grep -E 'udisks|findmnt|SCAN_MOUNTED|probe_device|mount_of' <<<"$scan_body"; then
  echo "discovery still mounts" >&2
  exit 1
fi
grep -q -- '-o ro,nosuid,nodev,noexec' "$cli"
grep -q 'pick_cleanup' <(sed -n '/^reap_group()/,/^}/p' "$cli")
grep -q 'pick_cleanup' <(sed -n '/^on_exit()/,/^}/p' "$cli")
grep -q 'Model.usbMatch(firmware, key)' "$root/Panel.qml"
grep -q -F 'arm_usb "${POSITIONAL[1]}" "$DRY" 0' "$cli"
grep -q -F 'arm_usb "${POSITIONAL[1]}" "$DRY" 1' "$cli"
if grep -q 'maybe_claim_unknown' "$cli"; then
  echo "an unknown mount is still claimed" >&2
  exit 1
fi
awk '
  /stop_pick_client/ { if (!stop) stop = NR }
  /pick_cleanup/ { if (!clean) clean = NR }
  index($0, "kill -TERM") { if (!term) term = NR }
  END {
    if (!(stop && clean && term)) exit 1
    if (!(stop < clean && clean < term)) exit 1
  }
' < <(sed -n '/^reap_group()/,/^}/p' "$cli")
awk '
  /if \[\[ \$dry -eq 0 \]\]/ { inside = 1 }
  inside && /^  fi$/ { inside = 0; closed = 1 }
  inside && /confirm_usb_loader / { found = 1 }
  /load_firmware \|\|/ {
    if (!(found && closed)) exit 1
    ok = 1
    exit 0
  }
  END { if (!ok) exit 1 }
' < <(sed -n '/^arm_usb()/,/^}/p' "$cli")

discover=$(mktemp)
cat >"$discover" <<'DISCOVER_EOF'
#!/usr/bin/bash
set -euo pipefail
cli=${1:?}
case $(/usr/bin/uname -m) in
  x86_64) loader='\EFI\BOOT\BOOTX64.EFI'; lname=BOOTX64.EFI ;;
  aarch64) loader='\EFI\BOOT\BOOTAA64.EFI'; lname=BOOTAA64.EFI ;;
  i386|i686) loader='\EFI\BOOT\BOOTIA32.EFI'; lname=BOOTIA32.EFI ;;
  *) echo "this test needs a known CPU" >&2; exit 1 ;;
esac
state=$(mktemp -d)
jsonfile=$state/lsblk.json
log=$state/log
: >"$log"
bin=$(mktemp -d)
cat >"$bin/lsblk" <<'EOF'
#!/usr/bin/bash
# util-linux 2.42 nests JSON children only when NAME is a requested column.
# Otherwise those devices are sibling blockdevices and the children key is absent.
set -euo pipefail
cols=""
while [[ $# -gt 0 ]]; do
  case $1 in
    -o|--output)
      shift
      cols=${1-}
      ;;
    --output=*)
      cols=${1#--output=}
      ;;
    -o*)
      cols=${1#-o}
      ;;
  esac
  [[ $# -eq 0 ]] || shift
done
nested=0
IFS=',' read -r -a fields <<<"$cols"
for field in "${fields[@]}"; do
  if [[ $field == NAME ]]; then
    nested=1
    break
  fi
done
if [[ $nested -eq 1 ]]; then
  cat "${USB_LSBLK_JSON:?}"
else
  /usr/bin/jq -c '
    def lift:
      . as $node
      | ($node | del(.children)),
        (($node.children // [])[] | lift);
    {blockdevices: [.blockdevices[]? | lift]}
  ' "${USB_LSBLK_JSON:?}"
fi
EOF
cat >"$bin/findmnt" <<'EOF'
#!/usr/bin/bash
printf 'findmnt %s\n' "$*" >>"${USB_SCAN_LOG:?}"
exit 1
EOF
cat >"$bin/udisksctl" <<'EOF'
#!/usr/bin/bash
printf 'udisksctl %s\n' "$*" >>"${USB_SCAN_LOG:?}"
exit 1
EOF
chmod +x "$bin/lsblk" "$bin/findmnt" "$bin/udisksctl"
lib=$(mktemp)
sed -n \
  -e '/^bounded()/,/^}/p' \
  -e '/^clean_label()/,/^}/p' \
  -e '/^usb_disk_path()/,/^}/p' \
  -e '/^usb_part_path()/,/^}/p' \
  -e '/^usb_key()/,/^}/p' \
  -e '/^partition_hd_prefix()/,/^}/p' \
  -e '/^host_loader()/,/^}/p' \
  -e '/^esp_vfat_part()/,/^}/p' \
  -e '/^part_can_boot()/,/^}/p' \
  -e '/^scan_usb()/,/^}/p' \
  "$cli" >"$lib"
grep -q '^scan_usb()' "$lib"
# shellcheck disable=SC1090
source "$lib"
trusted_executable() { return 0; }
trusted_path() { return 0; }
jq() { /usr/bin/jq "$@"; }
JQ=/usr/bin/jq
TR=/usr/bin/tr
SHA256=/usr/bin/sha256sum
SETSID=/usr/bin/setsid
TIMEOUT_BIN=/usr/bin/timeout
HEAD=/usr/bin/head
UNAME=/usr/bin/uname
LSBLK=$bin/lsblk
FINDMNT=$bin/findmnt
UDISKSCTL=$bin/udisksctl
export USB_LSBLK_JSON=$jsonfile USB_SCAN_LOG=$log
gpt1=aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee
gpt2=bbbbbbbb-bbbb-cccc-dddd-eeeeeeeeeeee
basic=ebd0a0a2-b9e5-4433-87c0-68b6b72699c7
esp=c12a7328-f81f-11d2-ba4b-00a0c93ec93b
part() {
  jq -cn --arg path "$1" --argjson n "$2" --arg uuid "$3" --arg fs "$4" --arg label "$5" --arg ptype "$6" \
    '{path:$path, type:"part", partn:$n, partuuid:$uuid, fstype:(if $fs == "" then null else $fs end), label:(if $label == "" then null else $label end), parttype:$ptype}'
}
doc_of() {
  jq -cn --argjson children "$1" --arg fs "$2" --arg label "$3" --arg tran "$4" --argjson rm "$5" --arg size "$6" --arg path "$7" --arg serial "$8" \
    '{blockdevices:[{path:$path, tran:$tran, rm:$rm, type:"disk", size:$size, model:"Cruzer", vendor:"SanDisk", serial:$serial, fstype:(if $fs == "" then null else $fs end), label:(if $label == "" then null else $label end), children:$children}]}'
}
scan_doc() {
  printf '%s\n' "$1" >"$jsonfile"
  : >"$log"
  local out
  out=$(scan_usb)
  if [[ -s $log ]]; then
    echo "discovery called a mount tool" >&2
    cat "$log" >&2
    exit 1
  fi
  printf '%s\n' "$out"
}
expect_one() {
  jq -e --arg path "$2" --arg part "$3" --arg label "$4" --arg prefix "$5" --arg loader "$loader" --arg lname "$lname" \
    'length == 1 and .[0].path == $path and (.[0].part | tostring) == $part and .[0].label == $label and .[0].loader == $loader and .[0].loaderName == $lname and .[0].hdPrefix == $prefix and .[0].serial == "ABCD1234" and (.[0].key | test("^[0-9a-f]{64}$"))' <<<"$1" >/dev/null
}
expect_none() {
  jq -e 'length == 0' <<<"$(scan_doc "$1")" >/dev/null
}
win=$(part /dev/sdb1 1 "$gpt1" vfat WIN "$basic")
efi=$(part /dev/sdb2 2 "$gpt2" vfat EFI "${esp^^}")
out=$(scan_doc "$(doc_of "[$win,$efi]" "" "" usb true 8G /dev/sdb ABCD1234)")
expect_one "$out" /dev/sdb2 2 EFI "HD(2,GPT,${gpt2},"
again=$(scan_doc "$(doc_of "[$win,$efi]" "" "" usb true 8G /dev/sdb ABCD1234)")
[[ $(jq -r '.[0].key' <<<"$out") == $(jq -r '.[0].key' <<<"$again") ]]
out=$(scan_doc "$(doc_of "[$win]" "" "" usb true 8G /dev/sdb ABCD1234)")
expect_one "$out" /dev/sdb1 1 WIN "HD(1,GPT,${gpt1},"
second=$(part /dev/sdb2 2 "$gpt2" vfat SECOND "$basic")
first=$(part /dev/sdb1 1 "$gpt1" vfat FIRST "$basic")
out=$(scan_doc "$(doc_of "[$second,$first]" "" "" usb true 8G /dev/sdb ABCD1234)")
expect_one "$out" /dev/sdb1 1 FIRST "HD(1,GPT,${gpt1},"
big=$(part /dev/sdb1 1 "$gpt1" exfat Ventoy "$basic")
vtoy=$(part /dev/sdb2 2 "$gpt2" vfat VTOYEFI "$basic")
out=$(scan_doc "$(doc_of "[$big,$vtoy]" "" "" usb true 16G /dev/sdb ABCD1234)")
expect_one "$out" /dev/sdb2 2 VTOYEFI "HD(2,GPT,${gpt2},"
out=$(scan_doc "$(doc_of '[]' iso9660 LINUX usb true 4G /dev/sdb ABCD1234)")
expect_one "$out" /dev/sdb 0 LINUX ""
out=$(scan_doc "$(doc_of '[]' vfat STICK usb true 8G /dev/sdb ABCD1234)")
expect_one "$out" /dev/sdb 0 STICK ""
mbr=$(part /dev/sdb1 1 deadbeef-01 vfat MBR 0xEF)
out=$(scan_doc "$(doc_of "[$mbr]" "" "" usb true 8G /dev/sdb ABCD1234)")
expect_one "$out" /dev/sdb1 1 MBR "HD(1,MBR,0xdeadbeef,"
bare=$(part /dev/sdb1 1 "$gpt1" "" ESP "$esp")
out=$(scan_doc "$(doc_of "[$bare]" "" "" usb true 8G /dev/sdb ABCD1234)")
expect_one "$out" /dev/sdb1 1 ESP "HD(1,GPT,${gpt1},"
ntfs=$(part /dev/sdb1 1 "$gpt1" ntfs WIN "$basic")
expect_none "$(doc_of "[$ntfs]" "" "" usb true 8G /dev/sdb ABCD1234)"
ext4=$(part /dev/sdb1 1 "$gpt1" ext4 LINUX "$basic")
expect_none "$(doc_of "[$ext4]" "" "" usb true 8G /dev/sdb ABCD1234)"
expect_none "$(doc_of "[$ntfs]" iso9660 HYBRID usb true 8G /dev/sdb ABCD1234)"
expect_none "$(doc_of "[$win]" "" "" sata true 8G /dev/sda ABCD1234)"
expect_none "$(doc_of "[$win]" "" "" usb false 8G /dev/sdb ABCD1234)"
expect_none "$(doc_of "[$win]" "" "" usb true 0B /dev/sdb ABCD1234)"
mixed=$(jq -cn --arg gpt "$gpt1" --arg esp "$esp" --argjson win "$win" \
  '{blockdevices:[
    {path:"/dev/sda", tran:"sata", rm:true, type:"disk", size:"8G", model:"Cruzer", vendor:"SanDisk", serial:"DISK1", fstype:"vfat", label:"SATA", children:[$win]},
    {path:"/dev/sdb", tran:"usb", rm:false, type:"disk", size:"8G", model:"Cruzer", vendor:"SanDisk", serial:"DISK2", fstype:"vfat", label:"FIXED", children:[]},
    {path:"/dev/sdc", tran:"usb", rm:true, type:"disk", size:"0B", model:"Cruzer", vendor:"SanDisk", serial:"DISK3", fstype:"vfat", label:"ZERO", children:[]},
    {path:"/dev/sdd", tran:"usb", rm:true, type:"disk", size:"2G", model:"Cruzer", vendor:"SanDisk", serial:"ABCD1234", fstype:null, label:null, children:[{path:"/dev/sdd1", type:"part", partn:1, partuuid:$gpt, fstype:"vfat", label:"GOOD", parttype:$esp}]}
  ]}')
out=$(scan_doc "$mixed")
expect_one "$out" /dev/sdd1 1 GOOD "HD(1,GPT,${gpt1},"
p1=$(part /dev/sdb1 1 "$gpt1" vfat ONE "$basic")
p2=$(part /dev/sdc1 1 "$gpt2" vfat TWO "$basic")
left=$(doc_of "[$p1]" "" "" usb true 8G /dev/sdb ABCD1234)
both=$(jq -cn --argjson left "$left" --argjson part "$p2" \
  '$left | .blockdevices += [{path:"/dev/sdc", tran:"usb", rm:true, type:"disk", size:"4G", model:"Cruzer", vendor:"SanDisk", serial:"ABCD1234", fstype:null, label:null, children:[$part]}]')
out=$(scan_doc "$both")
jq -e --arg loader "$loader" 'length == 2 and .[0].key != .[1].key and .[0].loader == $loader and .[1].loader == $loader and (.[0].key | test("^[0-9a-f]{64}$"))' <<<"$out" >/dev/null
DISCOVER_EOF
bash "$discover" "$cli"
rm -f -- "$discover"

# The loader is checked only on the stick that was picked. A mount counts as
# ours only when this process's udisksctl exited 0, printed a Mounted line,
# and findmnt shows that same mountpoint with ro,nosuid,nodev,noexec.
pick=$(mktemp)
cat >"$pick" <<'PICK_EOF'
#!/usr/bin/bash
set -euo pipefail
cli=${1:?}
mount -t tmpfs tmpfs /run/media
case $(/usr/bin/uname -m) in
  x86_64) CANON='\EFI\BOOT\BOOTX64.EFI'; LNAME=BOOTX64.EFI; OTHER=BOOTAA64.EFI ;;
  aarch64) CANON='\EFI\BOOT\BOOTAA64.EFI'; LNAME=BOOTAA64.EFI; OTHER=BOOTX64.EFI ;;
  i386|i686) CANON='\EFI\BOOT\BOOTIA32.EFI'; LNAME=BOOTIA32.EFI; OTHER=BOOTX64.EFI ;;
  *) echo "this test needs a known CPU" >&2; exit 1 ;;
esac
export CANON LNAME
mkdir -p -- /run/media/tb-pre/EFI/BOOT /run/media/tb-new/EFI/BOOT /run/media/tb-other
printf 'x' >"/run/media/tb-pre/EFI/BOOT/$LNAME"
printf 'x' >"/run/media/tb-new/EFI/BOOT/$LNAME"
state=$(mktemp -d)
log=$state/log
: >"$log"
: >"$state/calls"
bin=$(mktemp -d)
cat >"$bin/findmnt" <<'EOF'
#!/usr/bin/bash
state=${USB_PICK_STATE:?}
dev=""
while [[ $# -gt 0 ]]; do
  if [[ $1 == -S && $# -ge 2 ]]; then
    dev=$2
    shift 2
  else
    shift
  fi
done
[[ $dev == /dev/sdb1 ]] || exit 1
mode=$(cat "$state/mode")
if [[ $mode == premounted ]]; then
  printf '%s\n' '{"filesystems":[{"fstype":"vfat","target":"/run/media/tb-pre","options":"rw,relatime"}]}'
  exit 0
fi
if [[ -f $state/mounted-sdb1 ]]; then
  target=$(cat "$state/target")
  opts=$(cat "$state/opts")
  /usr/bin/jq -cn --arg target "$target" --arg opts "$opts" \
    '{filesystems:[{fstype:"vfat", target:$target, options:$opts}]}'
  exit 0
fi
exit 1
EOF
cat >"$bin/udisksctl" <<'EOF'
#!/usr/bin/bash
state=${USB_PICK_STATE:?}
log=${USB_PICK_LOG:?}
cmd=${1:?}
shift
all=" $* "
dev=""
while [[ $# -gt 0 ]]; do
  if [[ $1 == -b && $# -ge 2 ]]; then
    dev=$2
    shift 2
  else
    shift
  fi
done
[[ $dev == /dev/sdb1 ]] || exit 2
printf '%s %s\n' "$cmd" "$dev" >>"$log"
[[ $all == *' --no-user-interaction '* ]] || exit 2
mode=$(cat "$state/mode")
if [[ $cmd == unmount ]]; then
  fails=$(cat "$state/unmount-fails" 2>/dev/null || true)
  if [[ ${fails:-0} =~ ^[1-9][0-9]*$ ]]; then
    printf '%s\n' "$((fails - 1))" >"$state/unmount-fails"
    exit 1
  fi
  rm -f -- "$state/mounted-sdb1"
  exit 0
fi
[[ $cmd == mount ]] || exit 2
[[ $all == *' -o ro,nosuid,nodev,noexec '* ]] || exit 2
case $mode in
  success|noloader|wrongarch)
    printf '%s\n' /run/media/tb-new >"$state/target"
    printf '%s\n' 'ro,nosuid,nodev,noexec,relatime' >"$state/opts"
    : >"$state/mounted-sdb1"
    printf 'Mounted %s at /run/media/tb-new.\n' "$dev"
    exit 0
    ;;
  already)
    printf '%s\n' /run/media/tb-new >"$state/target"
    printf '%s\n' 'rw,relatime' >"$state/opts"
    : >"$state/mounted-sdb1"
    exit 1
    ;;
  sleep-ro|sleep-rw|sleep-none)
    if [[ $mode == sleep-ro ]]; then
      printf '%s\n' 'ro,nosuid,nodev,noexec,relatime' >"$state/opts"
      printf '%s\n' /run/media/tb-new >"$state/target"
      : >"$state/mounted-sdb1"
    elif [[ $mode == sleep-rw ]]; then
      printf '%s\n' 'rw,relatime' >"$state/opts"
      printf '%s\n' /run/media/tb-new >"$state/target"
      : >"$state/mounted-sdb1"
    fi
    printf '%s\n' "$dev" >"$state/holding"
    printf '%s\n' "$$" >>"$state/pids"
    sleep 30
    exit 1
    ;;
  timeout-ro|killed-ro|signaled-ro|timeout-rw|timeout-none|noline)
    case $mode in
      timeout-rw)
        printf '%s\n' 'rw,relatime' >"$state/opts"
        ;;
      *)
        printf '%s\n' 'ro,nosuid,nodev,noexec,relatime' >"$state/opts"
        ;;
    esac
    if [[ $mode != timeout-none ]]; then
      printf '%s\n' /run/media/tb-new >"$state/target"
      : >"$state/mounted-sdb1"
    fi
    if [[ $mode == noline ]]; then
      exit 0
    fi
    case $mode in
      killed-ro) exit 137 ;;
      signaled-ro) exit 143 ;;
      *) exit 124 ;;
    esac
    ;;
  mismatch)
    printf '%s\n' /run/media/tb-other >"$state/target"
    printf '%s\n' 'ro,nosuid,nodev,noexec,relatime' >"$state/opts"
    : >"$state/mounted-sdb1"
    printf 'Mounted %s at /run/media/tb-new.\n' "$dev"
    exit 0
    ;;
  badflags)
    printf '%s\n' /run/media/tb-new >"$state/target"
    printf '%s\n' 'rw,nosuid,nodev,noexec,relatime' >"$state/opts"
    : >"$state/mounted-sdb1"
    printf 'Mounted %s at /run/media/tb-new.\n' "$dev"
    exit 0
    ;;
  *)
    echo "unexpected mount mode: $mode" >&2
    exit 2
    ;;
esac
EOF
chmod +x "$bin/findmnt" "$bin/udisksctl"
lib=$(mktemp)
sed -n \
  -e '/^reap_group()/,/^}/p' \
  -e '/^fail()/,/^}/p' \
  -e '/^bounded()/,/^}/p' \
  -e '/^usb_disk_path()/,/^}/p' \
  -e '/^usb_part_path()/,/^}/p' \
  -e '/^regular_file()/,/^}/p' \
  -e '/^loader_at()/,/^}/p' \
  -e '/^mount_of()/,/^}/p' \
  -e '/^mount_point_ok()/,/^}/p' \
  -e '/^udisks_unmount()/,/^}/p' \
  -e '/^mount_options_restricted()/,/^}/p' \
  -e '/^restricted_mount_target()/,/^}/p' \
  -e '/^run_udisks_mount()/,/^}/p' \
  -e '/^parse_mounted_line()/,/^}/p' \
  -e '/^mount_status_unknown()/,/^}/p' \
  -e '/^stop_pick_client()/,/^}/p' \
  -e '/^unknown_mount_message()/,/^}/p' \
  -e '/^finish_unknown_mount()/,/^}/p' \
  -e '/^pick_cleanup()/,/^}/p' \
  -e '/^loader_file_present()/,/^}/p' \
  -e '/^classify_loader()/,/^}/p' \
  -e '/^confirm_usb_loader()/,/^}/p' \
  -e '/^partition_hd_prefix()/,/^}/p' \
  -e '/^refuse_fixture_write()/,/^}/p' \
  -e '/^arm_usb()/,/^}/p' \
  -e '/^on_exit()/,/^}/p' \
  "$cli" >"$lib"
grep -q '^confirm_usb_loader()' "$lib"
grep -q '^arm_usb()' "$lib"
# shellcheck disable=SC1090
source "$lib"
trusted_executable() { return 0; }
trusted_path() { return 0; }
jq() { /usr/bin/jq "$@"; }
release_holder() { return 0; }
JQ=/usr/bin/jq
TR=/usr/bin/tr
SHA256=/usr/bin/sha256sum
SETSID=/usr/bin/setsid
TIMEOUT_BIN=/usr/bin/timeout
HEAD=/usr/bin/head
FINDMNT=$bin/findmnt
UDISKSCTL=$bin/udisksctl
export USB_PICK_STATE=$state USB_PICK_LOG=$log USB_PICK_LIB=$lib USB_PICK_BIN=$bin
scan_usb() {
  jq -cn --arg loader "$CANON" --arg name "$LNAME" \
    '[{key:"PICK-1", label:"STICK", size:"8G", loader:$loader, loaderName:$name, disk:"/dev/sdb", path:"/dev/sdb1", part:1, partuuid:"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee", model:"SanDisk Cruzer", serial:"ABCD1234"}]'
}
usb_still_present() { return 0; }
load_firmware() { printf '%s\n' LOAD >>"$state/calls"; return 1; }
efi_exec() { printf '%s\n' EFI >>"$state/calls"; return 1; }
priv_exec() { printf '%s\n' PRIV >>"$state/calls"; return 1; }
reset_state() {
  : >"$log"
  : >"$state/calls"
  rm -f -- "$state/mounted-sdb1" "$state/holding" "$state/pids" "$state/unmount-fails" "$state/target" "$state/opts"
  PICK_OWNED_DEV=""
  PICK_OWNED_TARGET=""
  PICK_WAS_CLEAR=0
  PICK_MOUNT_STATUS=""
  PICK_MOUNT_TEXT=""
  PICK_MOUNT_PID=""
  PICK_DEV=""
  PICK_EXPECT=""
}
look_at() {
  reset_state
  printf '%s\n' "$1" >"$state/mode"
  look=0
  confirm_usb_loader /dev/sdb1 "$CANON" || look=$?
}
mounts() { grep -c "^mount /dev/sdb1$" "$log"; }
unmounts() { grep -c "^unmount /dev/sdb1$" "$log"; }
no_unmount() {
  if grep -q '^unmount ' "$log"; then
    echo "unmounted a mount this process does not own" >&2
    cat "$log" >&2
    exit 1
  fi
}
look_at premounted
[[ $look -eq 0 && ! -s $log ]]
look_at success
[[ $look -eq 0 && $(mounts) -eq 1 && $(unmounts) -eq 1 ]]
look_at already
[[ $look -eq 0 && $(mounts) -eq 1 && -z ${PICK_OWNED_DEV:-} && -z ${PICK_OWNED_TARGET:-} ]]
no_unmount
look_at mismatch
[[ $look -eq 12 && $(mounts) -eq 1 && -z ${PICK_OWNED_DEV:-} ]]
no_unmount
look_at badflags
[[ $look -eq 12 && $(mounts) -eq 1 && -z ${PICK_OWNED_DEV:-} ]]
no_unmount
look_at noline
[[ $look -eq 12 && $(mounts) -eq 1 && -z ${PICK_OWNED_DEV:-} && -z ${PICK_OWNED_TARGET:-} && -f $state/mounted-sdb1 ]]
no_unmount
look_at timeout-ro
[[ $look -eq 13 && $(mounts) -eq 1 && -z ${PICK_OWNED_DEV:-} && -z ${PICK_OWNED_TARGET:-} && -f $state/mounted-sdb1 ]]
no_unmount
look_at timeout-rw
[[ $look -eq 13 && -z ${PICK_OWNED_DEV:-} && -f $state/mounted-sdb1 ]]
no_unmount
look_at timeout-none
[[ $look -eq 14 && -z ${PICK_OWNED_DEV:-} && ! -f $state/mounted-sdb1 ]]
no_unmount
look_at killed-ro
[[ $look -eq 13 && -z ${PICK_OWNED_DEV:-} ]]
no_unmount
look_at signaled-ro
[[ $look -eq 13 && -z ${PICK_OWNED_DEV:-} ]]
no_unmount
reset_state
printf '%s\n' marker >"$state/mode"
printf '%s\n' /run/media/tb-new >"$state/target"
printf '%s\n' 'ro,nosuid,nodev,noexec,relatime' >"$state/opts"
: >"$state/mounted-sdb1"
printf '%s\n' 1 >"$state/unmount-fails"
PICK_OWNED_DEV=/dev/sdb1
PICK_OWNED_TARGET=/run/media/tb-new
pick_cleanup
[[ $PICK_OWNED_DEV == /dev/sdb1 && -f $state/mounted-sdb1 && $(unmounts) -eq 1 ]]
pick_cleanup
[[ -z ${PICK_OWNED_DEV:-} && -z ${PICK_OWNED_TARGET:-} && ! -f $state/mounted-sdb1 && $(unmounts) -eq 2 ]]
arm_msg() {
  local mode=$1 msg=$2 out status
  reset_state
  printf '%s\n' "$mode" >"$state/mode"
  set +e
  out=$(arm_usb PICK-1 0 0)
  status=$?
  set -e
  [[ $status -ne 0 ]]
  jq -e --arg msg "$msg" '.ok == false and .error == $msg' <<<"$out" >/dev/null
  [[ ! -s $state/calls ]]
}
left_mounted="Could not finish looking at that USB stick, so the volume was left mounted and next boot was not changed."
not_mounted="Could not finish looking at that USB stick, so next boot was not changed."
# The loader file is present. An unknown mount still must not change next boot.
for mode in timeout-ro killed-ro signaled-ro timeout-rw; do
  arm_msg "$mode" "$left_mounted"
  [[ $(mounts) -eq 1 && -f $state/mounted-sdb1 ]]
  no_unmount
done
arm_msg timeout-none "$not_mounted"
[[ $(mounts) -eq 1 && ! -f $state/mounted-sdb1 ]]
no_unmount
arm_msg noline "Could not look at that USB stick, so next boot was not changed."
[[ $(mounts) -eq 1 && -f $state/mounted-sdb1 ]]
no_unmount
rm -f -- "/run/media/tb-new/EFI/BOOT/$LNAME" "/run/media/tb-new/EFI/BOOT/$OTHER"
arm_msg noloader "This USB stick has no UEFI boot loader, so next boot was not changed."
[[ $(mounts) -eq 1 && $(unmounts) -eq 1 ]]
printf 'x' >"/run/media/tb-new/EFI/BOOT/$OTHER"
arm_msg wrongarch "This USB stick has no loader for this computer, so next boot was not changed."
[[ $(mounts) -eq 1 && $(unmounts) -eq 1 ]]
arm_msg mismatch "Could not look at that USB stick, so next boot was not changed."
[[ $(mounts) -eq 1 ]]
no_unmount
wrap=$(mktemp)
cat >"$wrap" <<'EOF'
#!/usr/bin/bash
set -euo pipefail
# shellcheck disable=SC1090
source "$USB_PICK_LIB"
trusted_executable() { return 0; }
trusted_path() { return 0; }
jq() { /usr/bin/jq "$@"; }
release_holder() { return 0; }
JQ=/usr/bin/jq
TR=/usr/bin/tr
SHA256=/usr/bin/sha256sum
SETSID=/usr/bin/setsid
TIMEOUT_BIN=/usr/bin/timeout
HEAD=/usr/bin/head
FINDMNT=$USB_PICK_BIN/findmnt
UDISKSCTL=$USB_PICK_BIN/udisksctl
export TARGET_BOOT_LEADER=1
trap reap_group TERM INT
trap on_exit EXIT
confirm_usb_loader /dev/sdb1 "$CANON" || true
EOF
term_case() {
  local mode=$1 mounted=$2 wpid held=0 i leftover
  reset_state
  printf '%s\n' "$mode" >"$state/mode"
  setsid /usr/bin/bash "$wrap" >"$state/out" 2>"$state/err" &
  wpid=$!
  for ((i = 0; i < 100; i++)); do
    if [[ -s $state/holding ]]; then
      held=1
      break
    fi
    sleep 0.05
  done
  if [[ $held -ne 1 ]]; then
    echo "the pick mount did not start ($mode)" >&2
    cat "$state/err" >&2 || true
    kill -KILL "$wpid" 2>/dev/null || true
    wait "$wpid" 2>/dev/null || true
    exit 1
  fi
  kill -TERM "$wpid" || true
  for ((i = 0; i < 40; i++)); do
    if ! kill -0 "$wpid" 2>/dev/null; then
      break
    fi
    sleep 0.1
  done
  if kill -0 "$wpid" 2>/dev/null; then
    echo "the pick did not stop after TERM ($mode)" >&2
    kill -KILL "$wpid" 2>/dev/null || true
  fi
  wait "$wpid" 2>/dev/null || true
  if [[ -f $state/pids ]]; then
    while read -r leftover; do
      [[ $leftover =~ ^[0-9]+$ ]] || continue
      kill -KILL "$leftover" 2>/dev/null || true
    done <"$state/pids"
  fi
  if [[ $(mounts) -ne 1 ]]; then
    echo "mount was not attempted ($mode)" >&2
    cat "$log" >&2 || true
    exit 1
  fi
  if grep -q '^unmount ' "$log"; then
    echo "a mount was unmounted after TERM ($mode)" >&2
    cat "$log" >&2 || true
    exit 1
  fi
  if [[ -s $state/calls ]]; then
    echo "firmware command after TERM ($mode)" >&2
    cat "$state/calls" >&2 || true
    exit 1
  fi
  if [[ $mounted -eq 1 ]]; then
    if ! jq -e '.ok == false and .error == "Could not finish looking at that USB stick, so the volume was left mounted and next boot was not changed."' <"$state/out" >/dev/null; then
      echo "TERM did not report the volume left mounted ($mode)" >&2
      cat "$state/out" >&2 || true
      cat "$state/err" >&2 || true
      exit 1
    fi
  elif ! jq -e '.ok == false and .error == "Could not finish looking at that USB stick, so next boot was not changed."' <"$state/out" >/dev/null; then
    echo "TERM did not report the unfinished look ($mode)" >&2
    cat "$state/out" >&2 || true
    cat "$state/err" >&2 || true
    exit 1
  fi
}
# TERM during the mount used to unmount a restricted mount. It stays mounted.
term_case sleep-ro 1
term_case sleep-rw 1
term_case sleep-none 0
PICK_EOF
unshare --user --map-root-user --mount /usr/bin/bash "$pick" "$cli"
rm -f -- "$pick"

# A partitioned stick with no partuuid used to match any "Reboot into USB"
# row that had the fallback loader. That is not the selected partition.
# The dry-run must fail before it prints a create or a BootNext command.
blank=$root/test/fixtures/usb-blank.json
cat >"$blank" <<'EOF'
[
  {
    "key": "BLANKPART-1",
    "label": "DVD_ROM",
    "size": "28.7G",
    "loader": "\\EFI\\BOOT\\BOOTX64.EFI",
    "loaderName": "BOOTX64.EFI",
    "disk": "/dev/sdz",
    "part": 1,
    "partuuid": "",
    "model": "SanDisk Cruzer",
    "serial": "BLANKPART"
  }
]
EOF
set +e
blank_dry=$("$cli" reboot-into-usb BLANKPART-1 --dry-run --fixture "$fix" --usb-fixture "$blank" 2>/dev/null)
blank_status=$?
set -e
[[ $blank_status -ne 0 ]]
jq -e '.ok == false and (.error | test("identify")) and (has("argv") | not)' <<<"$blank_dry" >/dev/null

# The same uuid in a file path is not the HD() field. Partition 2 is not
# the HD(1) node that contains this guid. Neither reuses Boot0006.
other_part=$root/test/fixtures/usb-other-part.json
cat >"$other_part" <<'EOF'
[
  {
    "key": "OTHERPART-2",
    "label": "VENTOY",
    "size": "57G",
    "loader": "\\EFI\\BOOT\\BOOTX64.EFI",
    "loaderName": "BOOTX64.EFI",
    "disk": "/dev/sdy",
    "part": 2,
    "partuuid": "0a8bf0ff-1cba-46c1-8769-bc6557984e51",
    "model": "SanDisk",
    "serial": "OTHERPART"
  }
]
EOF
other_dry=$("$cli" bootnext-usb OTHERPART-2 --dry-run --fixture "$fix" --usb-fixture "$other_part")
jq -e '
  .ok == true and .dryRun == true
  and .argv == ["/usr/local/libexec/io.github.07dcolem.target-boot/arm-usb","--create-part","0000","/dev/sdy","2","\\EFI\\BOOT\\BOOTX64.EFI"]
' <<<"$other_dry" >/dev/null

buried=$root/test/fixtures/buried.txt
buried_usb=$root/test/fixtures/usb-buried.json
printf '%s\n' \
  'BootCurrent: 0005' \
  'BootOrder: 0005,0001,0006' \
  $'Boot0006* UEFI OS\tHD(1,GPT,aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee,0x800,0x1000)/\\EFI\\BOOT\\0a8bf0ff-1cba-46c1-8769-bc6557984e51\\BOOTX64.EFI' \
  >"$buried"
cat >"$buried_usb" <<'EOF'
[
  {
    "key": "BURIED-1",
    "label": "VENTOY",
    "size": "57G",
    "loader": "\\EFI\\BOOT\\BOOTX64.EFI",
    "loaderName": "BOOTX64.EFI",
    "disk": "/dev/sdy",
    "part": 1,
    "partuuid": "0a8bf0ff-1cba-46c1-8769-bc6557984e51",
    "model": "SanDisk",
    "serial": "BURIED"
  }
]
EOF
buried_dry=$("$cli" bootnext-usb BURIED-1 --dry-run --fixture "$buried" --usb-fixture "$buried_usb")
jq -e '
  .ok == true and .dryRun == true
  and .argv[1] == "--create-part"
  and .argv[2] != "0006"
' <<<"$buried_dry" >/dev/null

# libefivar prints an MBR disk signature with %x. 00001234 is 0x1234.
# The partition number in the partuuid has to be the partition being armed.
mbr=$root/test/fixtures/mbr.txt
mbr_usb=$root/test/fixtures/usb-mbr.json
printf '%s\n' \
  'BootCurrent: 0005' \
  'BootOrder: 0005' \
  $'Boot0004* Reboot into USB\tHD(1,MBR,0x1234,0x800,0x100000)/\\EFI\\BOOT\\BOOTX64.EFI' \
  $'Boot0003* Reboot into USB\tHD(1)/\\EFI\\BOOT\\BOOTX64.EFI' \
  >"$mbr"
cat >"$mbr_usb" <<'EOF'
[
  {
    "key": "MBRSTICK-1",
    "label": "VENTOY",
    "size": "8G",
    "loader": "\\EFI\\BOOT\\BOOTX64.EFI",
    "loaderName": "BOOTX64.EFI",
    "disk": "/dev/sdy",
    "part": 1,
    "partuuid": "00001234-01",
    "model": "Example",
    "serial": "MBRSTICK"
  }
]
EOF
mbr_dry=$("$cli" bootnext-usb MBRSTICK-1 --dry-run --fixture "$mbr" --usb-fixture "$mbr_usb")
jq -e '
  .ok == true and .dryRun == true
  and .argv == ["/usr/bin/efibootmgr","--bootnext","0004"]
' <<<"$mbr_dry" >/dev/null
cat >"$mbr_usb" <<'EOF'
[
  {
    "key": "MBRSTICK-3",
    "label": "VENTOY",
    "size": "8G",
    "loader": "\\EFI\\BOOT\\BOOTX64.EFI",
    "loaderName": "BOOTX64.EFI",
    "disk": "/dev/sdy",
    "part": 3,
    "partuuid": "927a7490-03",
    "model": "Example",
    "serial": "MBRSTICK"
  }
]
EOF
mbr_new=$("$cli" bootnext-usb MBRSTICK-3 --dry-run --fixture "$mbr" --usb-fixture "$mbr_usb")
jq -e '
  .ok == true and .dryRun == true
  and .argv == ["/usr/local/libexec/io.github.07dcolem.target-boot/arm-usb","--create-part","0000","/dev/sdy","3","\\EFI\\BOOT\\BOOTX64.EFI"]
' <<<"$mbr_new" >/dev/null
cat >"$mbr_usb" <<'EOF'
[
  {
    "key": "MBRSTICK-3",
    "label": "VENTOY",
    "size": "8G",
    "loader": "\\EFI\\BOOT\\BOOTX64.EFI",
    "loaderName": "BOOTX64.EFI",
    "disk": "/dev/sdy",
    "part": 3,
    "partuuid": "927a7490-01",
    "model": "Example",
    "serial": "MBRSTICK"
  }
]
EOF
set +e
mbr_bad=$("$cli" bootnext-usb MBRSTICK-3 --dry-run --fixture "$mbr" --usb-fixture "$mbr_usb" 2>/dev/null)
mbr_bad_status=$?
set -e
[[ $mbr_bad_status -ne 0 ]]
jq -e '.ok == false and (.error | test("identify")) and (has("argv") | not)' <<<"$mbr_bad" >/dev/null
if grep -q 'contains($uuid' "$cli"; then
  echo "partition identity still uses a partuuid substring" >&2
  exit 1
fi

dry=$("$cli" reboot-into 0001 --dry-run --fixture "$fix")
jq -e '
  .ok == true and .dryRun == true and .action == "reboot-into" and .id == "0001"
  and .argv == ["/usr/bin/efibootmgr","--bootnext","0001"]
  and (.reboot == ["/usr/bin/omarchy-system-reboot"] or .reboot == ["/usr/bin/systemctl","reboot","--no-wall"])
' <<<"$dry" >/dev/null

clear_dry=$("$cli" clear-next --dry-run --fixture "$fix")
jq -e '.ok == true and .dryRun == true and .argv == ["/usr/bin/efibootmgr","--delete-bootnext"]' <<<"$clear_dry" >/dev/null

set +e
bad=$("$cli" reboot-into '0001;reboot' --dry-run --fixture "$fix" 2>/dev/null)
bad_status=$?
set -e
[[ $bad_status -ne 0 ]]
jq -e '.ok == false' <<<"$bad" >/dev/null

set +e
unknown=$("$cli" bootnext 0002 --dry-run --fixture "$fix" 2>/dev/null)
unknown_status=$?
set -e
[[ $unknown_status -ne 0 ]]
jq -e '.ok == false and (.error | test("not in the firmware"))' <<<"$unknown" >/dev/null

set +e
fixture_write=$("$cli" bootnext 0001 --fixture "$fix" 2>/dev/null)
fixture_status=$?
set -e
[[ $fixture_status -ne 0 ]]
jq -e '.ok == false and (.error | test("fixture"))' <<<"$fixture_write" >/dev/null

set +e
usb_write=$("$cli" reboot-into-usb ABCD1234-1 --fixture "$fix" --usb-fixture "$usb" 2>/dev/null)
usb_write_status=$?
set -e
[[ $usb_write_status -ne 0 ]]
jq -e '.ok == false and (.error | test("fixture"))' <<<"$usb_write" >/dev/null

set +e
bad_usb=$("$cli" reboot-into-usb '../sda' --dry-run --fixture "$fix" --usb-fixture "$usb" 2>/dev/null)
bad_usb_status=$?
set -e
[[ $bad_usb_status -ne 0 ]]
jq -e '.ok == false' <<<"$bad_usb" >/dev/null

# The helper may read BootOrder. A USB boot may create one entry with
# --create-only, and may delete a recorded entry that is not in BootOrder.
# Bare --create would insert the new id into BootOrder.
if grep -E -n -- '--bootorder|bootctl|set-default|(^|[^[:alnum:]_-])--create([^[:alnum:]_-]|$)|--timeout|(^|[^[:alnum:]_-])--active([^[:alnum:]_-]|$)|--inactive' "$cli"; then
  echo "forbidden firmware operation is present in $cli" >&2
  exit 1
fi
grep -q -- '--create-only' "$cli"
grep -q -- '--delete-bootnum' "$cli"
grep -q 'owned == true and .inOrder != true' "$cli"

# Every efibootmgr mention is the pinned system path, a comment, a read,
# BootNext, a create-only USB entry, or deletion of an owned entry.
while IFS= read -r line; do
  [[ $line == *efibootmgr* ]] || continue
  case $line in
    *'EFIBOOTMGR=/usr/bin/efibootmgr'*|*'efibootmgr is not installed'*|*'# '*)
      ;;
    *'--create-only'*|*'--delete-bootnum'*|*'--bootnext'*|*'--delete-bootnext'*)
      ;;
    *)
      echo "unexpected efibootmgr invocation: $line" >&2
      exit 1
      ;;
  esac
done <"$cli"

# pkexec does not treat -- as the end of its own options. A leading -- is
# the program name, so elevation must name the binary directly.
if grep -n -E 'pkexec[[:space:]]+--' "$cli"; then
  echo "pkexec would try to run a program named --" >&2
  exit 1
fi

# Privileged and parsing tools stay on absolute paths. command -v would
# accept a shadow earlier in the caller's PATH.
if grep -n -E 'command -v .*(efibootmgr|sudo|pkexec|jq|systemctl|omarchy-system-reboot|efivar|python3)' "$cli"; then
  echo "a privileged tool is resolved through PATH" >&2
  exit 1
fi

# efivar writes one Boot#### load option and nothing else. The name is the
# EFI global GUID plus Boot and four hex digits. --append, --import, and
# --export would change a different variable or skip the write.
if grep -n -E -- '--append|--import|--export|--attributes' "$cli"; then
  echo "efivar is used for more than one Boot entry write" >&2
  exit 1
fi
grep -q '8be4df61-93ca-11d2-aa0d-00e098032b8c' "$cli"
grep -q -F 'priv_exec "$ARM_USB" "$id" "${STALE_IDS[@]}"' "$cli"
grep -q 'CAPTURE_FD=$LOADOPT_FD' "$cli"
grep -q 'SEALED_PATH="/proc/$$/fd/${LOADOPT_FD}"' "$cli"
grep -q '/usr/local/libexec/io.github.07dcolem.target-boot/arm-usb' "$cli"
grep -q '/usr/local/libexec/io.github.07dcolem.target-boot/arm-usb' "$root/bin/arm-usb"
grep -q -- '"--write", "--datafile"' "$root/bin/arm-usb"
grep -q 'memfd_create("loadopt", os.MFD_ALLOW_SEALING | os.MFD_CLOEXEC)' "$root/bin/arm-usb"
grep -q 'sys.stdin.buffer.read(513)' "$root/bin/arm-usb"
if grep -n 'priv_exec "$ARM_USB".*\(data_path\|SEALED_PATH\)' "$cli"; then
  echo "the load option path would be an argument of the root helper" >&2
  exit 1
fi
if grep -n 'mktemp' "$cli" | grep -v 'mktemp -p'; then
  echo "a temporary file is not confined to its destination directory" >&2
  exit 1
fi
if grep -n 'StdioCollector' "$root/Panel.qml"; then
  echo "a process still collects output without a cap" >&2
  exit 1
fi
if grep -n -E 'capture_output=True|communicate\(' "$root/bin/arm-usb"; then
  echo "the root helper collects output before the cap" >&2
  exit 1
fi
grep -q '<allow_active>auth_admin</allow_active>' "$root/polkit/io.github.07dcolem.target-boot.policy"
if grep -n -E 'auth_admin_keep|<allow_active>yes</allow_active>|<allow_any>yes</allow_any>' "$root/polkit/io.github.07dcolem.target-boot.policy"; then
  echo "the USB helper policy would skip the password" >&2
  exit 1
fi
if grep -n -E 'bash[[:space:]]+-c|sh[[:space:]]+-c|shell=True|os\.system' "$cli" "$root/bin/arm-usb" "$root/bin/supervise"; then
  echo "a shell string would be executed" >&2
  exit 1
fi
python3 -I -S - "$root/bin/arm-usb" <<'PY'
import contextlib
import fcntl
import io
import mmap
import os
import subprocess
import sys
import time
path = sys.argv[1]
ns = {"__name__": "arm_usb", "__file__": path}
with open(path, "r", encoding="utf-8") as handle:
    exec(compile(handle.read(), path, "exec"), ns)
run = ns["run"]
done = run(["/usr/bin/printf", "ok"])
if done.returncode != 0 or done.stdout != b"ok":
    sys.exit("short command was not kept")

def expect_stop(args):
    sink = io.StringIO()
    with contextlib.redirect_stderr(sink):
        try:
            run(args)
        except SystemExit as exc:
            if exc.code != 2:
                sys.exit("stop exit was %s" % exc.code)
            return
    sys.exit("a command past the cap was kept")

expect_stop(["/usr/bin/printf", "%s", "x" * 300000])
started = time.monotonic()
expect_stop(["/usr/bin/sleep", "30"])
if time.monotonic() - started > 12:
    sys.exit("the deadline was longer than 12 seconds")

# efivar mmaps --datafile. A memfd created with flags 0 rejects the seal,
# so the helper must allow sealing or the write never starts.
blob = b"sealed-load-option"
fd = ns["open_load_option"](blob)
try:
    seals = fcntl.fcntl(fd, fcntl.F_GET_SEALS)
    needed = (fcntl.F_SEAL_WRITE | fcntl.F_SEAL_SHRINK
              | fcntl.F_SEAL_GROW | fcntl.F_SEAL_SEAL)
    if (seals & needed) != needed:
        sys.exit("the load option was not sealed")
    path = "/proc/%d/fd/%d" % (os.getpid(), fd)
    child = subprocess.run(
        ["/usr/bin/python3", "-I", "-S", "-c",
         "import mmap, os, sys\n"
         "raw = os.open(sys.argv[1], os.O_RDONLY)\n"
         "size = os.fstat(raw).st_size\n"
         "view = mmap.mmap(raw, size, mmap.MAP_PRIVATE | mmap.MAP_POPULATE, mmap.PROT_READ)\n"
         "sys.stdout.buffer.write(view[:])\n",
         path],
        check=False, capture_output=True)
    if child.returncode != 0 or child.stdout != blob:
        sys.exit("efivar could not map the sealed load option")
finally:
    os.close(fd)

armed = "\n".join([
    "BootNext: 0008",
    "BootOrder: 0005,0001,0006",
    "Boot0008* Reboot into USB\tHD(1)/\\EFI\\BOOT\\BOOTX64.EFI",
    "Boot0000* Reboot into USB\tHD(1)/\\EFI\\BOOT\\BOOTX64.EFI",
])
original = "0005,0001,0006"
if ns["may_drop_previous"](armed, "0000", "0008", original):
    sys.exit("the armed USB entry could be deleted before the switch")
switched = armed.replace("BootNext: 0008", "BootNext: 0000")
if not ns["may_drop_previous"](switched, "0000", "0008", original):
    sys.exit("the previous USB entry stayed after the new next boot stuck")
if ns["may_drop_previous"](switched, "0000", "0000", original):
    sys.exit("the new USB entry could be deleted as if it were the previous one")
if ns["may_drop_previous"](armed.replace("BootNext: 0008\n", ""), "0000", "0008", original):
    sys.exit("a USB entry could be deleted when BootNext was unset")
moved = switched.replace("BootOrder: 0005,0001,0006", "BootOrder: 0005,0000,0001")
if ns["may_drop_previous"](moved, "0000", "0008", original):
    sys.exit("a previous USB entry could be deleted after the saved order changed")
if ns["may_drop_new"](moved, "0000", original):
    sys.exit("the new USB entry could be deleted after it joined the saved order")
unarmed = switched.replace("BootNext: 0000", "BootNext: 0008")
if not ns["may_drop_new"](unarmed, "0000", original):
    sys.exit("an unarmed new USB entry was kept when the saved order was unchanged")
if ns["may_drop_new"](switched, "0000", original):
    sys.exit("the armed new USB entry could be deleted")
lock_path = os.path.join(os.environ.get("TMPDIR", "/tmp"), "target-boot-lock-%d" % os.getpid())
held = ns["acquire_firmware_lock"](lock_path, 0)
try:
    try:
        ns["acquire_firmware_lock"](lock_path, 0)
    except SystemExit as exc:
        if exc.code != 2:
            sys.exit("lock contention exited %s" % exc.code)
    else:
        sys.exit("a second next-boot operation took the firmware lock")
finally:
    os.close(held)
    os.unlink(lock_path)
body = open(sys.argv[1], encoding="utf-8").read().split("def write_mode", 1)[1].split("\ndef main", 1)[0]
if body.find("acquire_firmware_lock") < 0 or body.find("acquire_firmware_lock") > body.find("read_listing"):
    sys.exit("arm-usb reads firmware before it holds the next-boot lock")
helper = open(sys.argv[1], encoding="utf-8").read()
arm = helper.split("def arm_recorded", 1)[1].split("\ndef write_mode", 1)[0]
write = helper.split("def write_mode", 1)[1].split("\ndef parse_create_argv", 1)[0]
first_bytes = arm.find("stored_matches")
remember_at = arm.find("remember_created")
bootnext_at = arm.find('"--bootnext"')
retained_at = arm.find("selection_retained")
undo_at = arm.find("ensure_restored")
if min(first_bytes, remember_at, bootnext_at, retained_at, undo_at) < 0:
    sys.exit("arm_recorded is missing a check")
if not (first_bytes < remember_at < bootnext_at < retained_at < undo_at):
    sys.exit("BootNext is set before the new entry is recorded")
if '"--delete-bootnum"' in arm or '"--bootnext"' in arm.split("remember_created", 1)[0]:
    sys.exit("BootNext is set before the entry is recorded")
delete_at = write.find('"--delete-bootnum"')
armed_at = write.find("arm_recorded(")
if min(armed_at, delete_at) < 0 or not (armed_at < delete_at):
    sys.exit("arm-usb deletes a USB entry before BootNext is set")
if '"--bootnext"' in write:
    sys.exit("write_mode sets BootNext on its own")
if not (0 <= write.find("acquire_firmware_lock") < write.find("read_listing") < delete_at):
    sys.exit("arm-usb drops the next-boot lock before it deletes")
if "os.close(FIRMWARE_LOCK)" in write:
    sys.exit("arm-usb drops the next-boot lock before it deletes")
part_mode = helper.split("def create_part_mode", 1)[1].split("\ndef parse_drop_argv", 1)[0]
if '"--bootnext"' in part_mode or "release_unrecorded" in helper or "still_named" in helper:
    sys.exit("partitioned create sets BootNext before the entry is verified")
if not (part_mode.find("load_partition_geometry") < part_mode.find('"--create-only"') < part_mode.find("arm_recorded")):
    sys.exit("partitioned create writes firmware before the partition is identified")
apply_fn = helper.split("def apply_restore", 1)[1].split("\ndef restore_previous_next", 1)[0]
code_at = apply_fn.find("returncode")
if code_at < 0 or apply_fn.find("read_listing", code_at) < 0:
    sys.exit("BootNext is not read back after it is restored")
mode = helper.split("def restore_mode():", 1)[1].split("\ndef write_mode():", 1)[0]
lock_at = mode.find("acquire_firmware_lock")
run_at = mode.find("run_locked_restore")
if lock_at < 0 or run_at < 0 or run_at < lock_at:
    sys.exit("restore reads firmware before the lock")
if "read_listing" in mode[:lock_at] or "stored_matches" in mode[:lock_at]:
    sys.exit("restore reads firmware before the lock")
import tempfile
blob = bytes.fromhex("01" * 16)
store = tempfile.mkdtemp()
try:
    name = "Boot0001-" + ns["GUID"]
    raw = ns["ATTR"] + blob
    with open(os.path.join(store, name), "wb") as handle:
        handle.write(raw)
    if not ns["stored_matches"]("0001", blob, store):
        sys.exit("the stored load option did not match the bytes just written")
    if ns["stored_matches"]("0001", blob[:-1] + b"\x02", store):
        sys.exit("a different load option matched the selected drive")
    os.remove(os.path.join(store, name))
    with open(os.path.join(store, name), "wb") as handle:
        handle.write(b"\x00\x00\x00\x00" + blob)
    if ns["stored_matches"]("0001", blob, store):
        sys.exit("a load option with the wrong attribute word matched")
    os.remove(os.path.join(store, name))
    with open(os.path.join(store, "other"), "wb") as handle:
        handle.write(raw)
    os.symlink("other", os.path.join(store, name))
    if ns["stored_matches"]("0001", blob, store):
        sys.exit("a symlinked load option matched")
finally:
    subprocess.run(["rm", "-rf", "--", store], check=False)
link = tempfile.mkdtemp()
try:
    os.symlink(link, link + "-link")
    if ns["stored_matches"]("0001", blob, link + "-link"):
        sys.exit("a symlinked variable directory matched")
finally:
    os.unlink(link + "-link")
    os.rmdir(link)

# A failed check has to put BootNext back and remove the entry this write
# created. The restore is confirmed from the listing. A delete of that entry
# waits until BootNext no longer names it.
order = "0005,0001,0006"
new_line = "Boot0000* Reboot into USB\tHD(1)/\\EFI\\BOOT\\BOOTX64.EFI"

def firmware_text(boot_next, keep_entry, boot_order=order, also=()):
    lines = ["BootOrder: " + boot_order]
    if boot_next is not None:
        lines.insert(0, "BootNext: " + boot_next)
    if keep_entry:
        lines.append(new_line)
    for item in also:
        lines.append("Boot%s* Reboot into USB\tHD(1)/\\EFI\\BOOT\\BOOTX64.EFI" % item)
    return "\n".join(lines) + "\n"

def scripted(reads):
    pending = list(reads)
    calls = []

    def fake_read():
        if not pending:
            ns["die"]("Could not read the EFI boot entries")
        return pending.pop(0)

    def fake_run(args):
        calls.append(list(args))
        return ns["Done"](0, b"", b"")

    ns["read_listing"] = fake_read
    ns["run"] = fake_run
    return calls

efi = ns["EFI"]
BLOB = b"\x01" * 16
ns["stored_matches"] = lambda *args, **kwargs: True
# Deletes need the helper's record plus the efivar bytes it names.
# The directory is a temp dir this user owns. Production uses /var/lib.
RECORD = tempfile.mkdtemp()
os.chmod(RECORD, 0o700)
EFIVARS = tempfile.mkdtemp()
ns["RECORD_DIRECTORY"] = RECORD
ns["EFIVAR_DIRECTORY"] = EFIVARS

def plant(ids, body=BLOB):
    raw = ns["ATTR"] + body
    mapping = {}
    for boot_id in ids:
        name = "Boot%s-%s" % (boot_id, ns["GUID"])
        with open(os.path.join(EFIVARS, name), "wb") as handle:
            handle.write(raw)
        mapping[boot_id] = {
            "bytes": body.hex(),
            "nonce": "ab" * 16,
            "created": 1700000000,
        }
    ns["save_store"](mapping, RECORD)

plant(["0000"])
unset_then_gone = scripted([
    firmware_text("0000", True),
    firmware_text(None, True),
    firmware_text(None, True),
    firmware_text(None, False),
])
ns["ensure_restored"]("0000", order, None, True, BLOB)
if unset_then_gone != [
    [efi, "--delete-bootnext"],
    [efi, "--bootnum", "0000", "--delete-bootnum"],
]:
    sys.exit("a failed check left BootNext or the new entry in place: %s" % unset_then_gone)

plant(["0000"])
previous_then_gone = scripted([
    firmware_text("0000", True, also=("0001",)),
    firmware_text("0001", True, also=("0001",)),
    firmware_text("0001", True, also=("0001",)),
    firmware_text("0001", False, also=("0001",)),
])
ns["ensure_restored"]("0000", order, "0001", True, BLOB)
if previous_then_gone[0] != [efi, "--bootnext", "0001"]:
    sys.exit("BootNext was not put back to the captured id: %s" % previous_then_gone)
if any("--bootnum" in call and "0001" in call for call in previous_then_gone):
    sys.exit("the previous entry was removed while restoring it: %s" % previous_then_gone)

plant(["0000"])
already = scripted([
    firmware_text(None, True),
    firmware_text(None, True),
    firmware_text(None, False),
])
ns["ensure_restored"]("0000", order, None, True, BLOB)
if already != [[efi, "--bootnum", "0000", "--delete-bootnum"]]:
    sys.exit("an already restored BootNext was written again: %s" % already)

changed_calls = scripted([
    firmware_text("0000", True, "0005,0000", also=("0001",)),
    firmware_text("0001", True, "0005,0000", also=("0001",)),
])
changed_err = io.StringIO()
with contextlib.redirect_stderr(changed_err):
    try:
        ns["ensure_restored"]("0000", order, "0001", True, BLOB)
    except SystemExit as exc:
        if exc.code != 2 or "boot order changed" not in changed_err.getvalue():
            sys.exit("a changed boot order was not reported (%s)" % changed_err.getvalue())
    else:
        sys.exit("a changed boot order was ignored")
if any("--delete-bootnum" in call for call in changed_calls):
    sys.exit("the new entry was deleted after the saved order changed")
if any("bootorder" in arg for call in changed_calls for arg in call):
    sys.exit("BootOrder was rewritten after it changed")
if not changed_calls or changed_calls[0][1:] != ["--bootnext", "0001"]:
    sys.exit("a listed previous entry was not restored: %s" % changed_calls)

stuck = scripted([
    firmware_text("0000", True),
    firmware_text("0000", True),
])
stuck_err = io.StringIO()
with contextlib.redirect_stderr(stuck_err):
    try:
        ns["ensure_restored"]("0000", order, None, True, BLOB)
    except SystemExit as exc:
        if exc.code != 2 or "could not be restored" not in stuck_err.getvalue():
            sys.exit("a failed restore was not reported (%s)" % stuck_err.getvalue())
    else:
        sys.exit("a failed restore was treated as success")
if any("--delete-bootnum" in call for call in stuck):
    sys.exit("the new entry was deleted before BootNext was restored")

def named(calls, *args):
    return any(call[1:] == list(args) for call in calls)

def no_order(calls):
    if any("bootorder" in arg for call in calls for arg in call):
        sys.exit("BootOrder was rewritten: %s" % calls)

# The previous id is still listed, so BootNext names it.
kept = scripted([
    firmware_text("0000", True, also=("0001",)),
    firmware_text("0001", True, also=("0001",)),
])
ns["restore_previous_next"]("0001", "0000", BLOB)
if kept[0][1:] != ["--bootnext", "0001"]:
    sys.exit("a listed previous entry was cleared: %s" % kept)

# The previous id is gone. Clear BootNext and say so. Do not name it.
gone_direct = scripted([
    firmware_text("0000", True),
    firmware_text(None, True),
])
gone_err = io.StringIO()
with contextlib.redirect_stderr(gone_err):
    try:
        ns["restore_previous_next"]("0001", "0000", BLOB)
    except SystemExit as exc:
        if exc.code != 2 or "previous next-boot entry is gone" not in gone_err.getvalue():
            sys.exit("a missing previous entry was not reported (%s)" % gone_err.getvalue())
        if "next boot was cleared" not in gone_err.getvalue():
            sys.exit("clearing next boot was not reported (%s)" % gone_err.getvalue())
    else:
        sys.exit("a missing previous entry was named")
if gone_direct != [[efi, "--delete-bootnext"]]:
    sys.exit("a missing previous entry was named: %s" % gone_direct)

gone_wrap = scripted([
    firmware_text("0000", True),
    firmware_text(None, True),
])
gone_wrap_err = io.StringIO()
with contextlib.redirect_stderr(gone_wrap_err):
    try:
        ns["ensure_restored"]("0000", order, "0001", True, BLOB)
    except SystemExit as exc:
        if exc.code != 2 or "previous next-boot entry is gone" not in gone_wrap_err.getvalue():
            sys.exit("ensure_restored named a missing entry (%s)" % gone_wrap_err.getvalue())
    else:
        sys.exit("ensure_restored named a missing entry")
if gone_wrap != [[efi, "--delete-bootnext"]]:
    sys.exit("ensure_restored named a missing entry: %s" % gone_wrap)
if named(gone_wrap, "--bootnext", "0001") or any("--delete-bootnum" in call for call in gone_wrap):
    sys.exit("the new entry was removed or the missing id was named: %s" % gone_wrap)

# Order changed and the previous entry is gone. Do not name it or rewrite BootOrder.
gone_order = scripted([
    firmware_text("0000", True, "0005,0000"),
    firmware_text(None, True, "0005,0000"),
])
gone_order_err = io.StringIO()
with contextlib.redirect_stderr(gone_order_err):
    try:
        ns["ensure_restored"]("0000", order, "0001", True, BLOB)
    except SystemExit as exc:
        if exc.code != 2 or "boot order changed" not in gone_order_err.getvalue():
            sys.exit("a changed order with a missing entry was not reported (%s)" % gone_order_err.getvalue())
    else:
        sys.exit("a changed order with a missing entry was ignored")
if named(gone_order, "--bootnext", "0001") or any("--delete-bootnum" in call for call in gone_order):
    sys.exit("a missing entry was named after the order changed: %s" % gone_order)
if gone_order != [[efi, "--delete-bootnext"]]:
    sys.exit("BootNext was not cleared after the order changed: %s" % gone_order)
no_order(gone_order)

def usb_listing(boot_next, ids, boot_order=order):
    lines = []
    if boot_next is not None:
        lines.append("BootNext: " + boot_next)
    lines.append("BootOrder: " + boot_order)
    for item in ids:
        lines.append("Boot%s* Reboot into USB\tHD(1)/\\EFI\\BOOT\\BOOTX64.EFI" % item)
    return "\n".join(lines) + "\n"

helper_path = sys.argv[1]

def drive_write(reads, delete_code=0, stored_fail_on=None, stored_fail_from=None, recorded=("0000", "0008")):
    pending = list(reads)
    calls = []
    seen = {"n": 0}
    record = tempfile.mkdtemp()
    os.chmod(record, 0o700)
    efivars = tempfile.mkdtemp()
    ns["RECORD_DIRECTORY"] = record
    ns["EFIVAR_DIRECTORY"] = efivars
    if recorded:
        plant_ids = list(recorded)
        raw = ns["ATTR"] + BLOB
        mapping = {}
        for boot_id in plant_ids:
            name = "Boot%s-%s" % (boot_id, ns["GUID"])
            with open(os.path.join(efivars, name), "wb") as handle:
                handle.write(raw)
            mapping[boot_id] = {
                "bytes": BLOB.hex(),
                "nonce": "ab" * 16,
                "created": 1700000000,
            }
        ns["save_store"](mapping, record)

    def fake_read():
        if not pending:
            ns["die"]("Could not read the EFI boot entries")
        return pending.pop(0)

    def fake_run(args):
        calls.append(list(args))
        code = delete_code if args[1:] == ["--bootnum", "0008", "--delete-bootnum"] else 0
        return ns["Done"](code, b"", b"")

    def fake_stored(boot_id, blob, directory=None):
        seen["n"] += 1
        if stored_fail_on is not None and seen["n"] == stored_fail_on:
            return False
        if stored_fail_from is not None and seen["n"] >= stored_fail_from:
            return False
        return True

    ns["read_listing"] = fake_read
    ns["run"] = fake_run
    ns["stored_matches"] = fake_stored
    ns["plugin_option"] = lambda *args, **kwargs: True
    ns["assert_installed"] = lambda: None
    ns["require_root"] = lambda: None
    ns["read_stdin_option"] = lambda: b"\x01" * 16
    ns["write_option"] = lambda boot_id, blob: True
    ns["acquire_firmware_lock"] = lambda *args, **kwargs: 4
    ns["sys"].argv = ["arm-usb", "0000", "0008"]
    err = io.StringIO()
    with contextlib.redirect_stderr(err):
        try:
            ns["write_mode"]()
        except SystemExit as exc:
            return calls, exc.code, err.getvalue()
    return calls, 0, err.getvalue()

both = ["0008", "0000"]
# The new entry exists and BootNext was set, but the stored bytes do not match.
# The previous entry stays, and BootNext is put back to it.
early = drive_write([
    usb_listing("0008", ["0008"]),
    usb_listing("0008", both),
    usb_listing("0000", both),
    usb_listing("0000", both),
    usb_listing("0008", both),
    usb_listing("0008", both),
    usb_listing("0008", ["0008"]),
], stored_fail_on=2)
if early[1] != 2 or "Next boot did not stick" not in early[2]:
    sys.exit("a failed BootNext check was not restored (%s %s)" % (early[1], early[2]))
if named(early[0], "--bootnum", "0008", "--delete-bootnum"):
    sys.exit("the previous entry was deleted before BootNext was verified: %s" % early[0])
if not named(early[0], "--bootnext", "0008"):
    sys.exit("BootNext was not restored to the previous entry: %s" % early[0])
if early[0][0][1:] != ["--bootnext", "0000"]:
    sys.exit("BootNext was not set before the failed check: %s" % early[0])

# Success deletes the previous entry only after BootNext is set and verified.
ok = drive_write([
    usb_listing("0008", ["0008"]),
    usb_listing("0008", both),
    usb_listing("0000", both),
    usb_listing("0000", both),
    usb_listing("0000", ["0000"]),
])
if ok[1] != 0:
    sys.exit("a verified next boot failed (%s %s)" % (ok[1], ok[2]))
if ok[0] != [
    [efi, "--bootnext", "0000"],
    [efi, "--bootnum", "0008", "--delete-bootnum"],
]:
    sys.exit("the previous entry was not removed last: %s" % ok[0])

# The stale delete failed. Do not point BootNext back at the previous id.
failed_delete = drive_write([
    usb_listing("0008", ["0008"]),
    usb_listing("0008", both),
    usb_listing("0000", both),
    usb_listing("0000", both),
    usb_listing("0000", both),
], delete_code=1)
if failed_delete[1] != 3 or "Could not remove the previous USB boot entry" not in failed_delete[2]:
    sys.exit("a failed stale delete was rolled back (%s %s)" % (failed_delete[1], failed_delete[2]))
if named(failed_delete[0], "--bootnext", "0008"):
    sys.exit("a failed stale delete restored the previous id: %s" % failed_delete[0])
no_order(failed_delete[0])

# BootOrder changed during cleanup while the new selection still holds.
order_holds = drive_write([
    usb_listing("0008", ["0008"]),
    usb_listing("0008", both),
    usb_listing("0000", both),
    usb_listing("0000", both, "0005,0000"),
    usb_listing("0000", both, "0005,0000"),
])
if order_holds[1] != 3 or "boot order changed" not in order_holds[2]:
    sys.exit("a cleanup order change was rolled back (%s %s)" % (order_holds[1], order_holds[2]))
if named(order_holds[0], "--bootnext", "0008") or named(order_holds[0], "--bootnum", "0008", "--delete-bootnum"):
    sys.exit("a cleanup order change removed or restored the previous entry: %s" % order_holds[0])
no_order(order_holds[0])

# After the previous entry was removed, BootNext no longer holds. Clear it.
lost = drive_write([
    usb_listing("0008", ["0008"]),
    usb_listing("0008", both),
    usb_listing("0000", both),
    usb_listing("0000", both),
    usb_listing("0009", ["0000"]),
    usb_listing("0009", ["0000"]),
    usb_listing("0009", ["0000"]),
])
if lost[1] != 3 or ns["CHANGED_BY_OTHER"] not in lost[2]:
    sys.exit("a lost selection was not left alone (%s %s)" % (lost[1], lost[2]))
if named(lost[0], "--bootnext", "0008") or named(lost[0], "--delete-bootnext"):
    sys.exit("a third BootNext value was changed after cleanup: %s" % lost[0])
no_order(lost[0])

# BootOrder changed after that delete, and BootNext is a third value.
lost_order = drive_write([
    usb_listing("0008", ["0008"]),
    usb_listing("0008", both),
    usb_listing("0000", both),
    usb_listing("0000", both),
    usb_listing("0009", ["0000"], "0005,0000"),
    usb_listing("0009", ["0000"], "0005,0000"),
    usb_listing("0009", ["0000"], "0005,0000"),
])
if lost_order[1] != 3 or ns["CHANGED_BY_OTHER"] not in lost_order[2]:
    sys.exit("a third BootNext value was not left alone (%s %s)" % (lost_order[1], lost_order[2]))
if named(lost_order[0], "--bootnext", "0008") or named(lost_order[0], "--delete-bootnext"):
    sys.exit("a third BootNext value was changed after the order changed: %s" % lost_order[0])
no_order(lost_order[0])

# The label and the id match, but the stored bytes do not. That is not retained.
different = drive_write([
    usb_listing("0008", ["0008"]),
    usb_listing("0008", both),
    usb_listing("0000", both),
    usb_listing("0000", both),
    usb_listing("0000", both),
    usb_listing("0000", both),
], stored_fail_from=3)
if different[1] != 3 or ns["CHANGED_BY_OTHER"] not in different[2]:
    sys.exit("a different load option was treated as retained (%s %s)" % (different[1], different[2]))
if "left in place" in different[2] or named(different[0], "--bootnext", "0008") or named(different[0], "--delete-bootnext"):
    sys.exit("a different load option changed BootNext (%s %s)" % (different[0], different[2]))
no_order(different[0])

# --restore re-reads under the lock. A third value, or our id with different
# bytes, is left alone. A created entry is removed only when the identity,
# BootNext, and the saved order still match.
ident_b = "b %s %s" % (BLOB.hex(), order)

def run_restore(argv, ident, reads, stored=True, recorded=()):
    pending = list(reads)
    calls = []
    state = {"locked": False, "early": False}
    # A fresh store. A record left by drive_write must not prove a later delete.
    record = tempfile.mkdtemp()
    os.chmod(record, 0o700)
    efivars = tempfile.mkdtemp()
    ns["RECORD_DIRECTORY"] = record
    ns["EFIVAR_DIRECTORY"] = efivars
    if recorded:
        raw = ns["ATTR"] + BLOB
        mapping = {}
        for boot_id in recorded:
            name = "Boot%s-%s" % (boot_id, ns["GUID"])
            with open(os.path.join(efivars, name), "wb") as handle:
                handle.write(raw)
            mapping[boot_id] = {
                "bytes": BLOB.hex(),
                "nonce": "cd" * 16,
                "created": 1700000000,
            }
        ns["save_store"](mapping, record)

    def fake_read():
        if not state["locked"]:
            state["early"] = True
        if not pending:
            ns["die"]("Could not read the EFI boot entries")
        return pending.pop(0)

    def fake_run(args):
        calls.append(list(args))
        return ns["Done"](0, b"", b"")

    def fake_lock(*args, **kwargs):
        state["locked"] = True
        return 4

    class FakeIn:
        def __init__(self, data):
            self.buffer = io.BytesIO(data)

    ns["read_listing"] = fake_read
    ns["run"] = fake_run
    ns["stored_matches"] = lambda *args, **kwargs: stored
    ns["assert_installed"] = lambda: None
    ns["require_root"] = lambda: None
    ns["acquire_firmware_lock"] = fake_lock
    ns["sys"].argv = ["arm-usb", *argv]
    raw = ident if isinstance(ident, bytes) else (ident + "\n").encode()
    ns["sys"].stdin = FakeIn(raw)
    err = io.StringIO()
    with contextlib.redirect_stderr(err):
        try:
            ns["restore_mode"]()
        except SystemExit as exc:
            return calls, exc.code, err.getvalue(), state["early"]
    return calls, 0, err.getvalue(), state["early"]

left = "Next boot was changed by something else, so it was left as is."
restored, code, err, early = run_restore(
    ["--restore", "0000", "0008"], ident_b,
    [usb_listing("0000", both), usb_listing("0008", both)],
)
if code != 0 or early or restored != [[efi, "--bootnext", "0008"]]:
    sys.exit("a matching selection was not restored (%s %s %s)" % (code, err, restored))
same, code, err, early = run_restore(
    ["--restore", "0000", "0008"], ident_b, [usb_listing("0008", both)],
)
if code != 0 or early or same:
    sys.exit("BootNext was written when it was already the previous value (%s)" % same)
third, code, err, early = run_restore(
    ["--restore", "0000", "0008"], ident_b, [usb_listing("0009", both)],
)
if code == 0 or early or third or left not in err:
    sys.exit("a third BootNext value was not left alone (%s %s %s)" % (code, err, third))
mismatch, code, err, early = run_restore(
    ["--restore", "0000", "0008"], ident_b, [usb_listing("0000", both)], stored=False,
)
if code == 0 or early or mismatch or left not in err:
    sys.exit("a different load option was restored (%s %s %s)" % (code, err, mismatch))
cleared, code, err, early = run_restore(
    ["--restore", "0000", "-"], ident_b,
    [usb_listing("0000", ["0000"]), usb_listing(None, ["0000"])],
)
if code != 0 or early or cleared != [[efi, "--delete-bootnext"]]:
    sys.exit("an owned clear did not run (%s %s)" % (code, cleared))
other_clear, code, err, early = run_restore(
    ["--restore", "0000", "-"], ident_b, [usb_listing("0009", ["0000"])],
)
if code == 0 or early or other_clear or left not in err:
    sys.exit("a clear changed someone else's BootNext (%s %s)" % (code, other_clear))
dropped, code, err, early = run_restore(
    ["--restore", "0000", "0008", "0000"], ident_b,
    [
        usb_listing("0000", both),
        usb_listing("0008", both),
        usb_listing("0008", both),
        usb_listing("0008", ["0008"]),
    ],
    recorded=("0000",),
)
if code != 0 or early or dropped != [
    [efi, "--bootnext", "0008"],
    [efi, "--bootnum", "0000", "--delete-bootnum"],
]:
    sys.exit("a created entry was not removed (%s %s)" % (code, dropped))
skip_id, code, err, early = run_restore(
    ["--restore", "0000", "0008", "0000"], ident_b,
    [usb_listing("0000", both)], stored=False,
)
if code == 0 or early or skip_id or left not in err:
    sys.exit("a created entry was removed after its identity changed (%s %s)" % (code, skip_id))
named_it, code, err, early = run_restore(
    ["--restore", "0000", "0008", "0000"], ident_b,
    [
        usb_listing("0000", both),
        usb_listing("0008", both),
        usb_listing("0000", both),
    ],
)
if code == 0 or early or any("--delete-bootnum" in call for call in named_it):
    sys.exit("a created entry was removed while BootNext named it (%s)" % named_it)
if not named_it or named_it[0][1:] != ["--bootnext", "0008"]:
    sys.exit("BootNext was not put back before the created entry was kept (%s)" % named_it)
order_skip, code, err, early = run_restore(
    ["--restore", "0000", "0008", "0000"], ident_b,
    [
        usb_listing("0000", both),
        usb_listing("0008", both, "0005,0000"),
    ],
)
if code == 0 or early or "boot order changed" not in err or any("--delete-bootnum" in call for call in order_skip):
    sys.exit("a created entry was removed after the order changed (%s %s)" % (err, order_skip))
bad, code, err, early = run_restore(
    ["--restore", "0000", "0008"], b"not-an-identity\n", [usb_listing("0000", both)],
)
if code == 0 or early or bad or "could not be restored" not in err:
    sys.exit("a bad identity line wrote firmware (%s %s %s)" % (code, err, bad))
guid = "01234567-89ab-cdef-0123-456789abcdef"
if ns["partition_prefix"]("1", "12345678-01") != "HD(1,MBR,0x12345678,":
    sys.exit("the MBR partition prefix changed")
if ns["partition_prefix"]("1", "12345678-02") is not None:
    sys.exit("an MBR part number was ignored")
part_text = (
    "BootNext: 0000\nBootOrder: 0005\n"
    "Boot0000* Reboot into USB\tHD(1,GPT,%s,0x800,0x1000)/\\EFI\\BOOT\\BOOTX64.EFI\n"
) % guid
if not ns["listing_matches_partition"](part_text, "0000", "1", guid, "BOOTX64.EFI"):
    sys.exit("a GPT partition was not the stored identity")
if ns["listing_matches_partition"](part_text, "0000", "2", guid, "BOOTX64.EFI"):
    sys.exit("a different partition matched")
label = "Windows Boot Manager"
path = "HD(1)/\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI"
entry_text = "BootNext: 0001\nBootOrder: 0001\nBoot0001* %s\t%s\n" % (label, path)
if not ns["identity_ok"](entry_text, "0001", ("e", label, path, "0001")):
    sys.exit("a firmware entry identity did not match")
if ns["identity_ok"](entry_text, "0001", ("e", "Other", path, "0001")):
    sys.exit("a renamed firmware entry still matched")

wrapper = open(os.path.join(os.path.dirname(helper_path), "target-boot"), encoding="utf-8").read()
chunk = wrapper.split('priv_exec "$ARM_USB" "$id"', 1)[1].split("keep_auth_failure", 1)[0]
if " -eq 3 " not in chunk or "restore_" in chunk or "leave_unarmed" not in chunk:
    sys.exit("a cleanup failure after the helper returns rolls BootNext back")
part_chunk = wrapper.split('priv_exec "$ARM_USB" --create-part', 1)[1].split("keep_auth_failure", 1)[0]
if "leave_unarmed" not in part_chunk or "restore_" in part_chunk:
    sys.exit("a failed partitioned create restores next boot by number")
PY
if grep -n -E -- '--bootorder|bootctl|set-default|(^|[^[:alnum:]_-])--create([^[:alnum:]_-]|$)|--append|--import|--export|--attributes' "$root/bin/arm-usb"; then
  echo "the USB helper has a forbidden firmware operation" >&2
  exit 1
fi

# Rename builds one line editor, and only while that row is being renamed.
grep -q 'active: root.opened && row.renaming' "$root/Panel.qml"
grep -q 'PlainLine {' "$root/Panel.qml"
grep -q 'maximumLength: 80' "$root/Panel.qml"
# ScrollBar is not in scope unless Controls is imported. The alias keeps
# qs.Ui.Button as Button. A bare ScrollBar { fails the panel on Edge.
grep -q 'import QtQuick.Controls as Controls' "$root/Panel.qml"
grep -q 'Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }' "$root/Panel.qml"
if grep -nE '(^|[^[:alnum:]_.])ScrollBar[[:space:]]*\{' "$root/Panel.qml"; then
  echo "unqualified ScrollBar remains" >&2
  exit 1
fi
# Qt 6.12 defines Color, so the theme palette has to be Commons.Color.
grep -q 'import qs.Commons as Commons' "$root/Panel.qml"
grep -q 'import qs.Commons as Commons' "$root/PlainLine.qml"
grep -q 'import qs.Commons as Commons' "$root/LogoGlyph.qml"
if grep -nE '(^|[^[:alnum:]_.$])Color\.(foreground|accent|urgent|background|selection|muted)' \
  "$root/Panel.qml" "$root/PlainLine.qml" "$root/LogoGlyph.qml"; then
  echo "unqualified theme Color remains" >&2
  exit 1
fi
node "$root/test/plain-edit.test.js"
helper="$root/bin/read-$(printf '%s%s' clip board)"
if [[ -e $helper ]]; then
  echo "rename still ships a read helper" >&2
  exit 1
fi
deny=$(printf '%s%s|%s%s|%s%s|%s%s|%s%s|%s%s' \
  Text Field Text Area Text Input Text Edit Clip board pa ste)
if grep -RInE "$deny" "$root" \
  --include='*.qml' --include='*.js' --include='*.md' --include='*.json' --include='*.sh' \
  --exclude-dir='.git'; then
  echo "native line editor wording remains" >&2
  exit 1
fi

grep -q 'LogoGlyph {' "$root/Panel.qml"
grep -q 'bootAnim.restart' "$root/Panel.qml"
grep -q 'rotation: root.arrowTurn' "$root/Panel.qml"
grep -q 'A56 56 0 1 1 128 72' "$root/LogoGlyph.qml"
grep -q 'component OmarchyMark' "$root/Panel.qml"
if grep -n -E 'logo\.svg|Wordmark|ColorOverlay|component RestartArrow' "$root/Panel.qml" "$root/LogoGlyph.qml"; then
  echo "omarchy artwork is still in the panel" >&2
  exit 1
fi
grep -q 'rotation: -28' "$root/Panel.qml"
grep -q 'component BracketButton' "$root/Panel.qml"
grep -q 'Call it Omarchy' "$root/Panel.qml"

# A captured list is not a terminal, so it must not rewrite shell config.
offer_home=$(mktemp -d)
mkdir -p -- "$offer_home/omarchy"
cat >"$offer_home/omarchy/shell.json" <<'EOF'
{
  "version": 1,
  "bar": {
    "layout": {
      "left": [],
      "center": [],
      "right": [{ "id": "io.github.07dcolem.target-boot" }]
    }
  }
}
EOF
cp -- "$offer_home/omarchy/shell.json" /tmp/reboot-into-shell-before.json
XDG_CONFIG_HOME="$offer_home" "$cli" list --fixture "$fix" >/tmp/reboot-into-list.json
cmp -s "$offer_home/omarchy/shell.json" /tmp/reboot-into-shell-before.json
jq -e '.ok == true and .bootCurrent == "0005"' /tmp/reboot-into-list.json >/dev/null

python3 - "$cli" "$fix" "$offer_home" "$root/test/fixtures/systemd-boot.txt" <<'PY'
import json, os, pty, select, subprocess, sys, time
from pathlib import Path

cli, fix, home, systemd = sys.argv[1:]
shell = Path(home) / "omarchy" / "shell.json"
original = shell.read_text()

def run(answer, listing, timeout=4):
    env = os.environ.copy()
    env["XDG_CONFIG_HOME"] = home
    master, slave = pty.openpty()
    proc = subprocess.Popen(
        [cli, "list", "--fixture", listing],
        stdin=slave, stdout=slave, stderr=slave, env=env,
    )
    os.close(slave)
    buf = b""
    sent = answer is None
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        ready, _, _ = select.select([master], [], [], 0.2)
        if ready:
            try:
                chunk = os.read(master, 4096)
            except OSError:
                break
            if not chunk:
                break
            buf += chunk
            if not sent and b"Call it Omarchy" in buf:
                os.write(master, answer)
                sent = True
        elif proc.poll() is not None:
            break
    if proc.poll() is None:
        proc.kill()
        proc.wait(timeout=1)
    else:
        proc.wait(timeout=1)
    os.close(master)
    return proc.returncode, buf.decode("utf-8", "replace")

code, text = run(None, systemd)
assert code == 0, text
assert "Call it Omarchy" not in text
assert shell.read_text() == original

code, text = run(b"n\n", fix)
assert code == 0, text
assert "Call it Omarchy" in text
assert '"ok":true' in text
row = json.loads(shell.read_text())["bar"]["layout"]["right"][0]
assert row["offerSeen"] is True
assert "0005" not in row.get("names", {})

code, text = run(None, fix)
assert code == 0, text
assert "Call it Omarchy" not in text

shell.write_text(original)
code, text = run(b"y\n", fix)
assert code == 0, text
row = json.loads(shell.read_text())["bar"]["layout"]["right"][0]
assert row["offerSeen"] is True
assert row["names"]["0005"] == "Omarchy"
print("offer pty ok")
PY
rm -rf -- "$offer_home"
rm -f -- /tmp/reboot-into-list.json /tmp/reboot-into-shell-before.json

# A failed listing does not rewrite saved names. The read exits before the
# offer prompt, and a failure is not a reason to drop names.
names_home=$(mktemp -d)
mkdir -p -- "$names_home/omarchy"
cat >"$names_home/omarchy/shell.json" <<'EOF'
{
  "version": 1,
  "bar": {
    "layout": {
      "left": [],
      "center": [],
      "right": [{
        "id": "io.github.07dcolem.target-boot",
        "names": { "0005": "Keep me", "0009": "Gone" },
        "hidden": ["0007", "0009"],
        "offerSeen": true,
        "showInactive": false
      }]
    }
  }
}
EOF
cp -- "$names_home/omarchy/shell.json" "$names_home/before.json"
bad_listing=$(mktemp)
printf 'not a firmware listing\n' >"$bad_listing"
set +e
XDG_CONFIG_HOME="$names_home" "$cli" list --fixture "$bad_listing" >/dev/null
bad_status=$?
XDG_CONFIG_HOME="$names_home" "$cli" list --fixture "$names_home/missing.txt" >/dev/null
miss_status=$?
set -e
[[ $bad_status -ne 0 && $miss_status -ne 0 ]]
cmp -s "$names_home/omarchy/shell.json" "$names_home/before.json"
rm -rf -- "$names_home"
rm -f -- "$bad_listing"

# The panel owns the deadlines. FailedToStart never emits exited, so the
# stop decision has to treat "not started" as its own path. Destruction
# only signals the wrapper, so the script leads its group and ties children.
grep -q 'readonly property int listDeadlineMs: Model.listDeadlineMs()' "$root/Panel.qml"
grep -q 'readonly property int actionDeadlineMs: Model.actionDeadlineMs()' "$root/Panel.qml"
grep -q 'interval: root.listDeadlineMs' "$root/Panel.qml"
grep -q 'interval: root.actionDeadlineMs' "$root/Panel.qml"
grep -q 'onRunningChanged: root.noteStop("list")' "$root/Panel.qml"
grep -q 'onRunningChanged: root.noteStop("action")' "$root/Panel.qml"
grep -q 'onRunningChanged: root.noteStop("clear")' "$root/Panel.qml"
grep -q 'The reboot helper did not start' "$root/Panel.qml"
grep -q 'Next boot timed out' "$root/Panel.qml"
grep -q 'Reading the boot menu timed out' "$root/Panel.qml"
grep -q 'Clearing next boot timed out' "$root/Panel.qml"
grep -q 'os.setpgid(0, 0)' "$cli"
grep -q 'tie_to_parent "$@"' "$cli"
grep -q -F 'kill -TERM -- -$$' "$cli"
grep -q -F 'kill -KILL -- -$$' "$cli"
grep -q '/usr/local/libexec/io.github.07dcolem.target-boot/supervise' "$cli"
grep -q 'require_supervise' "$cli"
grep -q 'capture "$PKEXEC" "$SUPERVISE"' "$cli"
grep -q 'capture "$SUDO" -n -- "$SUPERVISE"' "$cli"
grep -q 'capture "$SUPERVISE" "$bin"' "$cli"
grep -q 'os.pidfd_open' "$root/bin/supervise"
grep -q 'io.github.07dcolem.target-boot.supervise' "$root/polkit/io.github.07dcolem.target-boot.policy"
if grep -n -E 'capture "\$PKEXEC" "\$bin"|capture "\$SUDO" -n -- "\$bin"|capture "\$bin"' "$cli"; then
  echo "a privileged program is started without the supervisor" >&2
  exit 1
fi
if grep -n -E 'pkexec.*python3|PKEXEC.*-c' "$cli" "$root/bin/supervise"; then
  echo "pkexec would run an interpreter from the plugin" >&2
  exit 1
fi
grep -q 'preexec_fn=tie_parent' "$root/bin/arm-usb"
grep -q 'signal.signal(signal.SIGTERM, _stop_live)' "$root/bin/arm-usb"
if grep -n 'No startup deadline' "$root/Panel.qml"; then
  echo "a privileged action still has no deadline" >&2
  exit 1
fi
# Timer and process ids are document ids. root.listDeadline is undefined and
# the exit handler then drops the firmware list.
if grep -n -E 'root\.(list|action|clear)(Deadline|Proc|Kill)\b' "$root/Panel.qml"; then
  echo "a process id is read as a property of the panel" >&2
  exit 1
fi

# Fork clears the parent-death signal. The child has to set it, or a
# SIGKILL of the leader leaves the grandchild running.
python3 -I -S - "$root/bin/arm-usb" <<'PY'
import os, signal, subprocess, sys, time
path = sys.argv[1]
ns = {"__name__": "arm_usb", "__file__": path}
with open(path, "r", encoding="utf-8") as handle:
    exec(compile(handle.read(), path, "exec"), ns)
tie = ns["tie_parent"]
read_end, write_end = os.pipe()
middle = os.fork()
if middle == 0:
    os.close(read_end)
    child = os.fork()
    if child == 0:
        os.close(write_end)
        tie()
        os.execv("/usr/bin/sleep", ["sleep", "30"])
    os.write(write_end, b"%d\n" % child)
    os.close(write_end)
    time.sleep(30)
    os._exit(0)
os.close(write_end)
child = int(os.read(read_end, 32).split()[0])
os.close(read_end)
time.sleep(0.1)
try:
    os.kill(child, 0)
except ProcessLookupError:
    sys.exit("the tied child exited before its parent")
os.kill(middle, signal.SIGKILL)
os.waitpid(middle, 0)
deadline = time.monotonic() + 2
while time.monotonic() < deadline:
    try:
        os.kill(child, 0)
    except ProcessLookupError:
        break
    time.sleep(0.05)
else:
    os.kill(child, signal.SIGKILL)
    sys.exit("a tied child survived its parent")
print("tied child ok")
PY

# The supervisor is what stays root. Killing the leader has to kill its
# worker. One case is the parent dying. The other keeps the parent alive and
# only marks the watched process dead, so the pidfd path has to do the kill.
python3 -I -S - "$root/bin/supervise" <<'PY'
import os, signal, subprocess, sys, time
supervise = sys.argv[1]
ns = {"__name__": "supervise", "__file__": supervise}
with open(supervise, "r", encoding="utf-8") as handle:
    exec(compile(handle.read(), supervise, "exec"), ns)

def run(args):
    done = subprocess.run([supervise, *args], capture_output=True)
    if done.returncode == 0:
        sys.exit("supervise accepted %s" % args)

run(["/usr/bin/true"])
run(["1"])
run([])

efi = "/usr/bin/efibootmgr"
arm = "/usr/local/libexec/io.github.07dcolem.target-boot/arm-usb"
shape = ns["operation_shape"]
if shape(efi, ["--bootnext", "0001"]) != "bootnext":
    sys.exit("bootnext was refused")
if shape(efi, ["--delete-bootnext"]) != "clear":
    sys.exit("clearing next boot was refused")
if shape(efi, ["--bootnext", "0001", "--bootorder", "0001"]) is not None:
    sys.exit("boot order was accepted")
if shape(efi, ["--bootorder", "0001"]) is not None:
    sys.exit("boot order was accepted")
if shape(efi, ["--create", "--bootnum", "0008"]) is not None:
    sys.exit("a permanent create was accepted")
if shape(efi, ["--delete-bootnum", "0001"]) is not None:
    sys.exit("an unordered delete was accepted")
if shape(efi, ["--bootnum", "0008", "--delete-bootnum"]) is not None:
    sys.exit("the supervisor still accepts a label delete")
create = [
    "--create-only", "--bootnum", "0008", "--disk", "/dev/sda", "--part", "1",
    "--label", "Reboot into USB", "--loader", "\\EFI\\BOOT\\BOOTX64.EFI",
    "--bootnext", "0008",
]
if shape(efi, create) is not None:
    sys.exit("the supervisor still accepts efibootmgr create-only")
if shape(efi, create[:-2] + ["--bootnext", "0001"]) is not None:
    sys.exit("a create for a different next boot was accepted")
moved = create[:]
moved[4] = "/dev/nvme0n1p1"
if shape(efi, moved) is not None:
    sys.exit("a partition path was accepted as a disk")
moved = create[:]
moved[8] = "Windows"
if shape(efi, moved) is not None:
    sys.exit("another label was accepted")
moved = create[:]
moved[10] = "\\EFI\\evil.efi"
if shape(efi, moved) is not None:
    sys.exit("another loader was accepted")
loader = "\\EFI\\BOOT\\BOOTX64.EFI"
part = ["--create-part", "0008", "/dev/sda", "1", loader]
if shape(arm, part) != "create-part":
    sys.exit("partitioned create was refused")
if shape(arm, ["--create-part", "0008", "/dev/nvme0n1", "12", loader]) != "create-part":
    sys.exit("an nvme partitioned create was refused")
for bad_part in (
    ["--create-part", "0008", "/dev/sda", "1", loader, "--bootnext", "0008"],
    ["--create-part", "0008", "/dev/sda", "1"],
    ["1", "--create-part", "0008", "/dev/sda", loader],
    ["--create-part", "000g", "/dev/sda", "1", loader],
    ["--create-part", "0008", "/dev/sda1", "1", loader],
    ["--create-part", "0008", "/dev/nvme0n1p1", "1", loader],
    ["--create-part", "0008", "/dev/sda", "0", loader],
    ["--create-part", "0008", "/dev/sda", "1", "\\EFI\\evil.efi"],
    ["--create-part", "0008", "/dev/sda", "1", "Windows"],
):
    if shape(arm, bad_part) is not None:
        sys.exit("partitioned create accepted %s" % bad_part)
if shape(arm, ["--drop-recorded", "0008", "0005,0001,0006"]) != "drop-recorded":
    sys.exit("a recorded delete was refused")
if shape(arm, ["--drop-recorded", "0008", "-"]) != "drop-recorded":
    sys.exit("a recorded delete with an empty order was refused")
for bad_drop in (
    ["--drop-recorded", "0008", "0005", "0001"],
    ["--drop-recorded", "0008"],
    ["0008", "--drop-recorded", "-"],
    ["--drop-recorded", "000g", "-"],
    ["--drop-recorded", "0008", "0005,000g"],
    ["--drop-recorded", "0008", "0005,0001 "],
    ["--drop-recorded", "0008", ""],
    ["--drop-recorded", "0008", "0005", "-"],
):
    if shape(arm, bad_drop) is not None:
        sys.exit("recorded delete accepted %s" % bad_drop)
if shape(arm, ["0008", "0000"]) != "arm":
    sys.exit("the USB helper ids were refused")
if shape(arm, ["--check"]) is not None or shape(arm, ["0008", "0008"]) is not None:
    sys.exit("the USB helper accepted a non-id")
if shape(arm, ["--restore", "0000", "0008"]) != "restore":
    sys.exit("restore was refused")
if shape(arm, ["--restore", "0000", "-"]) != "restore":
    sys.exit("restore with an unset previous was refused")
if shape(arm, ["--restore", "0000", "0008", "0001"]) != "restore":
    sys.exit("restore with a created id was refused")
if shape(arm, ["--restore", "0000", "0000"]) != "restore":
    sys.exit("restore to the same id was refused")
for bad_restore in (
    ["--restore", "0000", "0008", "0001", "0002"],
    ["0000", "--restore", "0008"],
    ["--restore", "000g", "-"],
    ["--restore", "-", "0008"],
    ["--restore", "00", "-"],
    ["--restore", "0000", "0008", "00"],
    ["--restore", "0000"],
    ["--restore"],
):
    if shape(arm, bad_restore) is not None:
        sys.exit("restore accepted %s" % bad_restore)
listing = "\n".join([
    "BootOrder: 0005,0001,0006",
    "Boot0001* Windows Boot Manager\tHD(1)/\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI",
    "Boot0008* Reboot into USB\tHD(1)/\\EFI\\BOOT\\BOOTX64.EFI",
    "Boot0009* Reboot into USB\tHD(1)/\\EFI\\BOOT\\BOOTX64.EFI",
])
# 0009 is added to the order below.
ordered = listing.replace("BootOrder: 0005,0001,0006", "BootOrder: 0005,0009")
if not ns["temporary_usb"](listing, "0008"):
    sys.exit("the temporary USB entry was refused")
if ns["temporary_usb"](listing, "0001") or ns["temporary_usb"](ordered, "0009"):
    sys.exit("a saved entry was treated as temporary")
usb = '{"blockdevices":[{"path":"/dev/sda","tran":"usb","rm":true,"type":"disk"}]}'
internal = '{"blockdevices":[{"path":"/dev/nvme0n1","tran":"nvme","rm":false,"type":"disk"}]}'
if not ns["removable_usb_report"](usb, "/dev/sda"):
    sys.exit("a removable USB disk was refused")
if ns["removable_usb_report"](internal, "/dev/nvme0n1"):
    sys.exit("an internal disk was accepted")
if ns["accepted"](efi, ["--bootorder", "0001"]):
    sys.exit("boot order passed the supervisor")
armed_listing = "\n".join([
    "BootNext: 0008",
    "BootOrder: 0005,0001,0006",
    "Boot0008* Reboot into USB\tHD(1)/\\EFI\\BOOT\\BOOTX64.EFI",
])
if not ns["armed_delete_blocked"](armed_listing, "0008"):
    sys.exit("BootNext did not block deletion of the armed entry")
if ns["armed_delete_blocked"](armed_listing.replace("BootNext: 0008\n", ""), "0008"):
    sys.exit("an unset BootNext blocked deletion")
if ns["armed_delete_blocked"]("BootNext: next\n" + armed_listing, "0008") is not True:
    sys.exit("a malformed BootNext line was trusted")
ns["read_checked"] = lambda argv, limit: armed_listing.encode()
if ns["accepted"](efi, ["--bootnum", "0008", "--delete-bootnum"]):
    sys.exit("the supervisor accepted deletion of the armed USB entry")
ns["read_checked"] = lambda argv, limit: armed_listing.replace("BootNext: 0008", "BootNext: 0001").encode()
if ns["accepted"](efi, ["--bootnum", "0008", "--delete-bootnum"]):
    sys.exit("the supervisor accepted a delete from a label alone")
ns["read_checked"] = lambda argv, limit: listing.encode()
if not ns["accepted"](efi, ["--bootnext", "0001"]):
    sys.exit("a listed boot id was refused")
if ns["accepted"](efi, ["--bootnext", "0002"]):
    sys.exit("a missing boot id was accepted")
ns["read_checked"] = lambda argv, limit: None
if ns["accepted"](efi, ["--bootnext", "0001"]):
    sys.exit("an unreadable listing set next boot")

def boom_read(argv, limit):
    raise SystemExit("restore read firmware in the supervisor")

ns["read_checked"] = boom_read
if not ns["accepted"](arm, ["--restore", "0000", "-"]):
    sys.exit("restore was refused")
if not ns["accepted"](arm, ["--restore", "0000", "0008", "0001"]):
    sys.exit("restore with a created id was refused")
if not ns["accepted"](arm, ["--create-part", "0008", "/dev/sda", "1", "\\EFI\\BOOT\\BOOTX64.EFI"]):
    sys.exit("partitioned create was refused without a firmware read")
if not ns["accepted"](arm, ["--drop-recorded", "0008", "0005,0001"]):
    sys.exit("a recorded delete was refused without a firmware read")

script = os.path.join(os.path.dirname(supervise), "target-boot")
live = open(script, encoding="utf-8").read().split("arm_usb() {", 1)[1].split("\nsanitize_environment", 1)[0]
live = live.split("usb_still_present", 1)[1]
marks = [live.find(token) for token in (
    "efi_exec --bootnext",
    'priv_exec "$ARM_USB" --create-part',
    'priv_exec "$ARM_USB"',
    "delete_stale_owned",
)]
if any(mark < 0 for mark in marks) or marks[-1] < max(marks[:-1]):
    sys.exit("a previous USB entry is removed before the new next boot is selected")
checked = live.find("next=$(boot_next_value)")
wwid = live.find('wwid_is_drive "$id"')
partition = live.find("entry_matches_partition")
deleted = live.find("delete_stale_owned")
if min(checked, wwid, partition, deleted) < 0 or not (checked < wwid < deleted and checked < partition < deleted):
    sys.exit("next boot is accepted before the entry is checked against the selected drive")
arm_body = open(script, encoding="utf-8").read().split("arm_usb() {", 1)[1].split("\nsanitize_environment", 1)[0]
named = arm_body.find("partition_hd_prefix")
created = arm_body.find('priv_exec "$ARM_USB" --create-part')
if named < 0 or created < 0 or named > created:
    sys.exit("a partitioned USB entry is created before its partition is identified")
lock_path = os.path.join(os.environ.get("TMPDIR", "/tmp"), "target-boot-supervise-lock-%d" % os.getpid())
held = ns["acquire_firmware_lock"](lock_path, 0)
try:
    try:
        ns["acquire_firmware_lock"](lock_path, 0)
    except SystemExit as exc:
        if exc.code != 127:
            sys.exit("lock contention exited %s" % exc.code)
    else:
        sys.exit("a second supervisor took the firmware lock")
finally:
    os.close(held)
    os.unlink(lock_path)
main = open(supervise, encoding="utf-8").read().split("def main():", 1)[1]
if main.find("path != ARM") < 0 or main.find("acquire_firmware_lock") > main.find("accepted("):
    sys.exit("the supervisor reads firmware before it holds the next-boot lock")

def refuse(args):
    done = subprocess.run([supervise, *args], capture_output=True, text=True)
    if done.returncode == 0 or "refused that operation" not in done.stderr:
        sys.exit("supervise accepted %s (%s)" % (args, done.stderr.strip()))

refuse([efi, "--bootorder", "0001,0005"])
refuse([efi, "--bootnext", "0001", "--bootorder", "0001"])
refuse([efi, "--create", "--disk", "/dev/sda", "--part", "1",
        "--loader", "\\EFI\\BOOT\\BOOTX64.EFI", "--label", "Reboot into USB"])
refuse([efi, "--delete-bootnum", "0001"])
refuse([efi, "--bootnum", "0008", "--delete-bootnum"])
refuse([efi, "--create-only", "--bootnum", "0008", "--disk", "/dev/sda", "--part", "1",
        "--label", "Reboot into USB", "--loader", "\\EFI\\BOOT\\BOOTX64.EFI",
        "--bootnext", "0008"])
refuse([arm, "--drop-recorded", "0008"])
refuse([arm, "--drop-recorded", "0008", "0005", "0001"])
refuse([arm, "--create-part", "0008", "/dev/sda", "1"])
refuse([arm, "--create-part", "0008", "/dev/sda1", "1", "\\EFI\\BOOT\\BOOTX64.EFI"])
refuse([arm, "--restore", "0000", "0008", "0001", "0002"])
refuse([arm, "0008", "--delete-bootnum"])

def children(pid):
    done = subprocess.run(["ps", "-o", "pid=", "--ppid", str(pid)],
                          capture_output=True, text=True)
    return [int(item) for item in done.stdout.split()]

def wait_sleep(pid):
    deadline = time.monotonic() + 2
    while time.monotonic() < deadline:
        for child in children(pid):
            try:
                comm = open("/proc/%d/comm" % child, "r", encoding="ascii").read()
            except OSError:
                continue
            if comm.strip() == "sleep":
                return child
        time.sleep(0.05)
    sys.exit("the worker did not start")

def wait_dead(pid):
    deadline = time.monotonic() + 2
    while time.monotonic() < deadline:
        try:
            raw = open("/proc/%d/stat" % pid, "rb").read()
        except OSError:
            return
        state = raw.split(b")", 1)[-1].split()[0]
        if state in (b"Z", b"X"):
            return
        time.sleep(0.05)
    try:
        os.kill(pid, signal.SIGKILL)
    except ProcessLookupError:
        return
    sys.exit("a worker survived the leader")

def cleanup(pids):
    for pid in pids:
        if not pid:
            continue
        try:
            os.kill(pid, signal.SIGKILL)
        except ProcessLookupError:
            pass

# Parent of the supervisor is the leader. Its death has to kill sleep.
info_r, info_w = os.pipe()
token_r, token_w = os.pipe()
os.write(token_w, b"load-option")
os.close(token_w)
leader = os.fork()
if leader == 0:
    os.close(info_r)
    os.setsid()
    os.dup2(token_r, 0)
    os.close(token_r)
    worker = os.fork()
    if worker == 0:
        os.close(info_w)
        os.execv(supervise, [supervise, "/usr/bin/sleep", "30"])
    os.write(info_w, b"%d\n" % worker)
    os.close(info_w)
    os.waitpid(worker, 0)
    os._exit(0)
os.close(info_w)
os.close(token_r)
sup = int(os.read(info_r, 32).split()[0])
os.close(info_r)
worker = None
try:
    worker = wait_sleep(sup)
    fdinfo = open("/proc/%d/fdinfo/0" % sup, "r", encoding="ascii")
    try:
        text = fdinfo.read()
    finally:
        fdinfo.close()
    if "pos:\t0" not in text:
        sys.exit("the supervisor read standard input")
    os.kill(leader, signal.SIGKILL)
    wait_dead(worker)
    wait_dead(sup)
finally:
    cleanup((worker, sup, leader))
    try:
        os.waitpid(leader, 0)
    except ChildProcessError:
        pass

# The parent stays alive. Only the pidfd of a different process trips the kill.
ready_r, ready_w = os.pipe()
leader = os.fork()
if leader == 0:
    os.close(ready_r)
    os.close(ready_w)
    time.sleep(30)
    os._exit(0)
watcher = os.fork()
if watcher == 0:
    os.close(ready_r)
    sleep_pid = os.fork()
    if sleep_pid == 0:
        os.close(ready_w)
        os.execv("/usr/bin/sleep", ["sleep", "30"])
    pidfd = os.pidfd_open(leader)
    os.write(ready_w, b"1")
    os.close(ready_w)
    ns["watch"](pidfd, sleep_pid)
os.close(ready_w)
if os.read(ready_r, 1) != b"1":
    sys.exit("the pidfd watch did not start")
os.close(ready_r)
worker = None
try:
    worker = wait_sleep(watcher)
    os.kill(leader, signal.SIGKILL)
    wait_dead(worker)
    wait_dead(watcher)
finally:
    cleanup((worker, watcher, leader))
    for pid in (watcher, leader):
        try:
            os.waitpid(pid, 0)
        except ChildProcessError:
            pass
print("supervise ok")
PY

# The lead lasts for the whole run. Sample until it exits and require the
# process group id to match the pid at least once.
"$cli" list --fixture "$fix" >/dev/null &
leader=$!
leader_seen=0
while kill -0 "$leader" 2>/dev/null; do
  leader_pgid=$(ps -o pgid= -p "$leader" 2>/dev/null || true)
  leader_pgid=${leader_pgid//[[:space:]]/}
  if [[ $leader_pgid == "$leader" ]]; then
    leader_seen=1
    break
  fi
done
wait "$leader"
if [[ $leader_seen != 1 ]]; then
  echo "the helper did not lead its process group" >&2
  exit 1
fi

# Creation records. No firmware and no /var/lib: every store is a temp directory.
python3 -I -S - "$root/bin/arm-usb" <<'PY'
import os, stat, subprocess, sys, tempfile, io, contextlib
path = sys.argv[1]
ns = {"__name__": "arm_usb", "__file__": path}
with open(path, "r", encoding="utf-8") as handle:
    source = handle.read()
exec(compile(source, path, "exec"), ns)

def fn_body(name):
    part = source.split("def %s(" % name, 1)[1]
    nxt = part.find("\ndef ")
    return part[:nxt] if nxt >= 0 else part

for name in ("write_mode", "create_part_mode", "drop_recorded_mode"):
    body = fn_body(name)
    lock = body.find("acquire_firmware_lock")
    listing = body.find("read_listing")
    store = body.find("read_store")
    if min(lock, listing, store) < 0 or not (lock < listing and lock < store):
        sys.exit("%s reads firmware or the record before the lock" % name)
restore = fn_body("restore_mode")
lock = restore.find("acquire_firmware_lock")
if lock < 0 or lock > restore.find("run_locked_restore"):
    sys.exit("restore reads before the lock")
if "read_store" in restore[:lock] or "read_listing" in restore[:lock]:
    sys.exit("restore reads the record before the lock")
locked = fn_body("run_locked_restore")
if locked.find("read_store") < 0 or locked.find("read_listing") < 0:
    sys.exit("restore does not read the record under the lock")
writer = fn_body("_write_record_fd")
if "O_EXCL" not in writer or "os.rename" not in writer or "O_NOFOLLOW" not in writer:
    sys.exit("the creation record is not published by temp and rename")

BLOB = b"\x11" * 16
GUID = ns["GUID"]
ATTR = ns["ATTR"]
efi = ns["EFI"]

def fresh():
    record = tempfile.mkdtemp()
    os.chmod(record, 0o700)
    efivars = tempfile.mkdtemp()
    ns["RECORD_DIRECTORY"] = record
    ns["EFIVAR_DIRECTORY"] = efivars
    return record, efivars

def plant_var(efivars, boot_id, body):
    name = "Boot%s-%s" % (boot_id, GUID)
    with open(os.path.join(efivars, name), "wb") as handle:
        handle.write(ATTR + body)

def row(boot_id, body):
    return {"bytes": body.hex(), "nonce": "ab" * 16, "created": 1700000000}

def listing(boot_next, ids, order="0005,0001,0006"):
    lines = ["BootOrder: " + order]
    if boot_next is not None:
        lines.insert(0, "BootNext: " + boot_next)
    for item in ids:
        lines.append("Boot%s* Reboot into USB\tHD(1)/\\EFI\\BOOT\\BOOTX64.EFI" % item)
    return "\n".join(lines) + "\n"

def mode_of(path):
    return stat.S_IMODE(os.lstat(path).st_mode)

def no_temps(record):
    names = os.listdir(record)
    if any(name.startswith(".c.") and name.endswith(".tmp") for name in names):
        sys.exit("a record temp was left behind: %s" % names)

def run_mode(fn, argv, reads, efivars_body=None):
    pending = list(reads)
    calls = []
    wrote = {"n": 0}

    def fake_read():
        if not pending:
            ns["die"]("Could not read the EFI boot entries")
        return pending.pop(0)

    def fake_run(args):
        calls.append(list(args))
        return ns["Done"](0, b"", b"")

    ns["read_listing"] = fake_read
    ns["run"] = fake_run
    ns["assert_installed"] = lambda: None
    ns["require_root"] = lambda: None
    ns["acquire_firmware_lock"] = lambda *args, **kwargs: 4
    ns["removable_disk"] = lambda disk: True
    ns["stored_matches"] = lambda *args, **kwargs: True
    ns["read_stdin_option"] = lambda: BLOB
    ns["sys"].argv = ["arm-usb", *argv]
    if efivars_body is not None:
        def fake_write(boot_id, blob):
            wrote["n"] += 1
            plant_var(ns["EFIVAR_DIRECTORY"], boot_id, efivars_body)
            return True
        ns["write_option"] = fake_write
    err = io.StringIO()
    with contextlib.redirect_stderr(err):
        try:
            fn()
        except SystemExit as exc:
            return calls, exc.code, err.getvalue(), wrote["n"]
    return calls, 0, err.getvalue(), wrote["n"]

record, efivars = fresh()
plant_var(efivars, "0001", BLOB)
item = ns["remember_created"]("0001", BLOB, record, efivars)
if item["bytes"] != BLOB.hex() or len(item["nonce"]) != 32 or type(item["created"]) is not int:
    sys.exit("a new record did not keep the bytes it compared: %s" % item)
if mode_of(record) != 0o700 or mode_of(os.path.join(record, "created.json")) != 0o600:
    sys.exit("the record directory or file mode is wrong")
no_temps(record)
kept = record
record, efivars = fresh()
plant_var(efivars, "0001", BLOB)
try:
    ns["remember_created"]("0001", b"\x22" * 16, record, efivars)
except ns["StoreError"] as exc:
    if not exc.args or exc.args[0] != "bytes":
        sys.exit("a different live body was not refused as bytes: %s" % exc)
else:
    sys.exit("a different live body was recorded")
if os.path.exists(os.path.join(record, "created.json")):
    sys.exit("a refused record was written")
record = kept
loaded = ns["read_store"](record)
if set(loaded) != {"0001"} or loaded["0001"]["bytes"] != BLOB.hex():
    sys.exit("the published record did not round-trip")

# A symlink is not a place to publish.
parent = tempfile.mkdtemp()
real = os.path.join(parent, "real")
os.mkdir(real, 0o700)
link = os.path.join(parent, "link")
os.symlink(real, link)
try:
    ns["save_store"]({"0001": row("0001", BLOB)}, link)
except ns["StoreError"]:
    pass
else:
    sys.exit("a symlinked record directory was accepted")
if os.listdir(real):
    sys.exit("a symlinked record directory was written through")
if not os.path.islink(link):
    sys.exit("a symlinked record directory was replaced")

record, efivars = fresh()
other = os.path.join(record, "other")
with open(other, "w", encoding="ascii") as handle:
    handle.write("keep\n")
os.symlink("other", os.path.join(record, "created.json"))
try:
    ns["save_store"]({"0001": row("0001", BLOB)}, record)
except ns["StoreError"]:
    pass
else:
    sys.exit("a symlinked record file was replaced")
with open(other, "r", encoding="ascii") as handle:
    if handle.read() != "keep\n":
        sys.exit("a symlinked record file was written through")
no_temps(record)

# Owner 0 is not this user. Refuse, and do not create the file.
record, _efivars = fresh()
try:
    ns["save_store"]({"0001": row("0001", BLOB)}, record, owner=0)
except ns["StoreError"]:
    pass
else:
    sys.exit("a user-owned record directory passed an owner of 0")
if os.path.exists(os.path.join(record, "created.json")):
    sys.exit("a refused record directory was written")

# Partitionless create records the bytes it wrote, not a later readback.
record, efivars = fresh()
calls, code, err, nwrite = run_mode(
    ns["write_mode"], ["0000"],
    [
        listing("0001", ["0001"]),
        listing("0001", ["0001", "0000"]),
        listing("0000", ["0001", "0000"]),
    ],
    efivars_body=BLOB,
)
if code != 0 or nwrite != 1:
    sys.exit("partitionless create did not write (%s %s)" % (code, err))
got = ns["read_store"](record)
if set(got) != {"0000"} or got["0000"]["bytes"] != BLOB.hex():
    sys.exit("partitionless create recorded the wrong bytes: %s" % got)
if any("--delete-bootnum" in call for call in calls):
    sys.exit("partitionless create deleted an entry: %s" % calls)
if not calls or calls[0][1:] != ["--bootnext", "0000"]:
    sys.exit("partitionless create did not set next boot after the record: %s" % calls)

# The live variable differs from the blob just written. Do not record it,
# and do not set next boot, even if a byte check is stubbed true.
record, efivars = fresh()
calls, code, err, nwrite = run_mode(
    ns["write_mode"], ["0000"],
    [
        listing("0001", ["0001"]),
        listing("0001", ["0001", "0000"]),
    ],
    efivars_body=b"\x22" * 16,
)
if code != 4 or ns["ENTRY_MISMATCH"] not in err or nwrite != 1 or calls:
    sys.exit("a different live body was armed (%s %s %s)" % (code, err, calls))
if os.path.exists(os.path.join(record, "created.json")):
    sys.exit("a different live body was recorded")

# Partitioned create records the expected partition bytes, then sets BootNext.
usb_loader = "\\EFI\\BOOT\\BOOTX64.EFI"
usb_uuid = "0a8bf0ff-1cba-46c1-8769-bc6557984e51"
usb_expected = ns["expected_partition_option"](1, 0x800, 0x400000, "gpt", usb_uuid, usb_loader)
ns["load_partition_geometry"] = lambda disk, part: (0x800, 0x400000, "gpt", usb_uuid)
record, efivars = fresh()
plant_var(efivars, "0004", usb_expected)
calls, code, err, _n = run_mode(
    ns["create_part_mode"],
    ["--create-part", "0004", "/dev/sda", "1", usb_loader],
    [
        listing("0001", ["0001"]),
        listing("0001", ["0001", "0004"]),
        listing("0004", ["0001", "0004"]),
    ],
)
if code != 0 or not calls or calls[0][1:3] != ["--create-only", "--bootnum"]:
    sys.exit("partitioned create did not run (%s %s %s)" % (code, err, calls))
if "--bootnext" in calls[0] or "--label" not in calls[0] or "Reboot into USB" not in calls[0]:
    sys.exit("partitioned create set next boot before the record: %s" % calls)
if len(calls) < 2 or calls[1][1:] != ["--bootnext", "0004"]:
    sys.exit("partitioned create did not set next boot after the record: %s" % calls)
got = ns["read_store"](record)
if set(got) != {"0004"} or got["0004"]["bytes"] != usb_expected.hex() or len(got["0004"]["nonce"]) != 32:
    sys.exit("partitioned create recorded the wrong bytes: %s" % got)
if mode_of(record) != 0o700 or mode_of(os.path.join(record, "created.json")) != 0o600:
    sys.exit("partitioned create left the wrong modes")

# A symlinked store refuses the create before any firmware command.
parent = tempfile.mkdtemp()
real = os.path.join(parent, "real")
os.mkdir(real, 0o700)
link = os.path.join(parent, "link")
os.symlink(real, link)
ns["RECORD_DIRECTORY"] = link
calls, code, err, nwrite = run_mode(
    ns["write_mode"], ["0000"], [listing("0001", ["0001"])], efivars_body=BLOB,
)
if code == 0 or nwrite or calls or "could not be read" not in err:
    sys.exit("a symlinked store still created an entry (%s %s %s)" % (code, err, calls))
if os.listdir(real):
    sys.exit("a symlinked store was written through")

def expect_drop(argv, reads, setup, want, delete=False):
    record, efivars = fresh()
    setup(record, efivars)
    calls, code, err, _n = run_mode(ns["drop_recorded_mode"], argv, reads)
    deleted = any("--delete-bootnum" in call for call in calls)
    if bool(delete) != deleted:
        sys.exit("drop %s delete=%s calls=%s err=%s" % (want, deleted, calls, err))
    if want not in err and not (delete and code == 0):
        sys.exit("drop reported %r, wanted %r (code %s)" % (err, want, code))
    if delete and code != 0:
        sys.exit("a proven delete failed (%s %s)" % (code, err))
    if not delete and code == 0:
        sys.exit("an unproven delete succeeded")
    return record, calls

order = "0005,0001,0006"
drop_argv = ["--drop-recorded", "0000", order]
ok_reads = [
    listing("0001", ["0001", "0000"], order),
    listing("0001", ["0001"], order),
]

def setup_match(record, efivars, boot_id="0000", body=BLOB):
    plant_var(efivars, boot_id, body)
    ns["save_store"]({boot_id: row(boot_id, body)}, record)

record, calls = expect_drop(drop_argv, ok_reads, setup_match, "", delete=True)
if ns["read_store"](record):
    sys.exit("a proven delete left the record behind")
if calls != [[efi, "--bootnum", "0000", "--delete-bootnum"]]:
    sys.exit("a proven delete used the wrong command: %s" % calls)

def setup_empty(record, efivars):
    return None

expect_drop(
    drop_argv, [listing("0001", ["0001", "0000"], order)], setup_empty,
    ns["LEFT_UNOWNED"],
)

def setup_other(record, efivars):
    plant_var(efivars, "0002", BLOB)
    ns["save_store"]({"0002": row("0002", BLOB)}, record)

expect_drop(
    drop_argv, [listing("0001", ["0001", "0000", "0002"], order)], setup_other,
    ns["LEFT_UNOWNED"],
)

def setup_reused(record, efivars):
    plant_var(efivars, "0000", b"\x33" * 16)
    ns["save_store"]({"0000": row("0000", BLOB)}, record)

record, _calls = expect_drop(
    drop_argv, [listing("0001", ["0001", "0000"], order)], setup_reused,
    ns["LEFT_REUSED"],
)
if ns["read_store"](record):
    sys.exit("a reused number kept its record")

expect_drop(
    drop_argv, [listing("0000", ["0001", "0000"], order)], setup_match,
    "could not be removed",
)
expect_drop(
    drop_argv, [listing("0001", ["0001", "0000"], "0005,0000")], setup_match,
    "boot order changed",
)

def setup_bad(record, efivars, raw, mode=0o600):
    path = os.path.join(record, "created.json")
    with open(path, "wb") as handle:
        handle.write(raw)
    os.chmod(path, mode)

def setup_json(record, efivars):
    setup_bad(record, efivars, b"{")

def setup_big(record, efivars):
    setup_bad(record, efivars, b"x" * 70000)

def setup_mode(record, efivars):
    setup_bad(record, efivars, b"{}\n", 0o644)

def setup_file_link(record, efivars):
    with open(os.path.join(record, "other"), "w", encoding="ascii") as handle:
        handle.write("keep\n")
    os.symlink("other", os.path.join(record, "created.json"))

def setup_dir_link(record, efivars):
    os.symlink(record, record + "-link")
    ns["RECORD_DIRECTORY"] = record + "-link"

def setup_not_file(record, efivars):
    os.mkdir(os.path.join(record, "created.json"), 0o700)

for setup in (setup_json, setup_big, setup_mode, setup_file_link, setup_not_file, setup_dir_link):
    expect_drop(
        drop_argv, [listing("0001", ["0001", "0000"], order)], setup,
        ns["RECORD_UNREADABLE"],
    )

print("creation record publish ok")
PY
# The block above is completed by the next invocation. Keep one process.
python3 -I -S - "$root/bin/arm-usb" <<'PY'
import json, os, stat, sys, tempfile, io, contextlib
path = sys.argv[1]
ns = {"__name__": "arm_usb", "__file__": path}
with open(path, "r", encoding="utf-8") as handle:
    exec(compile(handle.read(), path, "exec"), ns)
ns["__real_stored__"] = ns["stored_matches"]
ns["__real_geo__"] = ns["load_partition_geometry"]

BLOB = b"\x11" * 16
GUID = ns["GUID"]
ATTR = ns["ATTR"]
efi = ns["EFI"]
order = "0005,0001,0006"

def fresh():
    record = tempfile.mkdtemp()
    os.chmod(record, 0o700)
    efivars = tempfile.mkdtemp()
    ns["RECORD_DIRECTORY"] = record
    ns["EFIVAR_DIRECTORY"] = efivars
    return record, efivars

def plant_var(efivars, boot_id, body):
    with open(os.path.join(efivars, "Boot%s-%s" % (boot_id, GUID)), "wb") as handle:
        handle.write(ATTR + body)

def listing(boot_next, ids, boot_order=order):
    lines = ["BootOrder: " + boot_order]
    if boot_next is not None:
        lines.insert(0, "BootNext: " + boot_next)
    for item in ids:
        lines.append("Boot%s* Reboot into USB\tHD(1)/\\EFI\\BOOT\\BOOTX64.EFI" % item)
    return "\n".join(lines) + "\n"

def arm(fn, argv, reads, stdin=b"", write_body=None):
    pending = list(reads)
    calls = []
    ns["RECORD_DIRECTORY"] = ns.get("RECORD_DIRECTORY")
    def fake_read():
        if not pending:
            ns["die"]("Could not read the EFI boot entries")
        return pending.pop(0)
    def fake_run(args):
        calls.append(list(args))
        return ns["Done"](0, b"", b"")
    def fake_write(boot_id, blob):
        if write_body is not None:
            plant_var(ns["EFIVAR_DIRECTORY"], boot_id, write_body)
        return True
    ns["read_listing"] = fake_read
    ns["run"] = fake_run
    ns["write_option"] = fake_write
    ns["assert_installed"] = lambda: None
    ns["require_root"] = lambda: None
    ns["acquire_firmware_lock"] = lambda *args, **kwargs: 4
    ns["removable_disk"] = lambda disk: True
    ns["stored_matches"] = lambda *args, **kwargs: True
    ns["read_stdin_option"] = lambda: BLOB
    class FakeIn:
        def __init__(self, data):
            self.buffer = io.BytesIO(data)

    ns["sys"].argv = ["arm-usb", *argv]
    ns["sys"].stdin = FakeIn(stdin)
    err = io.StringIO()
    with contextlib.redirect_stderr(err):
        try:
            fn()
        except SystemExit as exc:
            return calls, exc.code, err.getvalue()
    return calls, 0, err.getvalue()

def no_delete(calls, err):
    if any("--delete-bootnum" in call or "--create-only" in call for call in calls):
        sys.exit("firmware was changed: %s %s" % (calls, err))

# Matching caller identity, inactive USB entry, no record.
ident = ("b %s %s\n" % (BLOB.hex(), order)).encode()
fresh()
calls, code, err = arm(
    ns["restore_mode"], ["--restore", "0000", "0008", "0000"],
    [
        listing("0000", ["0000", "0008"]),
        listing("0008", ["0000", "0008"]),
        listing("0008", ["0000", "0008"]),
    ],
    stdin=ident,
)
if code == 0 or ns["LEFT_UNOWNED"] not in err or any("--delete-bootnum" in c for c in calls):
    sys.exit("caller identity deleted an entry (%s %s %s)" % (code, err, calls))

# Stale cleanup of a labeled entry with no record does not delete it.
record, efivars = fresh()
calls, code, err = arm(
    ns["write_mode"], ["0000", "0008"],
    [
        listing("0008", ["0008"]),
        listing("0008", ["0008", "0000"]),
        listing("0000", ["0008", "0000"]),
        listing("0000", ["0008", "0000"]),
    ],
    write_body=BLOB,
)
if code != 0 or any("--delete-bootnum" in c for c in calls):
    sys.exit("a labeled entry with no record was deleted (%s %s %s)" % (code, err, calls))

# Same attack through the recorded-delete mode.
fresh()
calls, code, err = arm(
    ns["drop_recorded_mode"], ["--drop-recorded", "0008", order],
    [listing("0001", ["0008"])],
)
if code == 0 or ns["LEFT_UNOWNED"] not in err:
    sys.exit("stale delete trusted a label (%s %s)" % (code, err))
no_delete(calls, err)

# A record whose entry is gone is dropped, with no firmware write.
record, efivars = fresh()
plant_var(efivars, "0004", BLOB)
ns["save_store"]({"0004": {"bytes": BLOB.hex(), "nonce": "ab" * 16, "created": 1}}, record)
calls, code, err = arm(
    ns["drop_recorded_mode"], ["--drop-recorded", "0004", order],
    [listing("0001", ["0001"])],
)
if code == 0 or ns["LEFT_GONE"] not in err or calls:
    sys.exit("a gone entry was not just forgotten (%s %s %s)" % (code, err, calls))
if ns["read_store"](record):
    sys.exit("a gone entry kept its record")

# A reused number is forgotten and not deleted.
record, efivars = fresh()
plant_var(efivars, "0004", b"\x44" * 16)
ns["save_store"]({"0004": {"bytes": BLOB.hex(), "nonce": "ab" * 16, "created": 1}}, record)
calls, code, err = arm(
    ns["drop_recorded_mode"], ["--drop-recorded", "0004", order],
    [listing("0001", ["0004"])],
)
if code == 0 or ns["LEFT_REUSED"] not in err or calls:
    sys.exit("a reused number was deleted (%s %s %s)" % (code, err, calls))
if "0004" in ns["read_store"](record):
    sys.exit("a reused number kept its record")

# Sixteen live records refuse another create, before any firmware write.
ids = ["%04X" % n for n in range(1, 17)]
record, efivars = fresh()
mapping = {}
for boot_id in ids:
    plant_var(efivars, boot_id, BLOB)
    mapping[boot_id] = {"bytes": BLOB.hex(), "nonce": "ab" * 16, "created": 1}
ns["save_store"](mapping, record)
calls, code, err = arm(
    ns["write_mode"], ["0011"],
    [listing("0001", ids)],
)
if code == 0 or ns["RECORD_FULL"] not in err or calls:
    sys.exit("a full record still created an entry (%s %s %s)" % (code, err, calls))
calls, code, err = arm(
    ns["create_part_mode"],
    ["--create-part", "0011", "/dev/sda", "1", "\\EFI\\BOOT\\BOOTX64.EFI"],
    [listing("0001", ids)],
)
if code == 0 or ns["RECORD_FULL"] not in err or calls:
    sys.exit("a full record still created a partitioned entry (%s %s %s)" % (code, err, calls))

# Stale rows are trimmed first, so a file of gone records does not block a create.
stale = ["%04X" % n for n in range(2, 18)]
record, efivars = fresh()
mapping = {}
for boot_id in stale:
    mapping[boot_id] = {"bytes": BLOB.hex(), "nonce": "ab" * 16, "created": 1}
ns["save_store"](mapping, record)
calls, code, err = arm(
    ns["write_mode"], ["0012"],
    [
        listing("0001", ["0001"]),
        listing("0001", ["0001", "0012"]),
        listing("0012", ["0001", "0012"]),
    ],
    write_body=BLOB,
)
if code != 0 or ns["RECORD_FULL"] in err:
    sys.exit("stale records blocked a create (%s %s)" % (code, err))
left = ns["read_store"](record)
if set(left) != {"0012"}:
    sys.exit("stale records were not trimmed: %s" % set(left))

# Hand-built load options. The hex is not produced by the helper.
LIMINE = bytes.fromhex(
    "0100000068004c0069006d0069006e006500000004012a00010000000008000000000000"
    "0000400000000000fff08b0aba1cc1468769bc6557984e51020204043a005c0045004600"
    "49005c004c0049004d0049004e0045005c004c0049004d0049004e0045005f0058003600"
    "34002e0045004600490000007fff0400"
)
MBR_OPT = bytes.fromhex(
    "010000005e005200650062006f006f007400200069006e0074006f002000550053004200"
    "000004012a00010000000008000000000000002003000000000078563412000000000000"
    "0000000000000101040430005c004500460049005c0042004f004f0054005c0042004f00"
    "4f0054005800360034002e0045004600490000007fff0400"
)
GPT_OPT = bytes.fromhex(
    "010000005e005200650062006f006f007400200069006e0074006f002000550053004200"
    "000004012a00010000000008000000000000000010000000000067452301ab89efcd0123"
    "456789abcdef0202040430005c004500460049005c0042004f004f0054005c0042004f00"
    "4f0054005800360034002e0045004600490000007fff0400"
)
LIMINE_UUID = "0a8bf0ff-1cba-46c1-8769-bc6557984e51"
LIMINE_LOADER = "\\EFI\\LIMINE\\LIMINE_X64.EFI"
LOADER = "\\EFI\\BOOT\\BOOTX64.EFI"
built = ns["expected_partition_option"](
    1, 0x800, 0x400000, "gpt",
    "0a8bf0ff-1cba-46c1-8769-bc6557984e51",
    "\\EFI\\LIMINE\\LIMINE_X64.EFI",
    label="Limine",
)
if built != LIMINE:
    sys.exit("the Limine load option did not match the hand-built bytes: %s" % built.hex())
if built[44:60].hex() != "fff08b0aba1cc1468769bc6557984e51" or built[60:62] != b"\x02\x02":
    sys.exit("the Limine partition signature was not the GPT uuid")
if built[-4:] != b"\x7f\xff\x04\x00":
    sys.exit("the Limine load option has optional data")
fields = ns["parse_partition_option"](built)
if (fields["label"] != "Limine" or fields["part"] != 1 or fields["start"] != 0x800
        or fields["size"] != 0x400000 or fields["pttype"] != "gpt"
        or fields["partuuid"] != LIMINE_UUID or fields["loader"] != LIMINE_LOADER):
    sys.exit("the Limine load option did not decode: %s" % fields)
mbr = ns["expected_partition_option"](1, 2048, 204800, "mbr", "12345678-01", LOADER)
if mbr != MBR_OPT or mbr[62:66] != b"\x78\x56\x34\x12" or mbr[66:78] != b"\x00" * 12 or mbr[78:80] != b"\x01\x01":
    sys.exit("the MBR load option did not match the hand-built bytes")
mbr_fields = ns["parse_partition_option"](mbr)
if (mbr_fields["pttype"] != "mbr" or mbr_fields["partuuid"] != "12345678-01"
        or mbr_fields["part"] != 1 or mbr_fields["start"] != 2048 or mbr_fields["size"] != 204800
        or mbr_fields["loader"] != LOADER or mbr_fields["label"] != "Reboot into USB"):
    sys.exit("the MBR load option did not decode: %s" % mbr_fields)
if ns["expected_partition_option"](1, 2048, 204800, "dos", "12345678-01", LOADER) != mbr:
    sys.exit("an MBR disk was not accepted as dos")
gpt = ns["expected_partition_option"](
    "1", 2048, 1048576, "gpt", "01234567-89ab-cdef-0123-456789abcdef", LOADER,
)
if gpt != GPT_OPT:
    sys.exit("the GPT load option did not match the hand-built bytes: %s" % gpt.hex())
try:
    ns["parse_load_option"](built)
except ValueError:
    pass
else:
    sys.exit("a partition load option was accepted as a partitionless one")
for bad in (
    (1, 2048, 204800, "gpt", "12345678-01", LOADER),
    (1, 2048, 204800, "mbr", LIMINE_UUID, LOADER),
    (1, 2048, 0, "gpt", LIMINE_UUID, LOADER),
    (1, 2048, 204800, "raid", LIMINE_UUID, LOADER),
    (1, 2048, 204800, "mbr", "12345678-02", LOADER),
):
    try:
        ns["expected_partition_option"](*bad)
    except ValueError:
        pass
    else:
        sys.exit("an odd partition option was built: %s" % (bad,))

# A partition prefix is not enough to move BootNext for an entry this write
# created when that entry was not recorded. A pre-existing firmware entry
# still uses its label and path, and that check does not delete.
gpt_line = (
    "BootNext: 0000\nBootOrder: %s\n"
    "Boot0000* Reboot into USB\tHD(1,GPT,%s,0x800,0x400000)/\\EFI\\BOOT\\BOOTX64.EFI\n"
    "Boot0008* Reboot into USB\tHD(1)/\\EFI\\BOOT\\BOOTX64.EFI\n"
) % (order, LIMINE_UUID)
fresh()
calls, code, err = arm(
    ns["restore_mode"], ["--restore", "0000", "0008", "0000"],
    [gpt_line],
    stdin=("p 1 %s BOOTX64.EFI %s\n" % (LIMINE_UUID, order)).encode(),
)
if calls or code == 0 or "left as is" not in err:
    sys.exit("a partition prefix restored next boot (%s %s %s)" % (code, err, calls))
win_label = "Windows Boot Manager"
win_path = "HD(1)/\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI"
win_other = "Boot0008* Omarchy\tHD(1)/\\EFI\\LIMINE\\LIMINE_X64.EFI\n"
win_now = "BootNext: 0001\nBootOrder: %s\nBoot0001* %s\t%s\n%s" % (order, win_label, win_path, win_other)
win_back = "BootNext: 0008\nBootOrder: %s\nBoot0001* %s\t%s\n%s" % (order, win_label, win_path, win_other)
fresh()
calls, code, err = arm(
    ns["restore_mode"], ["--restore", "0001", "0008"],
    [win_now, win_back],
    stdin=("e %s %s %s\n" % (win_label.encode().hex(), win_path.encode().hex(), order)).encode(),
)
if code != 0 or calls != [[efi, "--bootnext", "0008"]]:
    sys.exit("a pre-existing firmware entry was not restored (%s %s %s)" % (code, err, calls))

# Partitioned create: record only the bytes that were asked for, then BootNext.
PART = ["--create-part", "0004", "/dev/sda", "1", LOADER]
EXPECTED = ns["expected_partition_option"](1, 0x800, 0x400000, "gpt", LIMINE_UUID, LOADER)

def run_part(reads, body=None, save=None, bootnext_code=0, after=None):
    record, efivars = fresh()
    pending = list(reads)
    calls = []
    locks = {"n": 0}
    saves = {"n": 0}
    real_save = ns["save_store"]

    def fake_read():
        if not pending:
            ns["die"]("Could not read the EFI boot entries")
        return pending.pop(0)

    def fake_run(args):
        calls.append(list(args))
        if "--create-only" in args and body is not None:
            plant_var(efivars, "0004", body)
        if after is not None and args[1:3] == ["--bootnext", "0004"]:
            plant_var(efivars, "0004", after)
        code = bootnext_code if args[1:3] == ["--bootnext", "0004"] else 0
        return ns["Done"](code, b"", b"")

    def fake_lock(*_args, **_kwargs):
        locks["n"] += 1
        return 4

    def wrapped_save(*args, **kwargs):
        saves["n"] += 1
        if save == "fail":
            raise ns["StoreError"]("full")
        return real_save(*args, **kwargs)

    ns["read_listing"] = fake_read
    ns["run"] = fake_run
    ns["stored_matches"] = ns["__real_stored__"]
    ns["assert_installed"] = lambda: None
    ns["require_root"] = lambda: None
    ns["acquire_firmware_lock"] = fake_lock
    ns["removable_disk"] = lambda _disk: True
    ns["load_partition_geometry"] = lambda _disk, _part: (0x800, 0x400000, "gpt", LIMINE_UUID)
    ns["save_store"] = wrapped_save
    ns["sys"].argv = ["arm-usb", *PART]
    err = io.StringIO()
    code = 0
    try:
        with contextlib.redirect_stderr(err):
            try:
                ns["create_part_mode"]()
            except SystemExit as exc:
                code = 0 if exc.code is None else exc.code
    finally:
        ns["save_store"] = real_save
    return calls, code, err.getvalue(), record, locks["n"], saves["n"]

def firmware_writes(calls):
    return [call for call in calls if call[0] == efi]

def assert_plain(err):
    text = err[:-1] if err.endswith("\n") else err
    if err != text + "\n" or "\n" in text or "<" in text or ">" in text or "&" in text:
        sys.exit("the failure is not one plain line: %r" % err)

def assert_untouched(calls, record):
    if any("--delete-bootnum" in call or "--bootorder" in call or "--delete-bootnext" in call for call in calls):
        sys.exit("a refused create changed firmware: %s" % calls)
    if any(call[1:3] == ["--bootnext", "0004"] for call in calls):
        sys.exit("next boot was set before the entry was recorded: %s" % calls)
    if ns["read_store"](record):
        sys.exit("an unverified entry was recorded")

before = [
    listing("0001", ["0001"], order),
    listing("0001", ["0001", "0004"], order),
]
armed = before + [listing("0004", ["0001", "0004"], order)]
calls, code, err, record, locks, saves = run_part(armed, body=EXPECTED)
if code != 0 or locks != 1 or saves != 1:
    sys.exit("a matching partition entry was not recorded (%s %r)" % (code, err))
got = ns["read_store"](record)
if set(got) != {"0004"} or got["0004"]["bytes"] != EXPECTED.hex():
    sys.exit("the record is not the expected load option: %s" % got)
if firmware_writes(calls) != [
    [efi, "--create-only", "--bootnum", "0004", "--disk", "/dev/sda", "--part", "1",
     "--label", "Reboot into USB", "--loader", LOADER],
    [efi, "--bootnext", "0004"],
]:
    sys.exit("partitioned create used the wrong commands: %s" % calls)

# A replacement at the same number is left in place. Next boot is not set.
calls, code, err, record, locks, saves = run_part(before, body=b"\x22" * 16)
if code != 4 or err.strip() != ns["ENTRY_MISMATCH"] or locks != 1 or saves != 0:
    sys.exit("a replacement entry was recorded (%s %r saves %s)" % (code, err, saves))
assert_plain(err)
assert_untouched(calls, record)
if not calls or "--create-only" not in calls[0]:
    sys.exit("the create did not run: %s" % calls)

other_start = ns["expected_partition_option"](1, 0x801, 0x400000, "gpt", LIMINE_UUID, LOADER)
other_loader = ns["expected_partition_option"](1, 0x800, 0x400000, "gpt", LIMINE_UUID, "\\EFI\\BOOT\\BOOTIA32.EFI")
other_attr = bytearray(EXPECTED)
other_attr[0] = 0
for bad in (other_start, other_loader, bytes(other_attr)):
    calls, code, err, record, _locks, saves = run_part(before, body=bad)
    if code != 4 or err.strip() != ns["ENTRY_MISMATCH"] or saves != 0:
        sys.exit("a different load option was accepted (%s %r)" % (code, err))
    assert_untouched(calls, record)

# The record cannot be written. Next boot stays where it was. Nothing is deleted.
calls, code, err, record, locks, saves = run_part(before, body=EXPECTED, save="fail")
if code != 4 or err.strip() != ns["RECORD_KEPT"] or saves != 1 or locks != 1:
    sys.exit("a failed record changed next boot (%s %r saves %s)" % (code, err, saves))
assert_plain(err)
assert_untouched(calls, record)

# BootNext did not stick, but the listing still names this entry and the bytes
# match, so next boot is put back and the recorded entry is removed.
calls, code, err, record, _locks, _saves = run_part([
    listing("0001", ["0001"], order),
    listing("0001", ["0001", "0004"], order),
    listing("0004", ["0001", "0004"], order),
    listing("0004", ["0001", "0004"], order),
    listing("0001", ["0001", "0004"], order),
    listing("0001", ["0001", "0004"], order),
    listing("0001", ["0001"], order),
], body=EXPECTED, bootnext_code=1)
if code != 2 or "Next boot did not stick" not in err:
    sys.exit("a failed BootNext was not restored (%s %r)" % (code, err))
if firmware_writes(calls) != [
    [efi, "--create-only", "--bootnum", "0004", "--disk", "/dev/sda", "--part", "1",
     "--label", "Reboot into USB", "--loader", LOADER],
    [efi, "--bootnext", "0004"],
    [efi, "--bootnext", "0001"],
    [efi, "--bootnum", "0004", "--delete-bootnum"],
]:
    sys.exit("a failed BootNext was restored wrong: %s" % calls)
if ns["read_store"](record):
    sys.exit("a removed entry kept its record")

# Someone else selected another number after BootNext was set. Leave it.
calls, code, err, record, _locks, _saves = run_part([
    listing("0001", ["0001"], order),
    listing("0001", ["0001", "0004"], order),
    listing("0009", ["0001", "0004"], order),
    listing("0009", ["0001", "0004"], order),
], body=EXPECTED)
if code == 0 or err.strip() != ns["CHANGED_BY_OTHER"]:
    sys.exit("another next boot was not left alone (%s %r)" % (code, err))
assert_plain(err)
if firmware_writes(calls) != [
    [efi, "--create-only", "--bootnum", "0004", "--disk", "/dev/sda", "--part", "1",
     "--label", "Reboot into USB", "--loader", LOADER],
    [efi, "--bootnext", "0004"],
]:
    sys.exit("another next boot was written: %s" % calls)

# BootNext still names this number, but the bytes changed. Leave both.
calls, code, err, _record, _locks, _saves = run_part([
    listing("0001", ["0001"], order),
    listing("0001", ["0001", "0004"], order),
    listing("0004", ["0001", "0004"], order),
    listing("0004", ["0001", "0004"], order),
], body=EXPECTED, after=b"\x33" * 16)
if code == 0 or err.strip() != ns["CHANGED_BY_OTHER"]:
    sys.exit("a replaced load option was rolled back (%s %r)" % (code, err))
if any(call[1:3] == ["--bootnext", "0001"] or "--delete-bootnum" in call for call in calls):
    sys.exit("a replaced load option was changed: %s" % calls)

# Geometry that is not the partition we asked for never reaches efibootmgr.
def refuse_geometry(device, sysfs):
    record, _efivars = fresh()
    calls = []

    def fake_run(args):
        calls.append(list(args))
        return ns["Done"](0, json.dumps({"blockdevices": [device]}).encode(), b"")

    def fake_sysfs(path):
        if path.endswith("/logical_block_size"):
            return sysfs["logical"]
        if path.endswith("/partition"):
            return sysfs["partition"]
        if path.endswith("/start"):
            return sysfs["start"]
        if path.endswith("/size"):
            return sysfs["size"]
        return None

    ns["read_listing"] = lambda: listing("0001", ["0001"], order)
    ns["run"] = fake_run
    ns["read_sysfs_text"] = fake_sysfs
    ns["load_partition_geometry"] = ns["__real_geo__"]
    ns["removable_disk"] = lambda _disk: True
    ns["assert_installed"] = lambda: None
    ns["require_root"] = lambda: None
    ns["acquire_firmware_lock"] = lambda *_args, **_kwargs: 4
    ns["stored_matches"] = ns["__real_stored__"]
    ns["sys"].argv = ["arm-usb", *PART]
    err = io.StringIO()
    code = 0
    with contextlib.redirect_stderr(err):
        try:
            ns["create_part_mode"]()
        except SystemExit as exc:
            code = 0 if exc.code is None else exc.code
    if code != 4 or err.getvalue().strip() != ns["IDENTIFY_USB"]:
        sys.exit("odd geometry was not refused (%s %r %s)" % (code, err.getvalue(), device))
    if any("--create-only" in call or "--bootnext" in call or "--delete-bootnum" in call for call in calls):
        sys.exit("odd geometry wrote firmware: %s" % calls)
    if os.path.exists(os.path.join(record, "created.json")):
        sys.exit("odd geometry recorded an entry")

base = {
    "path": "/dev/sda1",
    "partn": 1,
    "start": 2048,
    "size": 409600 * 512,
    "partuuid": LIMINE_UUID,
    "pttype": "gpt",
    "log-sec": 512,
}
base_sys = {"start": "2048", "size": "409600", "partition": "1", "logical": "512"}
odd = dict(base)
odd.update({"start": 1, "size": 8 * 512, "log-sec": 4096})
refuse_geometry(odd, {"start": "1", "size": "8", "partition": "1", "logical": "4096"})
wrong = dict(base)
wrong["partn"] = 2
refuse_geometry(wrong, dict(base_sys, partition="2"))
missing = dict(base)
missing["partuuid"] = None
refuse_geometry(missing, base_sys)
unknown = dict(base)
unknown["pttype"] = "foo"
refuse_geometry(unknown, base_sys)
print("creation record ok")
PY

# helper-status is read-only. It exits 0 when the helper is missing.
# An unreadable file is not reported as out of date, and the JSON never
# carries install commands. The panel text is checked against the README.
helper_root=$(mktemp -d)
helper_code=0
(
  set -euo pipefail
  policy_name=io.github.07dcolem.target-boot.policy
  copy_shipped() {
    rm -rf -- "$helper_root/supervise" "$helper_root/arm-usb" "$helper_root/$policy_name"
    cp -- "$root/bin/supervise" "$root/bin/arm-usb" "$helper_root/"
    cp -- "$root/polkit/$policy_name" "$helper_root/"
  }
  expect_status() {
    local want=$1 out status=0
    set +e
    out=$("$cli" helper-status --helper-root "$helper_root" 2>/dev/null)
    status=$?
    set -e
    if [[ $status -ne 0 ]]; then
      echo "helper-status exited $status for $want: $out" >&2
      exit 1
    fi
    if ! jq -e --arg want "$want" \
      '.ok == true and .status == $want and ((keys | sort) == ["ok","status"])' \
      <<<"$out" >/dev/null; then
      echo "helper-status wanted $want, got $out" >&2
      exit 1
    fi
    if grep -q 'sudo' <<<"$out"; then
      echo "helper-status printed install commands for $want" >&2
      exit 1
    fi
  }
  copy_shipped
  expect_status ok
  printf '\n' >>"$helper_root/$policy_name"
  expect_status stale
  copy_shipped
  rm -f -- "$helper_root/supervise"
  expect_status stale
  copy_shipped
  chmod 000 "$helper_root/arm-usb"
  if /usr/bin/sha256sum -- "$helper_root/arm-usb" >/dev/null 2>&1; then
    echo "unreadable fixture was readable" >&2
    exit 1
  fi
  expect_status unknown
  chmod u+r "$helper_root/arm-usb" 2>/dev/null || true
  copy_shipped
  rm -f -- "$helper_root/supervise"
  mkdir -- "$helper_root/supervise"
  expect_status unknown
  copy_shipped
  rm -f -- "$helper_root/arm-usb"
  mkfifo "$helper_root/arm-usb"
  fifo_start=$SECONDS
  expect_status unknown
  if (( SECONDS - fifo_start >= 2 )); then
    echo "an unreadable fifo was opened" >&2
    exit 1
  fi
  copy_shipped
  rm -f -- "$helper_root/supervise"
  dd if=/dev/zero of="$helper_root/supervise" bs=1024 count=300 status=none
  expect_status unknown
  copy_shipped
  rm -f -- "$helper_root/supervise"
  chmod 000 "$helper_root/$policy_name"
  expect_status stale
  rel=$("$cli" helper-status --helper-root "relative/path")
  jq -e '.ok == true and .status == "unknown"' <<<"$rel" >/dev/null
  missing_root=$("$cli" helper-status --helper-root "/no/such/helper-root-$$")
  jq -e '.ok == true and .status == "unknown"' <<<"$missing_root" >/dev/null
) || helper_code=$?
chmod -R u+rwx "$helper_root" 2>/dev/null || true
rm -rf -- "$helper_root"
[[ $helper_code -eq 0 ]]

set +e
bad_list=$("$cli" list --helper-root /tmp --fixture "$fix" 2>/dev/null)
bad_list_status=$?
extra=$("$cli" helper-status extra 2>/dev/null)
extra_status=$?
set -e
[[ $bad_list_status -ne 0 ]]
jq -e '.ok == false and (.error | test("helper-root"))' <<<"$bad_list" >/dev/null
[[ $extra_status -ne 0 ]]

live=$("$cli" helper-status)
jq -e '.ok == true and (.status == "ok" or .status == "stale" or .status == "unknown")' <<<"$live" >/dev/null
if grep -q 'sudo' <<<"$live"; then
  echo "live helper-status printed install commands" >&2
  exit 1
fi

python3 - "$cli" "$root/Panel.qml" "$root/README.md" "$root/CHANGELOG.md" <<'PY'
import pathlib, re, sys
cli, panel, readme, changelog = map(pathlib.Path, sys.argv[1:])
text = cli.read_text(encoding="utf-8")
start = text.index("\nplugin_root()")
end = text.index("\n# The installed file must be root-owned")
body = text[start:end]
for banned in ("pkexec", "sudo", "require_matching", "require_supervise", "bash -c", "sh -c"):
    if banned in body:
        sys.exit("helper-status body contains %s" % banned)
if "fail \"$mismatch\"" not in text[end:]:
    sys.exit("require_matching no longer fail-closes")
qml = panel.read_text(encoding="utf-8")
if 'helperProc.command = [cli, "helper-status"]' not in qml:
    sys.exit("panel does not start helper-status")
refresh = qml.split("function refresh()", 1)[1].split("function checkHelper()", 1)[0]
if "listProc.running = true" not in refresh or "if (opened) checkHelper()" not in refresh:
    sys.exit("helper check is not started with an open list")
if refresh.find("listProc.running = true") > refresh.find("checkHelper()"):
    sys.exit("helper check runs before the firmware list is started")
for line in (
    "The root helper is missing / out of date",
    "Couldn't check the root helper",
    "textFormat: Text.PlainText",
    "Click the commands to copy them",
    "Quickshell.clipboardText = root.helperInstallText",
):
    if line not in qml:
        sys.exit("panel is missing %s" % line)
if "selectByMouse" in qml:
    sys.exit("panel still assigns a text-field mouse-select property")
block = qml.split("readonly property string helperInstallText:", 1)[1].split("// The helper caps its own output.", 1)[0]
parts = [part.replace(r"\n", "\n").replace(r"\"", '"') for part in re.findall(r'"((?:\\.|[^"])*)"', block)]
shown = "".join(parts).strip()
readme_text = readme.read_text(encoding="utf-8")
marker = "plugin=~/.config/omarchy/plugins/io.github.07dcolem.target-boot\n"
start = readme_text.index(marker)
lines = []
for line in readme_text[start:].splitlines():
    if not line.startswith("plugin=") and not line.startswith("sudo install "):
        break
    lines.append(line)
expected = "\n".join(lines)
if shown != expected:
    sys.exit("panel commands differ from the README\n%s\n---\n%s" % (shown, expected))
change = changelog.read_text(encoding="utf-8")
section = change.split("### 1.4.18", 1)[1].split("### 1.4.17", 1)[0]
readme_section = readme_text.split("### 1.4.18", 1)[1].split("### 1.4.17", 1)[0]
if section != readme_section:
    sys.exit("1.4.18 changelog text differs")
if "Reinstall the root helper after this update" in section:
    sys.exit("1.4.18 asks for a root helper reinstall")
print("helper-status ok")
PY

echo "script.test.sh ok"
