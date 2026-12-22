#!/usr/bin/bash
set -euo pipefail
source "$(dirname "$0")/fixture.sh"
# Inactive policy and mismatched hardware must never reach the write path.
"${box[@]}" status >/dev/null
"${box[@]}" check
put /proc/cmdline 'root=/dev/mock rw'
refuse 'missing boot option' check
put /proc/cmdline "pcie_port_pm=off pcie_aspm.policy=performance thunderbolt.clx=0 iommu=pt $flags"
put "$gpu/boot_vga" 1; refuse 'boot_vga' check; put "$gpu/boot_vga" 0
put "$gpu/subsystem_device" 0x9999; refuse 'subsystem_device' check; put "$gpu/subsystem_device" 0x225b
ln -s /sys/mock/amdgpu "$f$audio/driver"; refuse 'is bound' check; unlink "$f$audio/driver"
mkdir "$f/sys/module/nvidia"; refuse 'already loaded' check; rmdir "$f/sys/module/nvidia"
mkdir "$f$hub/$bridge_bus:04.0"; refuse 'unexpected devices in dock subtree' check; rmdir "$f$hub/$bridge_bus:04.0"
for flag in xid pending no-mask ue newce autoload; do
    touch "$f/run/$flag"; refuse 'STOP' check; unlink "$f/run/$flag"
done
[[ ! -e $f/run/size && ! -e $f/run/bridge-written && ! -e $f/run/gpu-written ]]
# Reset synthetic state only, between cases. The running service has no retry.
reset_mock() {
    [[ ! -e $f/run/gc34x/desktop ]] || { echo 'unexpected desktop receipt'; exit 1; }
    rm -rf -- "$f/run/gc34x/attempt"
    rm -f -- "$f/run/bridge-written" "$f/run/gpu-written" "$f/run/driver-log" "$f/run/persist" "$f/run/gc34x/ready" "$f$gpu/driver"
    rm -rf -- "$f/sys/module"; mkdir "$f/sys/module"
    put "$gpu/driver_override" '(null)'
}
# A safe refusal permits only the AMD desktop. Duplicate, missing and
# mismatched routes must not select a write target or publish readiness.
expect_fallback() {
    refuse "$1" boot
    [[ $(<"$f/run/gc34x/desktop") == amd-only && ! -e $f/run/gc34x/ready ]]
    [[ ! -e $f/run/size && ! -e $f/run/driver-log && $(<"$f$gpu/driver_override") == '(null)' ]]
    rm "$f/run/gc34x/desktop"; reset_mock
}
# Unknown releases pass with matching modules and the expected sysfs layout.
put /run/kernel 7.3.10-4-omarchy
"${box[@]}" check
if [[ $route == 0-3 ]]; then put /run/kernel 9.0.0-future; fi
"${box[@]}" check-modules
"${box[@]}" check-amd
[[ ! -e $f/run/gc34x/desktop ]]
touch "$f/run/stale"; expect_fallback 'nvidia_drm not built for'; rm "$f/run/stale"
touch "$f/run/no-hda"; expect_fallback 'missing snd_hda_intel'; rm "$f/run/no-hda"
touch "$f/run/wrong-driver"; expect_fallback 'unreviewed nvidia version'; rm "$f/run/wrong-driver"
cp "$f$root/resource" "$f/resource.good"
head -15 "$f/resource.good" >"$f$root/resource"
expect_fallback 'invalid bridge resource'
awk 'NR==16 {$3="0x200"} {print}' "$f/resource.good" >"$f$root/resource"
expect_fallback 'unexpected bridge window'
mv "$f/resource.good" "$f$root/resource"
touch "$f/run/autoload"; refuse 'automatic driver load possible' boot; reset_mock
rm "$f/run/autoload"
routers=$f/sys/bus/thunderbolt/devices
other=0-1; if [[ $route == 0-1 ]]; then other=0-3; fi
ln -s "$tb" "$routers/$other"
expect_fallback 'exactly one GC34X'
unlink "$routers/$route"
expect_fallback 'exactly one GC34X'
wrong=$parent/0000:67:0${other##*-}.0
mkdir -p "$f$wrong/0000:77:00.0/$bridge_bus:00.0/$gpu_bus":00.{0,1}
expect_fallback 'unreviewed dock PCI chain'
unlink "$routers/$other"
expect_fallback 'exactly one GC34X'
ln -s "$tb" "$routers/$route"
gate=$f/run/systemd/generator.early/greetd.service.d/80-gc34x.conf
mv "$gate" "$gate.off"; refuse 'client ordering missing' boot; reset_mock; mv "$gate.off" "$gate"
put "$tb/rx_speed" '20.0 Gb/s'; expect_fallback 'rx_speed'; put "$tb/rx_speed" '40.0 Gb/s'
for flag in xid autoload; do
    touch "$f/run/$flag"; refuse 'STOP' boot; reset_mock; unlink "$f/run/$flag"
done
mkdir "$f/sys/module/nvidia"; refuse 'already loaded' boot; reset_mock
put "$gpu/boot_vga" 1; refuse 'boot_vga' boot; reset_mock; put "$gpu/boot_vga" 0
touch "$f/run/ignore"
refuse 'expected 00000e21' boot
[[ $(<"$f$port/remove") == 0 ]]
refuse 'already attempted' boot
reset_mock; rm "$f/run/size" "$f/run/ignore"
# A route change after removal must stop, not redirect the next write.
touch "$f/run/change-route"
refuse 'dock route changed' boot
[[ ! -e $f/run/bridge-written && ! -e $f/run/driver-log ]]
reset_mock; rm "$f/run/change-route"; put "$tb/device_name" GC34X
# Real monitor, deliberately wrong synthetic speed, no policy write.
reg_mock 0xd2 '\x41\x30'
refuse 'Gen 4 trace fault' boot
[[ -e $f/run/returned && ! -e $f/run/bridge-written && ! -e $f/run/driver-log ]]
reg_mock 0xd2 '\x44\x30'
reset_mock; touch "$f/run/ignore-policy"
refuse 'expected 0064' boot
[[ -e $f/run/bridge-written && ! -e $f/run/gpu-written && ! -e $f/run/driver-log ]]
reset_mock; rm "$f/run/ignore-policy"; touch "$f/run/rewrite"
refuse 'expected 0024' boot
[[ ! -e $f/run/persist && ! -e $f/run/gc34x/ready ]]
reset_mock; rm "$f/run/rewrite"; touch "$f/run/not-idle"
refuse 'Stopped at settle' boot
[[ ! -e $f/run/gc34x/ready ]]
# Freshly reset synthetic machine for a complete success including BAR repair.
reset_mock; rm "$f/run/not-idle" "$f/run/size" "$f/run/returned"
put "$gpu/resource" '0xc4000000 0xc7ffffff 0x40200'
for _ in {1..5}; do echo "$blank" >>"$f$gpu/resource"; done
"${box[@]}" boot >"$f/output" 2>&1 || { tail -30 "$f/output"; exit 1; }
[[ $(<"$f/run/gc34x/ready") == "$boot" && $(<"$f/run/driver-log") == $'nvidia\nnvidia_modeset\nnvidia_uvm\nnvidia_drm\nsnd_hda_intel' ]]
[[ $(<"$f/run/gc34x/desktop") == ready ]]
grep -Fq "# $bridge_bus:00.0," "$f/run/gc34x/port.csv"
"${box[@]}" verify
refuse 'already attempted' boot
echo 'PASS: hardware identity, isolation, partial writes, driver readback and boot flow (synthetic only)'
