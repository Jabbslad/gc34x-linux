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
cp src/gc34x "$f/root/usr/local/sbin/gc34x"
action remove
test ! -e "$f/root/usr/local/sbin/gc34x"
echo 'PASS: inert install and drift-safe uninstall in a temporary directory'
