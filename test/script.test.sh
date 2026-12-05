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
  and .argv == ["/usr/bin/efibootmgr","--create-only","--bootnum","0000","--disk","/dev/sdz","--part","1","--label","Reboot into USB","--loader","\\EFI\\BOOT\\BOOTX64.EFI","--bootnext","0000"]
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
  and .argv == ["/usr/bin/efibootmgr","--create-only","--bootnum","0000","--disk","/dev/sdy","--part","2","--label","Reboot into USB","--loader","\\EFI\\BOOT\\BOOTX64.EFI","--bootnext","0000"]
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
  and .argv[1] == "--create-only"
  and .argv[3] != "0006"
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
  and .argv == ["/usr/bin/efibootmgr","--create-only","--bootnum","0000","--disk","/dev/sdy","--part","3","--label","Reboot into USB","--loader","\\EFI\\BOOT\\BOOTX64.EFI","--bootnext","0000"]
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
# --create-only, and may delete an owned entry that is not in BootOrder.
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
write = open(sys.argv[1], encoding="utf-8").read().split("def write_mode", 1)[1].split("\ndef main", 1)[0]
if write.find('"--bootnext"') < 0 or write.find('"--bootnext"') > write.find('"--delete-bootnum"'):
    sys.exit("arm-usb deletes a USB entry before BootNext is set")
bootnext_at = write.find('"--bootnext"')
delete_at = write.find('"--delete-bootnum"')
first_bytes = write.find("stored_matches")
second_bytes = write.find("stored_matches", first_bytes + 1)
if min(first_bytes, second_bytes, bootnext_at, delete_at) < 0 or not (first_bytes < bootnext_at < second_bytes < delete_at):
    sys.exit("arm-usb deletes a USB entry before the stored load option is checked")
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
if grep -nE '(^|[^[:alnum:]_.$])Color\.(foreground|accent|urgent|background|selection|muted)' \
  "$root/Panel.qml" "$root/PlainLine.qml"; then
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

grep -q 'component RestartArrow' "$root/Panel.qml"
grep -q 'bootAnim.restart' "$root/Panel.qml"
grep -q 'ctx.arc' "$root/Panel.qml"
grep -q 'component OmarchyMark' "$root/Panel.qml"
if grep -n -E 'logo\.svg|Wordmark|ColorOverlay' "$root/Panel.qml"; then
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

python3 - "$cli" "$fix" "$offer_home" <<'PY'
import json, os, pty, select, subprocess, sys, time
from pathlib import Path

cli, fix, home = sys.argv[1:]
shell = Path(home) / "omarchy" / "shell.json"
original = shell.read_text()

def run(answer, timeout=4):
    env = os.environ.copy()
    env["XDG_CONFIG_HOME"] = home
    master, slave = pty.openpty()
    proc = subprocess.Popen(
        [cli, "list", "--fixture", fix],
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

code, text = run(b"n\n")
assert code == 0, text
assert "Call it Omarchy" in text
assert '"ok":true' in text
row = json.loads(shell.read_text())["bar"]["layout"]["right"][0]
assert row["offerSeen"] is True
assert "0005" not in row.get("names", {})

code, text = run(None)
assert code == 0, text
assert "Call it Omarchy" not in text

shell.write_text(original)
code, text = run(b"y\n")
assert code == 0, text
row = json.loads(shell.read_text())["bar"]["layout"]["right"][0]
assert row["offerSeen"] is True
assert row["names"]["0005"] == "Omarchy"
print("offer pty ok")
PY
rm -rf -- "$offer_home"
rm -f -- /tmp/reboot-into-list.json /tmp/reboot-into-shell-before.json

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
if shape(efi, ["--bootnum", "0008", "--delete-bootnum"]) != "delete-owned":
    sys.exit("the owned delete shape was refused")
create = [
    "--create-only", "--bootnum", "0008", "--disk", "/dev/sda", "--part", "1",
    "--label", "Reboot into USB", "--loader", "\\EFI\\BOOT\\BOOTX64.EFI",
    "--bootnext", "0008",
]
if shape(efi, create) != "create-usb":
    sys.exit("the temporary USB create was refused")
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
if shape(arm, ["0008", "0000"]) != "arm":
    sys.exit("the USB helper ids were refused")
if shape(arm, ["--check"]) is not None or shape(arm, ["0008", "0008"]) is not None:
    sys.exit("the USB helper accepted a non-id")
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
if not ns["accepted"](efi, ["--bootnum", "0008", "--delete-bootnum"]):
    sys.exit("the supervisor refused a temporary USB entry that was not armed")

script = os.path.join(os.path.dirname(supervise), "target-boot")
live = open(script, encoding="utf-8").read().split("arm_usb() {", 1)[1].split("\nsanitize_environment", 1)[0]
live = live.split("usb_still_present", 1)[1]
marks = [live.find(token) for token in (
    "efi_exec --bootnext",
    "efi_exec --create-only",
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
created = arm_body.find("efi_exec --create-only")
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

echo "script.test.sh ok"
