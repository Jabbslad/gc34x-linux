#!/usr/bin/bash
# Exercise the real boot-menu tool against a fake ESP, UKI and EFI variables.
set -euo pipefail
cd "$(dirname "$0")/.."
(( EUID != 0 )) || exit 1
f=$(mktemp -d)
trap 'rm -rf -- "$f"' EXIT
mkdir -p "$f"/{boot/EFI/{Linux,limine},sys/{firmware/efi/efivars,class/dmi/id},state,proc/sys/kernel/random,run/{gc34x,lock},bin}
entry=$f/sys/firmware/efi/efivars/LoaderEntryOneShot-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f
printf 'SHWSA\n' >"$f/sys/class/dmi/id/board_name"
printf '1.13\n' >"$f/sys/class/dmi/id/bios_version"
printf 'synthetic-boot\n' >"$f/proc/sys/kernel/random/boot_id"
normal='root=/dev/mock rw pcie_port_pm=off pcie_aspm.policy=performance thunderbolt.clx=0 iommu=pt'
printf '%s\n' "$normal" >"$f/proc/cmdline"
printf 'test image\n' >"$f/boot/EFI/Linux/omarchy_linux-omarchy.efi"
printf 'mock loader\n' >"$f/boot/EFI/limine/limine_x64.efi"
hash=$(b2sum "$f/boot/EFI/Linux/omarchy_linux-omarchy.efi" | awk '{print $1}')
printf 'default_entry: 2\n/+Omarchy\n  //linux-omarchy\n  protocol: efi\n  path: boot():/EFI/Linux/omarchy_linux-omarchy.efi#%s\n  cmdline: %s\n/Other OS\n  protocol: efi\n  cmdline: unrelated\n' "$hash" "$normal" >"$f/boot/limine.conf"
cp "$f/boot/limine.conf" "$f/original"
for cmd in awk head grep dd rm cp mv sort flock mkdir readlink basename date dirname ln sleep touch timeout tr tail b2sum mktemp iconv cmp sync mountpoint bash; do
    ln -s "/tools/$cmd" "$f/bin/$cmd"
done
printf '%s\n' '#!/usr/bin/bash' 'echo 7.3.6-17-omarchy' >"$f/bin/uname"
printf '%s\n' '#!/usr/bin/bash' 'echo 620.85.02' >"$f/bin/modinfo"
printf '%s\n' '#!/usr/bin/bash' 'exit 0' >"$f/bin/systemctl"
printf '%s\n' '#!/usr/bin/bash' '[[ $1 == verify ]]' >"$f/gc34x"
printf '%s\n' '#!/usr/bin/bash' 'set -eu' '[[ $1 == --esp-path=/boot && $2 == set-oneshot ]]' \
    '[[ ! -e /sys/deny ]] || exit 4' 'target=/sys/firmware/efi/efivars/LoaderEntryOneShot-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f' \
    'if [[ -z $3 ]]; then rm "$target"; else { printf "\\007\\000\\000\\000"; printf "%s\\000" "$3" | iconv -f UTF-8 -t UTF-16LE; } >"$target"; fi' >"$f/bin/bootctl"
chmod +x "$f/gc34x" "$f/bin/"{bootctl,systemctl,uname,modinfo}
box=(bwrap --new-session --unshare-all --die-with-parent --clearenv --uid 0 --gid 0
    --ro-bind /usr /usr --symlink usr/lib /lib --symlink usr/lib /lib64 --symlink usr/bin /bin
    --dev /dev --proc /proc --ro-bind "$f/proc/cmdline" /proc/cmdline --ro-bind "$f/proc/sys/kernel/random/boot_id" /proc/sys/kernel/random/boot_id
    --bind "$f/sys" /sys --bind "$f/run" /run --bind "$f/boot" /boot --bind "$f/state" /var/lib
    --ro-bind /usr/bin /tools --ro-bind "$f/bin" /usr/bin --tmpfs /usr/local --tmpfs /usr/share
    --ro-bind "$f/boot/EFI/limine/limine_x64.efi" /usr/share/limine/BOOTX64.EFI
    --ro-bind "$PWD/systemd/gc34x-init.service" /etc/systemd/system/gc34x-init.service
    --ro-bind "$PWD/systemd/gc34x-generator" /usr/local/lib/systemd/system-generators/gc34x-generator
    --ro-bind "$f/gc34x" /usr/local/sbin/gc34x --ro-bind "$PWD/src/gc34x-boot" /helper)
run() { "${box[@]}" /usr/bin/bash -p /helper "$@"; }
refuse() { if run "$1" >"$f/err" 2>&1; then echo "Expected $1 to be refused"; exit 1; fi; }
run preview
mkdir -p "$f/run/early"
"${box[@]}" /usr/local/lib/systemd/system-generators/gc34x-generator /run/normal /run/early /run/late
[[ -z $(ls -A "$f/run/early") ]]
touch "$entry"; refuse once; rm "$entry"
touch "$f/sys/deny"; refuse once; cmp "$f/original" "$f/boot/limine.conf"
rm "$f/sys/deny"; run undo
run once
run status | grep -Fx 'Next selection: gc34x-gen4'
cmp -n "$(stat -c %s "$f/original")" "$f/original" "$f/boot/limine.conf"
refuse once; refuse promote
run undo
cmp "$f/original" "$f/boot/limine.conf"
[[ ! -e $entry ]]
run once
# Simulate selection by the firmware and the runtime trigger, not a real boot.
rm "$entry"
awk '/^  cmdline: .*gc34x.enable=1/ {print substr($0,12)}' "$f/boot/limine.conf" >"$f/proc/cmdline"
grep -Fq "$normal gc34x.enable=1 " "$f/proc/cmdline"
"${box[@]}" /usr/local/lib/systemd/system-generators/gc34x-generator /run/normal /run/early /run/late
for unit in ollama display-manager greetd nvidia-persistenced nvidia-powerd; do
    grep -qx 'Requires=gc34x-init.service' "$f/run/early/$unit.service.d/80-gc34x.conf"
done
refuse promote
cp "$f/proc/sys/kernel/random/boot_id" "$f/run/gc34x/ready"
run promote
grep -qx 'default_entry: gc34x-gen4' "$f/boot/limine.conf"
run undo
cmp "$f/original" "$f/boot/limine.conf"
run once
printf '# third-party change\n' >>"$f/boot/limine.conf"
refuse undo
[[ ! -e $entry ]]
grep -q '^# third-party change' "$f/boot/limine.conf"
echo 'PASS: Limine, EFI request, client ordering, explicit promotion and undo (synthetic only)'
