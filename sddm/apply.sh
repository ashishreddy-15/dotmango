#!/usr/bin/env bash
set -euo pipefail

package_dir=$(cd -- "$(dirname -- "$0")" && pwd)
theme_dir=/usr/share/sddm/themes/dotmango
config_dir=/etc/sddm.conf.d

if (( EUID != 0 )); then
    echo "Run this script with sudo to install the system greeter theme." >&2
    exit 1
fi

install -d -m 755 "$theme_dir" "$config_dir"
install -m 644 "$package_dir/dotmango/"{Main.qml,metadata.desktop} \
    "$package_dir/../fonts/"{MapleMono-NF-Regular.ttf,OFL.txt} "$theme_dir/"

config_tmp=$(mktemp "$config_dir/.dotmango.XXXXXXXX")
trap 'rm -f -- "$config_tmp"' EXIT
printf '[Theme]\nCurrent=dotmango\n' > "$config_tmp"
chmod 644 "$config_tmp"
mv -fT -- "$config_tmp" "$config_dir/90-dotmango.conf"
echo "Installed Dotmango for the next SDDM start."
