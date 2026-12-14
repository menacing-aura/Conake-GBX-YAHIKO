#!/bin/sh
# Host tests for the YAHIKO profile (usb/hwdetect.sh, section "YAHIKO profile"; YHK-002) and its gbos.rc service (usb/hook.sh,
# gbos_yahiko_diag_rc). Positive and negative device detection on fake sysfs trees, the report, the "no change on other machines"
# guarantee, and the read-only host diagnostics with stubbed Android commands.
#   sh tools/test_yahiko_profile.sh
# The fixture values (HWID, FWID, DMI strings) are in the formats ChromeOS firmware uses; the real YAHIKO's strings are not yet
# captured from the device (device-profile.txt will show them).
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d "${TMPDIR:-/tmp}/yahiko.XXXXXX"); trap 'rm -rf "$T"' EXIT
fail=0; n=0
ok()  { n=$((n+1)); echo "ok   $*"; }
bad() { n=$((n+1)); fail=$((fail+1)); echo "FAIL $*"; }

LOGF=$T/log.txt
log() { echo "$*" >> "$LOGF"; }
. "$ROOT/usb/hwdetect.sh"

# mk NAME VENDOR PRODUCT BIOS_VERSION HWID FWID CPU GPU(vvvv:dddd) MEM_KB [HWID_PATH: ggl|goog|cros|none]
mk() {
  d=$T/$1; s=$d/sys; rm -rf "$d"; mkdir -p "$s/class/dmi/id" "$s/bus/acpi/devices" "$s/bus/platform/devices" "$s/bus/pci/devices"
  printf '%s\n' "$2" > "$s/class/dmi/id/sys_vendor"
  printf '%s\n' "$3" > "$s/class/dmi/id/product_name"
  printf '%s\n' "$4" > "$s/class/dmi/id/bios_version"
  printf 'sku%s\n' 123 > "$s/class/dmi/id/product_sku"
  printf 'SERIAL-MUST-NOT-APPEAR\n' > "$s/class/dmi/id/product_serial"
  case "${10:-ggl}" in
    ggl)  a=$s/bus/platform/devices/GGL0001:00; mkdir -p "$s/bus/acpi/devices/GGL0001:00" ;;
    goog) a=$s/bus/platform/devices/GOOG0016:00; mkdir -p "$s/bus/acpi/devices/GOOG0016:00" ;;
    cros) a=$s/devices/platform/chromeos_acpi ;;
    acpi-only) a=; mkdir -p "$s/bus/acpi/devices/GGL0001:00" ;;
    none) a= ;;
  esac
  if [ -n "$a" ]; then
    mkdir -p "$a"
    [ -n "$5" ] && printf '%s\n' "$5" > "$a/HWID"
    [ -n "$6" ] && { printf '%s\n' "$6" > "$a/FWID"; printf '%s\n' "$6" > "$a/FRID"; }
  fi
  p=$s/bus/pci/devices/0000:00:02.0; mkdir -p "$p"
  echo 0x030000 > "$p/class"; echo "0x${8%%:*}" > "$p/vendor"; echo "0x${8#*:}" > "$p/device"
  p=$s/bus/pci/devices/0000:00:14.0; mkdir -p "$p"
  echo 0x0c0330 > "$p/class"; echo 0x8086 > "$p/vendor"; echo 0x54ed > "$p/device"
  mkdir -p "$s/block/mmcblk0/device" "$s/class/drm/card0-eDP-1"
  echo MMC > "$s/block/mmcblk0/device/type"; echo 122142720 > "$s/block/mmcblk0/size"
  echo connected > "$s/class/drm/card0-eDP-1/status"; echo 1920x1080 > "$s/class/drm/card0-eDP-1/modes"
  printf 'processor\t: 0\nmodel name\t: %s\nprocessor\t: 1\nprocessor\t: 2\nprocessor\t: 3\n' "$7" > "$d/cpuinfo"
  printf 'MemTotal:       %s kB\nMemFree:          100000 kB\n' "$9" > "$d/meminfo"
}
N100='Intel(R) N100'
# detect NAME [YAHIKO_PROFILE]: runs gbos_device_profile on the tree; leaves GBOS_* results and $T/NAME/L/device-profile.txt.
detect() {
  : > "$LOGF"; L=$T/$1/L; rm -rf "$L"; mkdir -p "$L"; GBOS_YAHIKO_REPORTED=
  YAHIKO_PROFILE=${2:-1} GBOS_SYSFS_ROOT=$T/$1/sys GBOS_CPUINFO=$T/$1/cpuinfo GBOS_MEMINFO=$T/$1/meminfo gbos_device_profile
}
expect() { # NAME PROFILE  (generic|yahiko)
  if [ "$GBOS_DEVICE_PROFILE" = "$2" ]; then ok "$1: profile $2 ($GBOS_YAHIKO_REASON)"; else bad "$1: profile $GBOS_DEVICE_PROFILE, want $2 ($GBOS_YAHIKO_REASON)"; fi
}

# ---- positive ----------------------------------------------------------------------------------------------------------------
mk yahiko Google Yaviks Google_Yaviks.15217.580.0 'YAHIKO-ZZCR A2B-C3D-E4F-G5H' Google_Yaviks.15217.580.0 "$N100" 8086:46d1 3874560
detect yahiko; expect "YAHIKO (HWID on GGL0001, mainline chromeos_acpi)" yahiko
[ "$GBOS_YAHIKO_SKU" = n100-4gb ] && ok "YAHIKO: sku n100-4gb" || bad "YAHIKO: sku '$GBOS_YAHIKO_SKU'"
[ "$GBOS_YAHIKO_FW_BOARD" = YAVIKS ] && [ "$GBOS_YAHIKO_FW_BOARD_SRC" = FWID ] && ok "YAHIKO: board YAVIKS from FWID" || bad "YAHIKO: board '$GBOS_YAHIKO_FW_BOARD' from '$GBOS_YAHIKO_FW_BOARD_SRC'"
grep -q '^hwdetect: device profile yahiko: ' "$LOGF" && ok "YAHIKO: one log line" || bad "YAHIKO: no log line ($(cat "$LOGF"))"
R=$T/yahiko/L/device-profile.txt
[ -s "$R" ] && ok "YAHIKO: device-profile.txt written" || bad "YAHIKO: device-profile.txt missing"
for want in '== device profile: yahiko' 'sku: n100-4gb' 'HWID=YAHIKO-ZZCR A2B-C3D-E4F-G5H' 'firmware_board=YAVIKS (from FWID)' 'product_name=Yaviks' \
            'model=Intel(R) N100 threads=4' '8086:46d1' 'MemTotal_kB=3874560' 'mmcblk0 MMC 62537072640' 'card0-eDP-1 connected 1920x1080'; do
  grep -qF "$want" "$R" && ok "report has: $want" || bad "report lacks: $want"
done
grep -q 'SERIAL-MUST-NOT-APPEAR' "$R" && bad "report contains the serial number" || ok "report has no serial number"
# same result again (hook.sh after stage0, same shell): no second log line
: > "$LOGF"; YAHIKO_PROFILE=1 GBOS_SYSFS_ROOT=$T/yahiko/sys GBOS_CPUINFO=$T/yahiko/cpuinfo GBOS_MEMINFO=$T/yahiko/meminfo gbos_device_profile
[ -s "$LOGF" ] && bad "second identical call logged again" || ok "second identical call: no new log line"

mk yahiko_goog Google Yaviks Google_Yaviks.15217.580.0 'YAHIKO-ZZCR A2B' Google_Yaviks.15217.580.0 "$N100" 8086:46D1 3874560 goog
detect yahiko_goog; expect "YAHIKO (HWID on GOOG0016, upper-case GPU id)" yahiko
mk yahiko_cros Google Yaviks Google_Yaviks.15217.580.0 'YAHIKO ZZCR' Google_Yaviks.15217.580.0 "$N100" 8086:46d1 3874560 cros
detect yahiko_cros; expect "YAHIKO (ChromeOS chromeos_acpi path, space separator)" yahiko
mk yahiko_nofw Google 'HP Chromebook 15.6' '' 'yahiko-zzcr a2b' '' "$N100" 8086:46d1 3874560
detect yahiko_nofw; expect "YAHIKO (no firmware ID readable, lower-case HWID, marketing DMI name)" yahiko
[ "$GBOS_YAHIKO_FW_BOARD" = "" ] && grep -q 'firmware_board=unknown' "$T/yahiko_nofw/L/device-profile.txt" && ok "no firmware ID: board reported unknown" || bad "no firmware ID: board '$GBOS_YAHIKO_FW_BOARD'"
mk yahiko_bios Google Yaviks Google_Yaviks.15217.580.0 'YAHIKO-ZZCR' '' "$N100" 8086:46d1 3874560
detect yahiko_bios; expect "YAHIKO (board from DMI bios_version)" yahiko
[ "$GBOS_YAHIKO_FW_BOARD_SRC" = bios_version ] && ok "board taken from bios_version" || bad "board source '$GBOS_YAHIKO_FW_BOARD_SRC'"
mk yahiko_i3 Google Yaviks Google_Yaviks.15217.580.0 'YAHIKO-ABCD' Google_Yaviks.15217.580.0 'Intel(R) Core(TM) i3-N305' 8086:46d0 7861248
detect yahiko_i3; expect "YAHIKO with another CPU/GPU/RAM" yahiko
case "$GBOS_YAHIKO_SKU" in unverified*) ok "other SKU: sku '$GBOS_YAHIKO_SKU'" ;; *) bad "other SKU: sku '$GBOS_YAHIKO_SKU'" ;; esac

# ---- negative: other YAVIKS models, other NISSA boards, prefix collisions, contradictions ----------------------------------
for hw in 'YAVIKS-ABCD A2B-C3D' 'YAVIKS ABCD' 'YAHIKOX-ABCD A2B' 'XYAHIKO-ABCD' 'YAHIK-ABCD' 'YAHIKO_ABCD'; do
  mk neg Google Yaviks Google_Yaviks.15217.580.0 "$hw" Google_Yaviks.15217.580.0 "$N100" 8086:46d1 3874560
  detect neg; expect "YAVIKS board, HWID '$hw'" generic
done
for b in Craask Nivviks Joxer Pujjo Xivu Yavilla Nissa; do
  u=$(echo "$b" | tr a-z A-Z)
  mk neg Google "$b" "Google_$b.15217.580.0" "$u-ABCD A2B" "Google_$b.15217.580.0" "$N100" 8086:46d1 3874560
  detect neg; expect "NISSA board $b (N100, 8086:46d1)" generic
  [ -s "$T/neg/L/device-profile.txt" ] && grep -q "HWID model is $u" "$T/neg/L/device-profile.txt" && ok "$b: near-miss report says why" || bad "$b: no near-miss report"
done
mk neg Google Craask Google_Craask.15217.580.0 'YAHIKO-ABCD A2B' Google_Craask.15217.580.0 "$N100" 8086:46d1 3874560
detect neg; expect "HWID YAHIKO on a Craask firmware (contradiction)" generic
case "$GBOS_YAHIKO_REASON" in *"firmware board is CRAASK"*) ok "contradiction reason names the board" ;; *) bad "contradiction reason: $GBOS_YAHIKO_REASON" ;; esac
mk neg Google Yaviks Google_Yaviks.15217.580.0 '' '' "$N100" 8086:46d1 3874560 acpi-only
detect neg; expect "YAVIKS without a readable HWID (no chromeos_acpi)" generic
grep -q 'no ChromeOS HWID readable' "$T/neg/L/device-profile.txt" 2>/dev/null && ok "missing HWID: near-miss report" || bad "missing HWID: no near-miss report"
mk neg Google Yaviks Google_Yaviks.15217.580.0 'YAHIKO-ZZCR A2B' Google_Yaviks.15217.580.0 "$N100" 8086:46d1 3874560
detect neg 0; expect "YAHIKO with YAHIKO_PROFILE=0" generic

# ---- other machines: no change at all ----------------------------------------------------------------------------------------
mk dell 'Dell Inc.' 'Latitude 7320 Detachable' 1.49.0 '' '' 'Intel(R) Core(TM) i5-1140G7' 8086:9a49 16000000 none
detect dell; expect "Dell Latitude 7320 (no ChromeOS firmware)" generic
[ -s "$LOGF" ] && bad "Dell: logged '$(cat "$LOGF")'" || ok "Dell: no log line"
[ -e "$T/dell/L/device-profile.txt" ] && bad "Dell: device-profile.txt written" || ok "Dell: no device-profile.txt"
mk n100pc 'Default string' 'Default string' 'ADLN.M6.SODIMM' '' '' "$N100" 8086:46d1 3874560 none
detect n100pc; expect "non-Chromebook N100 mini PC with 8086:46d1" generic
[ -s "$LOGF" ] || [ -e "$T/n100pc/L/device-profile.txt" ] && bad "N100 PC: logged or wrote a report" || ok "N100 PC: no log line, no report"

# gbos_hwdetect calls gbos_device_profile once, after coldplug
awk '/^gbos_hwdetect\(\)/{p=1} p&&/^}/{exit} p' "$ROOT/usb/hwdetect.sh" > "$T/hwdetect_fn"
[ "$(grep -c 'gbos_device_profile' "$T/hwdetect_fn")" = 1 ] && ok "gbos_hwdetect calls gbos_device_profile once" || bad "gbos_hwdetect does not call gbos_device_profile exactly once"
[ "$(grep -n 'gbos_coldplug; then' "$T/hwdetect_fn" | cut -d: -f1)" -lt "$(grep -n 'gbos_device_profile' "$T/hwdetect_fn" | cut -d: -f1)" ] \
  && ok "profile detection runs after coldplug" || bad "profile detection runs before coldplug"
# The section changes nothing: no write to sysfs/proc, no modprobe, no setprop, no settings put.
awk '/^# --- YAHIKO profile/{p=1} p{print} /^# --- end YAHIKO profile/{exit}' "$ROOT/usb/hwdetect.sh" | grep -v '^[[:space:]]*#' > "$T/section"
[ -s "$T/section" ] && ok "YAHIKO section extracted ($(wc -l < "$T/section") lines)" || bad "YAHIKO section not found"
if grep -nE 'modprobe|insmod|rmmod|setprop|settings put|echo [^|]*> *"?\$_y[sp]|> *"?(/sys|/proc)|swapon|swapoff|mkswap|service call|cmd [a-z]' "$T/section"; then
  bad "YAHIKO section writes to the system (lines above)"
else ok "YAHIKO section only reads"; fi

# ---- hook.sh: gbos.rc service only on YAHIKO ------------------------------------------------------------------------------------
awk '/^gbos_yahiko_diag_rc\(\)/{p=1} p{print} p&&/^}/{exit}' "$ROOT/usb/hook.sh" > "$T/rcfn.sh"
[ -s "$T/rcfn.sh" ] && ok "gbos_yahiko_diag_rc extracted from hook.sh" || bad "gbos_yahiko_diag_rc not found in hook.sh"
. "$T/rcfn.sh"
G=$T/g; mkdir -p "$G"; : > "$G/hwdetect.sh"; N=7
GBOS_DEVICE_PROFILE=yahiko; YAHIKO_DIAG=; gbos_yahiko_diag_rc
[ "$GBOS_YAHIKO_DIAG_START" = "    start gbos_yahiko_diag" ] && ok "YAHIKO: service started at boot_completed" || bad "YAHIKO: start line '$GBOS_YAHIKO_DIAG_START'"
case "$GBOS_YAHIKO_DIAG_SERVICE" in
  "service gbos_yahiko_diag /system/bin/sh -c \". /postinstall/gbos/hwdetect.sh; gbos_yahiko_host_diag /postinstall/gbos/logs/boot-7/yahiko-host.txt\""*seclabel\ u:r:shell:s0*oneshot*disabled)
    ok "YAHIKO: service definition (boot-7, seclabel, oneshot, disabled)" ;;
  *) bad "YAHIKO: service definition: $GBOS_YAHIKO_DIAG_SERVICE" ;;
esac
case "$GBOS_YAHIKO_DIAG_SERVICE" in *'$'*) bad "service line keeps a \$ (init would read a property)" ;; *) ok "service line has no \$" ;; esac
YAHIKO_DIAG=0; gbos_yahiko_diag_rc
[ -z "$GBOS_YAHIKO_DIAG_START$GBOS_YAHIKO_DIAG_SERVICE" ] && ok "YAHIKO_DIAG=0: no service" || bad "YAHIKO_DIAG=0: service still added"
YAHIKO_DIAG=; for prof in generic ''; do
  GBOS_DEVICE_PROFILE=$prof; gbos_yahiko_diag_rc
  [ -z "$GBOS_YAHIKO_DIAG_START$GBOS_YAHIKO_DIAG_SERVICE" ] && ok "profile '${prof:-unset}': no service" || bad "profile '${prof:-unset}': service added"
done
for v in '$GBOS_YAHIKO_DIAG_SERVICE' '$GBOS_YAHIKO_DIAG_START' '  gbos_yahiko_diag_rc'; do
  [ "$(grep -cxF "$v" "$ROOT/usb/hook.sh")" = 1 ] && ok "hook.sh has '$v' once" || bad "hook.sh: '$v' not exactly once"
done

# ---- host diagnostics: stubbed Android commands, no waiting -----------------------------------------------------------------
B=$T/bin; mkdir -p "$B"; CALLS=$T/calls.txt; : > "$CALLS"
for c in getprop logcat dumpsys pm settings ps df dmesg date sleep; do
  cat > "$B/$c" <<STUB
#!/bin/sh
a="$c\${1+ \$*}"
echo "\$a" >> "$CALLS"
case "\$a" in
  'getprop') printf '[ro.lmk.kill_timeout_ms]: [100]\n[ro.config.low_ram]: [false]\n' ;;
  'getprop ro.build.id') echo CL3B.260622.301.R2 ;;
  'logcat -d -b events') echo '12-14 10:00:00 I am_kill : [0,4242,com.android.chrome:sandboxed_process0,915,low memory]' ;;
  'pm list packages') echo package:com.android.chrome ;;
  'dumpsys activity exit-info com.android.chrome') printf '  ApplicationExitInfo #0:\n    reason=3 (LOW_MEMORY)\n' ;;
  'settings get secure night_display_activated') echo 1 ;;
esac
STUB
  chmod +x "$B/$c"
done
P=$T/proc; mkdir -p "$P/pressure" "$P/sys/vm" "$P/asound" "$P/bus/input"
printf 'MemTotal:       3874560 kB\nSwapTotal:             0 kB\n' > "$P/meminfo"; printf 'Filename Type Size Used Priority\n' > "$P/swaps"
echo 'some avg10=1.00 avg60=0.50 avg300=0.10 total=1' > "$P/pressure/memory"; echo 60 > "$P/sys/vm/swappiness"; echo 0 > "$P/uptime"
echo ' 0 [sofhdadsp      ]: sof-hda-dsp' > "$P/asound/cards"; printf 'N: Name="sof-hda-dsp Headphone"\n' > "$P/bus/input/devices"
mkdir -p "$T/yahiko/sys/block/zram0"; echo 0 > "$T/yahiko/sys/block/zram0/disksize"; echo lz4 > "$T/yahiko/sys/block/zram0/comp_algorithm"
O=$T/yahiko-host.txt
PATH=$B:$PATH GBOS_YAHIKO_DIAG_DELAYS='0 0' GBOS_SYSFS_ROOT=$T/yahiko/sys GBOS_PROC_ROOT=$P GBOS_CPUINFO=$T/yahiko/cpuinfo GBOS_MEMINFO=$P/meminfo \
  gbos_yahiko_host_diag "$O"
[ "$(grep -c '^===== snapshot' "$O")" = 2 ] && ok "host diag: two snapshots" || bad "host diag: $(grep -c '^===== snapshot' "$O") snapshots"
for want in 'profile=yahiko sku=n100-4gb' '== memory (host, not the Debian VM)' 'SwapTotal:             0 kB' 'zram0 disksize: 0' 'swappiness=60' \
            'some avg10=1.00' 'ro.lmk.kill_timeout_ms' 'am_kill' 'reason=3 (LOW_MEMORY)' 'CL3B.260622.301.R2' 'sof-hda-dsp Headphone' '== night light'; do
  grep -qF -- "$want" "$O" && ok "host diag has: $want" || bad "host diag lacks: $want"
done
if grep -vE '^(getprop|getprop ro\.build\.(fingerprint|id)|logcat -d|logcat -d -b events|dumpsys (SurfaceFlinger|media\.audio_policy|activity exit-info [a-z.]+)|pm list packages|settings get [a-z]+ [a-z_]+|ps -A -o PID,RSS,NAME|df -k /data|dmesg|date|sleep [0-9]+)$' "$CALLS"; then
  bad "host diag ran a command outside the read-only list (above)"
else ok "host diag ran only read-only commands ($(wc -l < "$CALLS") calls)"; fi

# ---- every shell that runs it: busybox ash/stage0 (dash here), Android's mksh --------------------------------------------------
for sh in dash bash mksh busybox; do
  command -v $sh >/dev/null 2>&1 || { echo "skip $sh -n (not installed)"; continue; }
  if [ $sh = busybox ]; then busybox sh -n "$ROOT/usb/hwdetect.sh"; else $sh -n "$ROOT/usb/hwdetect.sh"; fi \
    && ok "$sh -n usb/hwdetect.sh" || bad "$sh -n usb/hwdetect.sh"
done

echo "$((n-fail))/$n passed"
[ $fail = 0 ]
