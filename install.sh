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
    [[ $# == 1 && $EUID == 0 ]] || fail 'expected: sudo ./install.sh install|upgrade|remove'
fi
lib=$root/usr/local/lib/gc34x
manifest=$lib/installed.sha256
src=(build/port-watch build/idle-check src/gc34x src/gc34x-boot systemd/gc34x-generator systemd/gc34x-init.service)
dst=("$lib/port-watch" "$lib/idle-check" "$root/usr/local/sbin/gc34x" "$root/usr/local/sbin/gc34x-boot"
     "$root/usr/local/lib/systemd/system-generators/gc34x-generator" "$root/etc/systemd/system/gc34x-init.service")
check_installation() {
    local file mode
    for file in "${dst[@]}" "$manifest"; do
        mode=755
        if [[ $file == *.service || $file == "$manifest" ]]; then mode=644; fi
        [[ -f $file && ! -L $file && -O $file && $(stat -c %a "$file") == "$mode" ]] || fail "unexpected owner, mode or type: $file"
    done
    sha256sum -- "${dst[@]}" | cmp -s - "$manifest" || fail 'installed files changed; review before proceeding'
}
case $1 in
    install)
        [[ ! -e $lib && ! -L $lib ]] || fail 'existing installation; use upgrade for compatible runtime changes'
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
    upgrade)
        # Same boot contract only. Never change the menu, flags or unit.
        if [[ -n $root ]]; then mkdir -p "$root/run/lock" "$root/var/lib"; fi
        exec 9>>"$root/run/rog-xg-mobile-init.lock"
        flock -n 9 || fail 'initializer or another upgrade is running'
        if [[ -z $root ]]; then
            case $(systemctl show -p ActiveState --value gc34x-init.service) in
                failed|inactive) ;;
                *) fail 'upgrade only with the initializer failed or inactive' ;;
            esac
        fi
        check_installation
        for i in "${!src[@]}"; do
            [[ -f ${src[i]} && ! -L ${src[i]} ]] || fail "missing or symlinked ${src[i]}; build first"
        done
        cmp -s "${src[5]}" "${dst[5]}" || fail 'unit changed; use a clean reinstall'
        runtime=(2 0 1 4)
        if ! cmp -s "${src[3]}" "${dst[3]}"; then
            # Permit only changes inside the read-only platform preflight.
            # Exclude concurrent menu operations while replacing the helper.
            exec 8>>"$root/run/lock/boot-partition.lock"
            flock -n 8 || fail 'boot partition is busy'
            outside_platform() { awk '/^platform\(\) \{$/,/^}$/ {next} {print}' "$1"; }
            cmp -s <(outside_platform "${src[3]}") <(outside_platform "${dst[3]}") || fail 'boot contract changed; use a clean reinstall'
            runtime+=(3)
        fi
        # Publish the validating script first and the matching generator last.
        # Hard links retain the old inodes and require same-filesystem renames.
        targets=("$manifest")
        for i in "${runtime[@]}"; do targets+=("${dst[i]}"); done
        stage=$(mktemp -d "$lib/.upgrade.XXXXXXXX")
        committing=0
        rollback() {
            local rc=$? file name
            trap - EXIT INT TERM HUP
            if (( committing )); then
                for file in "${targets[@]}"; do
                    name=${file##*/}
                    [[ ! -e $stage/$name ]] || continue
                    mv -fT "$stage/old/$name" "$file" || fail "rollback incomplete; retain $stage and $backup"
                done
                check_installation
                echo 'Previous installation restored.' >&2
            fi
            rm -rf -- "$stage"
            exit "$rc"
        }
        trap rollback EXIT
        trap 'exit 1' INT TERM HUP
        mkdir "$stage/old"
        ln -- "${targets[@]}" "$stage/old/"
        for i in "${runtime[@]}"; do
            file=$stage/${dst[i]##*/}
            install -m 0755 "${src[i]}" "$file"
            cmp "${src[i]}" "$file"
        done
        bash -n "$stage/gc34x"
        bash -n "$stage/gc34x-generator"
        if [[ -e $stage/gc34x-boot ]]; then bash -n "$stage/gc34x-boot"; fi
        backups=$root/var/lib/gc34x-upgrades
        if [[ ! -e $backups ]]; then mkdir -m 0700 "$backups"; fi
        [[ -d $backups && ! -L $backups && -O $backups && $(stat -c %a "$backups") == 700 ]] || fail 'untrusted backup directory'
        backup=$(mktemp -d "$backups/$(date -u +%Y%m%dT%H%M%SZ).XXXXXXXX")
        cp -a -- "${dst[@]}" "$manifest" "$backup/"
        for file in "${dst[@]}" "$manifest"; do cmp "$file" "$backup/${file##*/}"; done
        sync "$backup"/* "$backup" "$backups"
        echo "Verified backup: $backup"
        check_installation
        # Reserve a staging name for the manifest before starting the transaction.
        : >"$stage/installed.sha256"
        committing=1
        for i in "${runtime[@]}"; do mv -fT "$stage/${dst[i]##*/}" "${dst[i]}"; done
        for i in "${!dst[@]}"; do cmp "${src[i]}" "${dst[i]}"; done
        sha256sum -- "${dst[@]}" >"$stage/installed.sha256"
        mv -fT "$stage/installed.sha256" "$manifest"
        check_installation
        sync "${targets[@]}" "$lib" "${dst[2]%/*}" "${dst[4]%/*}"
        committing=0
        echo 'Runtime upgraded for the next cold boot. No boot changes, service activation or daemon reload.'
        ;;
    remove)
        if [[ -z $root ]]; then
            [[ " $(</proc/cmdline) " != *' gc34x.enable=1 '* ]] || fail 'return to an ordinary boot first'
            [[ ! -e /var/lib/gc34x-boot && ! -e /etc/limine-entry-tool.d/00-gc34x.conf ]] || fail 'run gc34x-boot undo first'
            if [[ -e /boot/limine.conf ]] && grep -Eq 'gc34x-gen4|gc34x\.enable=1' /boot/limine.conf; then fail 'remove the diagnostic entry first'; fi
        fi
        check_installation
        rm -- "${dst[@]}" "$manifest"
        rmdir "$lib"
        echo 'Removed only the integration files. Backups and logs left alone.'
        ;;
    *) fail 'expected install, upgrade or remove' ;;
esac
