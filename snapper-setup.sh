#!/usr/bin/env bash
set -Eeuo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077

die() { printf 'Snapper: %s\n' "$*" >&2; exit 1; }
exact() { findmnt -n --mountpoint "$1" -o "$2"; }
helper=/usr/local/sbin/dotmango-snapper-backup
archive=/.bootbackup/boot.tar

check_boot() {
    [[ $(exact /boot FSTYPE) == vfat &&
       $(exact /boot UUID) == D794-756D &&
       -s /boot/EFI/Linux/arch-linux.efi ]] ||
        die 'Expected the EFI partition D794-756D mounted at /boot with arch-linux.efi.'
}

capture() {
    check_boot
    [[ $(exact / FSROOT) == /@ ]] || die 'Expected root subvolume @.'
    [[ ! -L /.bootbackup ]] || die 'Unexpected /.bootbackup symlink.'
    install -d -m 0700 /.bootbackup
    local stage
    stage=$(mktemp /.bootbackup/.boot.XXXXXX)
    (
        trap 'rm -f -- "$stage"' EXIT
        tar --one-file-system -cf "$stage" -C /boot .
        tar -df "$stage" -C /boot
        check_boot
        sync "$stage"
        mv -fT -- "$stage" "$archive"
        sync -f /.bootbackup
    )
}

check_snapshots() {
    [[ $(exact "$1" FSROOT) == "/$2" &&
       $(exact "$1" UUID) == "$(exact / UUID)" ]] ||
        die "Expected $2 mounted at $1."
}

(( EUID == 0 )) || die 'Run with sudo on the Arch host.'
case "${1:-}" in
    hook)
        [[ $0 == "$helper" ]] || die 'Use the installed helper.'
        check_snapshots /.snapshots @snapshots
        capture
        exit
        ;;
    checkpoint)
        [[ $0 == "$helper" ]] || die 'Use the installed helper.'
        check_snapshots /.snapshots @snapshots
        dbpath=$(pacman-conf DBPath)
        lock=${dbpath%/}/db.lck
        (set -o noclobber; printf '%s\n' "$$" > "$lock") ||
            die "Package database is locked at $lock."
        trap 'rm -f -- "$lock"' EXIT
        trap 'exit 130' INT
        trap 'exit 143' TERM
        capture
        snapper -c root create --read-only --cleanup-algorithm number \
            --description 'Manual EFI recovery checkpoint' --print-number
        exit
        ;;
    --check|--apply) ;;
    *) die 'Usage: sudo ./snapper-setup.sh --check | --apply' ;;
esac
(( $# == 1 )) || die 'Expected exactly one option.'
[[ $(. /etc/os-release; printf '%s' "$ID") == arch ]] || die 'Expected Arch Linux.'
uuid=$(exact / UUID)
[[ -n $uuid && $(exact / FSTYPE) == btrfs && $(exact / FSROOT) == /@ &&
    $(exact /home FSROOT) == /@home && $(exact /home UUID) == "$uuid" ]] ||
    die 'Expected @ and @home on the same Btrfs filesystem.'
[[ $(findmnt --fstab --mountpoint /boot -n -o SOURCE) == UUID=D794-756D ]] ||
    die 'Expected EFI UUID D794-756D in fstab.'
check_boot

state=/var/lib/dotmango-snapper
hook=/etc/pacman.d/hooks/04-dotmango-efi-backup.hook
hook_contents() {
    cat <<'HOOK'
[Trigger]
Operation = Install
Operation = Upgrade
Operation = Remove
Type = Package
Target = *

[Action]
Description = Saving EFI files for the Snapper recovery checkpoint
When = PreTransaction
Exec = /usr/local/sbin/dotmango-snapper-backup hook
AbortOnFail
HOOK
}

preflight() {
    local config path subvol existing record
    for config in root home; do
        path=/.snapshots
        subvol=@snapshots
        if [[ $config == home ]]; then
            path=/home/.snapshots
            subvol=@home-snapshots
        fi
        record=$(awk -v path="$path" '$2 == path {print $1, $2, $3, $4, $5, $6}' /etc/fstab)
        if [[ -n $record && $record != "UUID=$uuid $path btrfs defaults,subvol=/$subvol 0 0" ]]; then
            die "Conflicting fstab entry for $path."
        fi
        if existing=$(exact "$path" FSROOT); then
            [[ $existing == "/$subvol" ]] || die "Unexpected mount at $path."
            check_snapshots "$path" "$subvol"
        fi
        if [[ ! -f $state/$config.managed && ( -e /etc/snapper/configs/$config || -e $path || -n $record ) ]]; then
            die "Existing unmanaged Snapper configuration or snapshot path for $config."
        fi
    done
    [[ ! -e $hook ]] || cmp -s "$hook" <(hook_contents) || die "Conflicting hook at $hook."
    [[ ! -e $helper || -f $state/setup.started ]] || die "Existing helper at $helper."
    for existing in /usr/share/libalpm/hooks/05-snap-pac-pre.hook /usr/share/libalpm/hooks/zz-snap-pac-post.hook; do
        [[ ! -e /etc/pacman.d/hooks/${existing##*/} ]] || die "Custom override for ${existing##*/}."
    done
}
preflight
if [[ $1 == --check ]]; then
    for package in snapper snap-pac; do
        pacman -Q "$package" || printf 'Missing package: %s\n' "$package"
    done
    printf 'Host layout and configuration checks passed.\n'
    exit
fi

read -r -p 'Type yes after testing the Arch USB and backing up important files independently: ' confirmed
[[ $confirmed == yes ]] || die 'Recovery prerequisites were not confirmed.'
exec 9>/run/dotmango-snapper-setup.lock
flock -n 9 || die 'Another setup process is running.'
preflight
install -d -m 0700 "$state"
touch "$state/setup.started"
step='mounting Btrfs top level'
top=$(mktemp -d /run/dotmango-snapper.XXXXXX)
cleanup() {
    local status=$?
    if mountpoint -q "$top"; then umount "$top" || :; fi
    rmdir "$top" || :
    if (( status )); then
        printf 'Setup stopped while %s. Saved configuration: %s. Bootstrap snapshot, if created: @dotmango-bootstrap.\n' "$step" "$state" >&2
    fi
}
trap cleanup EXIT
mount -o subvolid=5 "UUID=$uuid" "$top"
for subvol in root home; do
    name=@snapshots
    [[ $subvol == root ]] || name=@home-snapshots
    if [[ -e $top/$name && ! -f $state/$subvol.managed ]]; then
        die "Existing unmanaged subvolume $name."
    fi
done

step='installing packages'
if ! pacman -Q snapper snap-pac >/dev/null 2>&1; then
    if [[ ! -e $top/@dotmango-bootstrap ]]; then
        capture
        btrfs subvolume snapshot -r / "$top/@dotmango-bootstrap"
    fi
    btrfs property get -ts "$top/@dotmango-bootstrap" ro | grep -qx 'ro=true'
    [[ -s $top/@dotmango-bootstrap/.bootbackup/boot.tar ]] ||
        die 'Bootstrap snapshot has no EFI archive.'
    printf 'USB recovery checkpoint: @dotmango-bootstrap/.bootbackup/boot.tar\n'
    pacman -Syu --needed snapper snap-pac
fi
[[ -f /usr/share/libalpm/hooks/05-snap-pac-pre.hook &&
   -f /usr/share/libalpm/hooks/zz-snap-pac-post.hook ]] || die 'Unexpected snap-pac hook names.'
[[ -e $state/fstab.original ]] || cp /etc/fstab "$state/fstab.original"
[[ -e $state/snap-pac.ini.original ]] || cp /etc/snap-pac.ini "$state/snap-pac.ini.original"

configure() {
    local config=$1 base=$2 name=$3 path
    path=${base%/}/.snapshots
    touch "$state/$config.managed"
    if [[ ! -f /etc/snapper/configs/$config ]]; then
        snapper -c "$config" create-config "$base"
    fi
    if ! mountpoint -q "$path"; then
        if btrfs subvolume show "$path" >/dev/null 2>&1; then
            [[ -z $(find "$path" -mindepth 1 -maxdepth 1 -print -quit) ]] ||
                die "Generated snapshot subvolume at $path contains data."
            btrfs subvolume delete "$path"
        fi
        if [[ ! -e $top/$name ]]; then btrfs subvolume create "$top/$name"; fi
        btrfs subvolume show "$top/$name" >/dev/null
        install -d -m 0750 "$path"
        if ! findmnt --fstab --mountpoint "$path" >/dev/null; then
            printf 'UUID=%s %s btrfs defaults,subvol=/%s 0 0\n' "$uuid" "$path" "$name" >> /etc/fstab
        fi
        mount "$path"
    fi
    check_snapshots "$path" "$name"
    chmod 0750 "$path"
}

step='configuring snapshot mounts and retention'
configure root / @snapshots
configure home /home @home-snapshots
snapper -c root set-config TIMELINE_CREATE=no TIMELINE_CLEANUP=no NUMBER_CLEANUP=yes \
    NUMBER_LIMIT=20 NUMBER_LIMIT_IMPORTANT=10 ALLOW_USERS= ALLOW_GROUPS=
snapper -c home set-config TIMELINE_CREATE=yes TIMELINE_CLEANUP=yes \
    TIMELINE_LIMIT_HOURLY=8 TIMELINE_LIMIT_DAILY=7 TIMELINE_LIMIT_WEEKLY=4 \
    TIMELINE_LIMIT_MONTHLY=3 TIMELINE_LIMIT_QUARTERLY=0 TIMELINE_LIMIT_YEARLY=0 ALLOW_USERS= ALLOW_GROUPS=

step='installing hook and creating the baseline'
if [[ ! -f $state/snap-pac.managed ]]; then
    if [[ ! -e $state/snap-pac.ini.managed ]]; then
        if grep -Eq '^[[:space:]]*[[:alnum:]_]+[[:space:]]*=' /etc/snap-pac.ini; then
            die 'Active custom settings in /etc/snap-pac.ini. Review them before setup.'
        fi
        cat > "$state/snap-pac.ini.managed" <<'INI'
[root]
snapshot = True
important_packages = ["linux", "mkinitcpio", "systemd"]
[home]
snapshot = False
INI
    fi
    install -m 0644 "$state/snap-pac.ini.managed" /etc/snap-pac.ini
    touch "$state/snap-pac.managed"
fi
if ! cmp -s "$0" "$helper"; then install -m 0755 "$0" "$helper"; fi
if [[ ! -s $state/baseline ]]; then
    "$helper" checkpoint > "$state/baseline.pending"
    mv -T "$state/baseline.pending" "$state/baseline"
fi
printf 'Baseline snapshot: %s\n' "$(cat "$state/baseline")"
install -d -m 0755 /etc/pacman.d/hooks
hook_contents | install -m 0644 /dev/stdin "$hook"
systemctl daemon-reload
systemctl enable --now snapper-timeline.timer snapper-cleanup.timer
