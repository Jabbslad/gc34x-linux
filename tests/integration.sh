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
mkdir "$f$hub/0000:95:04.0"; refuse 'unexpected devices in dock subtree' check; rmdir "$f$hub/0000:95:04.0"
for flag in xid pending no-mask ue newce autoload; do
    touch "$f/run/$flag"; refuse 'STOP' check; unlink "$f/run/$flag"
done
[[ ! -e $f/run/size && ! -e $f/run/bridge-written && ! -e $f/run/gpu-written ]]
# Reset synthetic state only, between cases. The running service has no retry.
reset_mock() {
    rm -rf -- "$f/run/gc34x/attempt"
    rm -f -- "$f/run/bridge-written" "$f/run/gpu-written" "$f/run/driver-log" "$f/run/persist" "$f/run/gc34x/ready" "$f$gpu/driver"
    rm -rf -- "$f/sys/module"; mkdir "$f/sys/module"
    put "$gpu/driver_override" '(null)'
}
touch "$f/run/ignore"
refuse 'expected 00000e21' boot
[[ $(<"$f$port/remove") == 0 ]]
refuse 'already attempted' boot
reset_mock; rm "$f/run/size" "$f/run/ignore"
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
"${box[@]}" verify
refuse 'already attempted' boot
echo 'PASS: hardware identity, isolation, partial writes, driver readback and boot flow (synthetic only)'
