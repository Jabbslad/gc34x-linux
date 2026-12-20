#!/usr/bin/bash
# Synthetic topology only. Nothing mounted from the host /sys, /dev, /proc, /etc or /run.
set -euo pipefail
cd "$(dirname "$0")/.."
(( EUID != 0 )) || exit 1
f=$(mktemp -d)
trap 'rm -rf -- "$f"' EXIT
boot=11111111-2222-3333-4444-555555555555
pci=/sys/bus/pci/devices
root=/sys/devices/pci0000:00/0000:00:03.2
parent=$root/0000:66:00.0
port=$parent/0000:67:03.0
hub=$port/0000:94:00.0
bridge=$hub/0000:95:00.0
gpu=$bridge/0000:96:00.0
audio=$bridge/0000:96:00.1
tb=/sys/bus/thunderbolt/devices/0-3
put() { mkdir -p "$f${1%/*}"; printf '%s\n' "$2" >"$f$1"; }
mkdir -p "$f/run/gc34x" "$f/sys/bus/pci/drivers/nvidia" "$f/sys/module" "$f$pci/0000:be:00.0" "$f/sys/mock/amdgpu" "$f/sys/class/pci_bus"
ln -s /sys/mock/amdgpu "$f$pci/0000:be:00.0/driver"
put /sys/class/dmi/id/product_name 'MS-S1 MAX'
put /sys/class/dmi/id/board_name SHWSA
put /sys/class/dmi/id/bios_version 1.13
put /sys/class/net/enp97s0/operstate up
put /proc/sys/kernel/random/boot_id "$boot"
flags=$(awk -F"'" '/^readonly flags=/{print $2}' src/gc34x-boot)
put /proc/cmdline "pcie_port_pm=off pcie_aspm.policy=performance thunderbolt.clx=0 iommu=pt $flags"
for unit in greetd ollama nvidia-persistenced nvidia-powerd; do
    put "/run/systemd/generator.early/$unit.service.d/80-gc34x.conf" 'Requires=gc34x-init.service'
done
chmod 700 "$f/run/gc34x"
for d in "$root" "$parent" "$port" "$hub" "$bridge" "$hub"/0000:95:0{1,2,3}.0 "$gpu" "$audio"; do
    mkdir -p "$f$d"; ln -s "$d" "$f$pci/${d##*/}"
    put "$d/vendor" 0x8086; put "$d/device" 0x5786; put "$d/revision" 0x85
done
put "$port/remove" 0
put "$parent/pci_bus/0000:67/rescan" 0
ln -s "$parent/pci_bus/0000:67" "$f/sys/class/pci_bus/0000:67"
for d in "$gpu" "$audio"; do put "$d/enable" 0; put "$d/power_state" D0; put "$d/driver_override" '(null)';done
put "$gpu/vendor" 0x10de; put "$gpu/device" 0x2c18
put "$gpu/revision" 0xa1; put "$gpu/boot_vga" 0; put "$gpu/subsystem_vendor" 0x1043; put "$gpu/subsystem_device" 0x225b
put "$gpu/modalias" 'pci:v000010DEd00002C18sv00001043sd0000225Bbc03sc00i00'
put "$audio/modalias" 'pci:v000010DEd000022E9sv000010DEsd00000000bc04sc03i00'
put "$gpu/resource1_resize" 000000000000ffc0
put "$tb/device_name" GC34X; put "$tb/authorized" 1; put "$tb/nvm_version" 59.c2
put /sys/bus/thunderbolt/devices/0-0/nvm_version 61.83
put "$tb/vendor" 0x31; put "$tb/device" 0x704d
for x in rx tx; do put "$tb/${x}_speed" '40.0 Gb/s'; put "$tb/${x}_lanes" 2;done
blank='0x0000000000000000 0x0000000000000000 0x0000000000000000'
for d in "$root" "$parent" "$port" "$hub" "$bridge"; do
    { for _ in {1..13};do echo "$blank";done;printf '%s\n' '0x2000 0x2fff 0x100' '0xc4000000 0xc80fffff 0x200' '0x8bfe000000 0x8fffffffff 0x102201'; } > "$f$d/resource"
done
put "$audio/resource" '0xc8000000 0xc8003fff 0x40200'
put "$gpu/resource" '0xc4000000 0xc7ffffff 0x40200'
for _ in {1..5}; do echo "$blank" >>"$f$gpu/resource";done
printf '%s\n' '0xc4000000 0xc7ffffff 0x40200' '0x8c00000000 0x8fffffffff 0x14220c' "$blank" '0x8bfe000000 0x8bffffffff 0x14220c' "$blank" '0x2000 0x207f 0x40101' >"$f/run/bars"
put /systemctl $'#!/usr/bin/bash
if [[ $1 == is-active ]];then exit 3;fi
if [[ $3 == --property=LoadState ]]; then echo masked; else echo inactive; fi'
put /journalctl $'#!/usr/bin/bash
echo Linux version mock
if [[ -f /run/xid ]];then echo NVRM: Xid;fi'
put /modinfo $'#!/usr/bin/bash
echo 620.85.02'
put /uname $'#!/usr/bin/bash\necho 7.3.6-17-omarchy'
put /modprobe '#!/usr/bin/bash
set -eu
if [[ $1 == --dry-run && $2 == --use-blacklist ]]; then
    if [[ -f /run/autoload ]]; then echo insmod; fi
    exit 0
fi
[[ -e /run/gpu-written && -e /run/bridge-written ]] || exit 1
echo "$1" >>/run/driver-log
mkdir /sys/module/"$1"
if [[ $1 == nvidia ]]; then
    ln -s /sys/bus/pci/drivers/nvidia /sys/bus/pci/devices/0000:96:00.0/driver
    if [[ -f /run/rewrite ]]; then rm /run/gpu-written; fi
fi'
put /nvidia-modprobe '#!/usr/bin/bash
set -eu
if [[ $1 == -u ]]; then ln -s /dev/null /dev/nvidia-uvm
else
    [[ $* == "-c 0 -c 255" ]]
    ln -s /dev/null /dev/nvidia0
    ln -s /dev/null /dev/nvidiactl
fi'
put /nvidia-smi $'#!/usr/bin/bash
[[ $* == "-i 0000:96:00.0 -pm 1" ]] || exit 1
touch /run/persist'
put /idle-check $'#!/usr/bin/bash
[[ -f /run/persist && ! -f /run/not-idle ]]'
put /udevadm $'#!/usr/bin/bash\n[[ $1 == settle ]]'
put /stat $'#!/usr/bin/bash\nif [[ $3 == */resource1 ]];then echo 34359738368;else exec /real-stat "$@";fi'
put /setpci '#!/usr/bin/bash
set -eu
[[ $1 == -A && $2 == linux-sysfs && $3 == -s ]]
shift 2
case $2/$3 in
    0000:66:00.0/0.l|0000:67:03.0/0.l) echo 57808086 ;;
    0000:95:00.0/0.l) echo 57868086 ;;
    0000:96:00.0/0.l) echo 2c1810de ;;
    0000:96:00.1/0.l) echo 22e910de ;;
    */COMMAND.w) echo 0000 ;;
    */134.l) echo 14c10015 ;; */138.l) echo 000ffc00 ;; */134.w) echo 0015 ;;
    */13c.l) if [[ -f /run/size && ! -f /run/ignore ]];then echo 00000e21;else echo 00000f21;fi ;;
    */13d.b) echo 0e ;;
    0000:96:00.0/13d.b=0e:3f) [[ $(</sys/bus/pci/devices/0000:96:00.0/driver_override) == gc34x_pending && ! -f /run/size ]]; touch /run/size ;;
    */ECAP_AER+4.l) if [[ -f /run/ue ]];then echo 00040000;else echo 00000000;fi ;;
    0000:95:00.0/ECAP_AER+10.l) echo 00000000 ;;
    0000:96:00.0/ECAP_AER+10.l) if [[ -e /sys/module/nvidia ]];then echo 00000000;else echo 00002000;fi ;;
    */ECAP_AER+10.l) if [[ -f /run/newce ]];then echo 00002001;else echo 00002000;fi ;;
    0000:96:00.?/ECAP_AER+14.l) echo 0000e000 ;;
    */ECAP_AER+14.l) if [[ -f /run/no-mask ]];then echo 00000000;else echo 00002000;fi ;;
    0000:96:00.?/ECAP_AER+8.l) echo 00400000 ;; */ECAP_AER+8.l) echo 00000000 ;;
    0000:95:00.0/CAP_EXP+a.w) echo 0010 ;; 0000:67:03.0/CAP_EXP+a.w) echo 0018 ;;
    0000:96:00.?/CAP_EXP+a.w) if [[ -f /run/pending ]];then echo 0029;else echo 0009;fi ;;
    */CAP_EXP+a.w) echo 0019 ;; */ECAP_SECPCI+8.l) echo 00000000 ;;
    0000:95:00.0/CAP_EXP+10.w) echo 0c40 ;; 0000:96:00.0/CAP_EXP+10.w) echo 0040 ;;
    0000:96:00.0/CAP_EXP+12.w) echo 1044 ;; */CAP_EXP+12.w) echo 3044 ;;
    */CAP_EXP+32.w) echo 001e ;;
    0000:95:00.0/CAP_EXP+30.w) if [[ -f /run/bridge-written && ! -f /run/ignore-policy ]];then echo 0064;else echo 0044;fi ;;
    0000:96:00.0/CAP_EXP+30.w) if [[ -f /run/gpu-written ]]; then echo 0024;else echo 0005;fi ;;
    0000:95:00.0/CAP_EXP+30.w=0024:002f) [[ ! -e /run/bridge-written && $(</sys/bus/pci/devices/0000:96:00.0/driver_override) == gc34x_pending ]]; touch /run/bridge-written ;;
    0000:96:00.0/CAP_EXP+30.w=0024:002f) [[ -e /run/bridge-written && ! -e /run/gpu-written && $(</sys/bus/pci/devices/0000:96:00.0/driver_override) == gc34x_pending ]]; touch /run/gpu-written ;;
    0000:96:00.0/10.l) echo c4000000 ;; 0000:96:00.1/10.l) echo c8000000 ;;
    */14.l) echo 0000000c ;;
    */18.l) if [[ -f /run/returned ]];then echo 0000008c;else echo 00000000;fi ;;
    */1c.l) if [[ -f /run/returned ]];then echo fe00000c;else echo 0000000c;fi ;;
    */20.l) if [[ -f /run/returned ]];then echo 0000008b;else echo 00000000;fi ;;
    */24.l) if [[ -f /run/returned ]];then echo 00002001;else echo 00000001;fi ;;
    *) echo "unexpected register: $*" >&2; exit 1 ;;
esac'
put /sleep '#!/usr/bin/bash
set -eu
p=/sys/devices/pci0000:00/0000:00:03.2/0000:66:00.0/0000:67:03.0
if [[ -f /run/returned ]]; then exec /real-sleep 1.3; fi
if [[ $1 == 1 ]]; then
    [[ -e /run/size && $(<"$p/remove") == 1 ]]
    mv "$p" /sys/removed
elif [[ $1 == 2 ]]; then
    [[ $(</sys/class/pci_bus/0000:67/rescan) == 1 ]]
    mv /sys/removed "$p"
    cp /run/bars /sys/bus/pci/devices/0000:96:00.0/resource
    echo "(null)" >/sys/bus/pci/devices/0000:96:00.0/driver_override
    touch /run/returned
elif [[ $1 == .5 ]]; then exit 0
else exit 1;fi'
mkdir "$f/bin"
for cmd in awk head grep tee dd rm cp mv cat sort flock mkdir readlink find printf chmod sync basename date dirname ln sleep touch xargs timeout tr tail b2sum mktemp iconv cmp; do
    ln -s "/tools/$cmd" "$f/bin/$cmd"
done
ln -s /tools/bash "$f/bin/bash"
for mock in systemctl journalctl modprobe modinfo uname udevadm stat setpci sleep nvidia-smi nvidia-modprobe; do
    chmod +x "$f/$mock"; mv -f "$f/$mock" "$f/bin/$mock"
done
chmod 0755 "$f/idle-check"
box=(bwrap --new-session --unshare-all --die-with-parent --clearenv --uid 0 --gid 0
    --setenv INVOCATION_ID fixture --ro-bind /usr /usr --symlink usr/lib /lib --symlink usr/lib /lib64 --symlink usr/bin /bin
    --dev /dev --ro-bind "$f/proc" /proc --bind "$f/sys" /sys --bind "$f/run" /run
    --ro-bind /usr/bin/stat /real-stat --ro-bind /usr/bin/sleep /real-sleep --ro-bind /usr/bin /tools
    --ro-bind "$f/bin" /usr/bin --tmpfs /usr/local --ro-bind "$PWD/build/port-watch" /usr/local/lib/gc34x/port-watch
    --ro-bind "$f/idle-check" /usr/local/lib/gc34x/idle-check --ro-bind "$PWD/src/gc34x" /gc34x
    /usr/bin/bash -p /gc34x)
refuse() {
    local reason=$1;shift
    if "${box[@]}" "$@" >"$f/output" 2>&1;then echo "Expected stop: $reason";exit 1;fi
    grep -Fq "$reason" "$f/output" || { head -25 "$f/output";exit 1; }
}
truncate -s 4096 "$f$bridge/config"
reg_mock() { printf '%b' "$2" |dd of="$f$bridge/config" bs=1 seek="$(($1))" conv=notrunc status=none; }
reg_mock 0 '\x86\x80\x86\x57'; reg_mock 0xc0 '\x10\x00\x62'; reg_mock 0xcc '\x44\x00\x10'
reg_mock 0x100 '\x01\x00'; reg_mock 0xd2 '\x44\x30'
