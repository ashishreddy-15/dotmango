#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

usage() {
    echo "Usage: ./network-tune.sh [--test] [--device INTERFACE]"
    echo "Rank public DNS servers. Choose a provider by number and reconnect with a random MAC."
    echo "--test only benchmarks DNS. Missing packages are installed with pacman."
}

test_only=false
device=
while (( $# )); do
    case $1 in
        --test) test_only=true ;;
        --device) [[ -n ${2:-} && $2 != -* ]] || { usage >&2; exit 2; }; device=$2; shift ;;
        -h|--help) usage; exit ;;
        *) usage >&2; exit 2 ;;
    esac
    shift
done

accent= good= warn= reset=
if [[ -t 1 && ${TERM:-dumb} != dumb && ! -v NO_COLOR ]]; then
    accent=$'\e[1;36m' good=$'\e[32m' warn=$'\e[33m' reset=$'\e[0m'
fi
say() { printf '%s%s%s\n' "$1" "$2" "$reset"; }
fail() { say "$warn" "$1" >&2; exit 1; }

packages=()
command -v dig >/dev/null || packages+=(bind)
if ! "$test_only"; then
    command -v nmcli >/dev/null || packages+=(networkmanager)
fi
if ! "$test_only" || [[ -n $device ]]; then
    command -v ip >/dev/null || packages+=(iproute2)
fi
if (( ${#packages[@]} )); then
    command -v pacman >/dev/null || fail "Package installation requires Arch Linux and pacman."
    elevate=()
    if (( EUID )); then elevate=(sudo); fi
    "${elevate[@]}" pacman -S --needed "${packages[@]}"
fi

if ! "$test_only" || [[ -n $device ]]; then
    if [[ -z $device ]]; then
        device=$(ip -4 route get 1.1.1.1 | awk '{for(i=1;i<NF;i++) if ($i=="dev") {print $(i+1); exit}}')
    fi
    [[ -n $device && -d /sys/class/net/$device ]] || fail "Choose a connected interface with --device."
    source_ip=$(ip -4 -o addr show dev "$device" scope global | awk 'NR==1 {print $4}')
    [[ -n $source_ip ]] || fail "No IPv4 address on $device."
fi
if ! "$test_only"; then
    kind=$(nmcli -g GENERAL.TYPE device show "$device")
    case $kind in
        wifi) mac_key=802-11-wireless.cloned-mac-address ;;
        ethernet) mac_key=802-3-ethernet.cloned-mac-address ;;
        *) fail "Route uses $device ($kind). Choose a connected Wi-Fi or Ethernet interface with --device." ;;
    esac
    active_uuid() { nmcli -g GENERAL.CON-UUID device show "$device"; }
    uuid=$(active_uuid)
    [[ $uuid =~ ^[[:xdigit:]-]{36}$ ]] || fail "No active NetworkManager profile on $device."
fi

names=(Cloudflare Google Quad9 OpenDNS)
servers=(1.1.1.1 8.8.8.8 9.9.9.9 208.67.222.222)
domains=(example.com wikipedia.org kernel.org mozilla.org archlinux.org)
declare -A times=()
bind_args=()
if [[ -n ${source_ip:-} ]]; then bind_args=(-b "${source_ip%/*}"); fi
say "$accent" "Testing IPv4 DNS${device:+ on $device} · five queries per server"
completed=0
total=$(( ${#domains[@]} * ${#servers[@]} ))
for domain in "${domains[@]}"; do
    for i in "${!servers[@]}"; do
        if [[ -t 1 ]]; then
            printf '\r%sTesting DNS%s  %2d/%d complete  %-12s' "$accent" "$reset" "$completed" "$total" "${names[i]}"
        fi
        if result=$(dig -r "${bind_args[@]}" "@${servers[i]}" "$domain" A +tries=1 +time=2 +noall +comments +answer +stats); then
            ms=$(awk '/status: NOERROR,/ {ok=1} $4=="A" {answer=1} /Query time:/ {ms=$4} END {if(ok && answer && ms ~ /^[0-9]+$/) print ms}' <<< "$result")
            if [[ -n $ms ]]; then times[$i]+="$ms "; fi
        fi
        (( completed += 1 ))
    done
done
if [[ -t 1 ]]; then
    printf '\r%sTesting DNS%s  %2d/%d complete              \n' "$accent" "$reset" "$completed" "$total"
fi

printf '%-3s %-13s %-16s %-10s %s\n' '#' Provider Server Replies Median
winner=-1
best=0
eligible=()
for i in "${!servers[@]}"; do
    read -ra samples <<< "${times[$i]:-}"
    median=—
    if (( ${#samples[@]} == 5 )); then
        median=$(printf '%s\n' "${samples[@]}" | sort -n | sed -n '3p')
        if (( winner < 0 || median < best )); then winner=$i; best=$median; fi
        eligible[i]=yes
        median+=" ms"
    fi
    printf '%-3s %-13s %-16s %-10s %s\n' "$(( i + 1 ))" "${names[i]}" "${servers[i]}" "${#samples[@]}/5" "$median"
done
(( winner >= 0 )) || fail "No server answered all five queries. DNS settings were left alone."
say "$good" "Fastest: ${names[winner]} · $best ms median"
"$test_only" && exit 0

while true; do
    printf 'Choose a provider [1–%d] or q to quit: ' "${#servers[@]}"
    if ! IFS= read -r choice || [[ $choice == [qQ] ]]; then
        echo "Cancelled."
        exit 0
    fi
    if [[ $choice =~ ^[1-9]$ ]] && [[ ${eligible[choice-1]:-} == yes ]]; then
        break
    fi
    say "$warn" "Enter the number of a provider with 5/5 replies."
done
dns=${servers[choice-1]}
say "$good" "Selected ${names[choice-1]} ($dns)"

[[ $(active_uuid) == "$uuid" ]] || fail "The active connection changed during testing. Run again."
keys=(ipv4.dns ipv4.ignore-auto-dns ipv6.ignore-auto-dns "$mac_key")
restore=()
for key in "${keys[@]}"; do
    value=$(nmcli -e no -g "$key" connection show uuid "$uuid")
    restore+=("$key" "$value")
done
old_mac=$(<"/sys/class/net/$device/address")
say "$warn" "Reconnecting $device to apply the random MAC. Connectivity will pause briefly."
nmcli connection modify uuid "$uuid" ipv4.dns "$dns" ipv4.ignore-auto-dns yes ipv6.ignore-auto-dns yes "$mac_key" random
if nmcli --wait 60 connection up uuid "$uuid" ifname "$device" &&
    [[ $(<"/sys/class/net/$device/address") != "$old_mac" ]] &&
    [[ $(nmcli -g IP4.DNS device show "$device") == "$dns" ]]; then
    say "$good" "$device connected · DNS $dns · MAC $(<"/sys/class/net/$device/address")"
else
    say "$warn" "Could not verify the new settings. Restoring the previous profile."
    nmcli connection modify uuid "$uuid" "${restore[@]}"
    nmcli --wait 60 connection up uuid "$uuid" ifname "$device"
    exit 1
fi
