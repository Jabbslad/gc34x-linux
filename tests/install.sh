#!/usr/bin/bash
# The installer is tested without root and without a CUDA SDK.
set -euo pipefail
cd "$(dirname "$0")/.."
(( EUID != 0 )) || exit 1
f=$(mktemp -d)
trap 'rm -rf -- "$f"' EXIT
mkdir -p "$f/source/build" "$f/root/usr/local/sbin"
cp -R install.sh src systemd "$f/source/"
cp build/port-watch "$f/source/build/"
# Inert stand-in: make test on non-NVIDIA machines never runs this helper.
cp /usr/bin/false "$f/source/build/idle-check"
action() { bash "$f/source/install.sh" "$1" --destdir "$f/root"; }
printf 'keep\n' >"$f/root/usr/local/sbin/gc34x"
if action install 2>/dev/null; then exit 1;fi
grep -qx keep "$f/root/usr/local/sbin/gc34x"
unlink "$f/root/usr/local/sbin/gc34x"
action install
test -x "$f/root/usr/local/sbin/gc34x-boot"
test ! -e "$f/root/boot"
if action install 2>/dev/null; then exit 1;fi
printf '# local change\n' >>"$f/root/usr/local/sbin/gc34x"
if action remove 2>/dev/null; then exit 1;fi
if action upgrade 2>/dev/null; then exit 1;fi
grep -qx '# local change' "$f/root/usr/local/sbin/gc34x"
cp src/gc34x "$f/root/usr/local/sbin/gc34x"
lib=$f/root/usr/local/lib/gc34x
manifest=$lib/installed.sha256
cp "$manifest" "$f/original.sha256"
printf '# incompatible\n' >>"$f/source/systemd/gc34x-init.service"
if action upgrade 2>/dev/null; then exit 1; fi
cp systemd/gc34x-init.service "$f/source/systemd/"
printf '# incompatible boot action\n' >>"$f/source/src/gc34x-boot"
if action upgrade 2>/dev/null; then exit 1; fi
awk '{print} /^platform\(\) \{$/ {print "    # new module check"}' src/gc34x-boot >"$f/source/src/gc34x-boot"
if flock "$f/root/run/lock/boot-partition.lock" bash "$f/source/install.sh" upgrade --destdir "$f/root" 2>/dev/null; then exit 1; fi
if flock "$f/root/run/rog-xg-mobile-init.lock" bash "$f/source/install.sh" upgrade --destdir "$f/root" 2>/dev/null; then exit 1; fi
[[ ! -e $f/root/var/lib/gc34x-upgrades ]]
# Force a late failure after the new script and helpers have been renamed.
printf '# updated\n' >>"$f/source/src/gc34x"
printf '# updated\n' >>"$f/source/systemd/gc34x-generator"
cp /usr/bin/true "$f/source/build/idle-check"
generators=$f/root/usr/local/lib/systemd/system-generators
chmod 0555 "$generators"
if action upgrade >"$f/log" 2>&1; then exit 1; fi
chmod 0755 "$generators"
grep -Fxq 'Previous installation restored.' "$f/log"
cmp "$f/original.sha256" "$manifest"
sha256sum --quiet --check "$manifest"
# Existing boot state must be left alone, even for an integrated entry.
mkdir -p "$f/root/boot" "$f/root/var/lib/gc34x-boot"
printf 'unchanged\n' >"$f/root/boot/limine.conf"
action upgrade | tee "$f/log"
backup=$(awk '/^Verified backup: /{print $3}' "$f/log")
[[ -d $backup && $(stat -c %a "$backup") == 700 ]]
cmp "$f/original.sha256" "$backup/installed.sha256"
cmp src/gc34x "$backup/gc34x"
cmp src/gc34x-boot "$backup/gc34x-boot"
cmp "$f/source/src/gc34x-boot" "$f/root/usr/local/sbin/gc34x-boot"
cmp /usr/bin/false "$backup/idle-check"
cmp "$f/source/src/gc34x" "$f/root/usr/local/sbin/gc34x"
cmp /usr/bin/true "$lib/idle-check"
cmp "$f/source/systemd/gc34x-generator" "$generators/gc34x-generator"
grep -Fxq unchanged "$f/root/boot/limine.conf"
sha256sum --quiet --check "$manifest"
action remove
test ! -e "$f/root/usr/local/sbin/gc34x"
echo 'PASS: install, upgrade, backup, rollback and drift-safe removal in a temporary directory'
