#!/usr/bin/bash -p
# Installs inert files only. Does not select a boot, enable a service, load a
# module, call a package manager, or touch the live PCI hierarchy.
set -euo pipefail
export PATH=/usr/bin:/bin LC_ALL=C
umask 022
cd "$(dirname "$0")"
fail() { echo "STOP: $*" >&2; exit 1; }
root=''
if [[ $# == 3 && $2 == --destdir && $EUID != 0 ]]; then
    root=$(realpath -e "$3")
    [[ $root != / && -d $root && -O $root ]] || fail 'need your own staging directory'
else
    [[ $# == 1 && $EUID == 0 ]] || fail 'expected: sudo ./install.sh install|remove'
fi
lib=$root/usr/local/lib/gc34x
manifest=$lib/installed.sha256
src=(build/port-watch build/idle-check src/gc34x src/gc34x-boot systemd/gc34x-generator systemd/gc34x-init.service)
dst=("$lib/port-watch" "$lib/idle-check" "$root/usr/local/sbin/gc34x" "$root/usr/local/sbin/gc34x-boot"
     "$root/usr/local/lib/systemd/system-generators/gc34x-generator" "$root/etc/systemd/system/gc34x-init.service")
case $1 in
    install)
        [[ ! -e $lib && ! -L $lib ]] || fail 'existing installation; undo boot selection and remove before upgrading'
        for i in "${!src[@]}"; do
            [[ -f ${src[i]} && ! -L ${src[i]} ]] || fail "missing or symlinked ${src[i]}; build first"
            [[ ! -e ${dst[i]} && ! -L ${dst[i]} ]] || fail "will not replace ${dst[i]}"
        done
        mkdir -p "$root/usr/local/lib/gc34x" "$root/usr/local/sbin" "$root/usr/local/lib/systemd/system-generators" "$root/etc/systemd/system"
        installed=()
        cleanup() {
            for file in "${installed[@]}"; do rm -f -- "$file"; done
            rm -f -- "$manifest"; rmdir "$lib" || true
        }
        trap cleanup EXIT
        for i in "${!src[@]}"; do
            mode=0755; if [[ ${src[i]} == *.service ]]; then mode=0644; fi
            install -m "$mode" "${src[i]}" "${dst[i]}"
            installed+=("${dst[i]}")
            cmp "${src[i]}" "${dst[i]}"
        done
        sha256sum -- "${dst[@]}" >"$manifest"
        if [[ -z $root ]]; then systemd-analyze verify --man=no "${dst[5]}"; fi
        trap - EXIT
        echo 'Installed. No boot changes, service activation or daemon reload.'
        ;;
    remove)
        if [[ -z $root ]]; then
            [[ " $(</proc/cmdline) " != *' gc34x.enable=1 '* ]] || fail 'return to an ordinary boot first'
            [[ ! -e /var/lib/gc34x-boot && ! -e /etc/limine-entry-tool.d/00-gc34x.conf ]] || fail 'run gc34x-boot undo first'
            if [[ -e /boot/limine.conf ]] && grep -Eq 'gc34x-gen4|gc34x\.enable=1' /boot/limine.conf; then fail 'remove the diagnostic entry first'; fi
        fi
        [[ -f $manifest && ! -L $manifest ]] || fail 'no installation manifest'
        sha256sum -- "${dst[@]}" | cmp -s - "$manifest" || fail 'files changed; review rather than deleting them'
        rm -- "${dst[@]}" "$manifest"
        rmdir "$lib"
        echo 'Removed only the integration files. Backups and logs left alone.'
        ;;
    *) fail 'expected install or remove' ;;
esac
