# dotmango

A keyboard-driven MangoWC desktop for Arch Linux. The Carbon & Pewter palette and bundled Maple Mono NF fonts tie together Waybar, Foot, Fuzzel, Mako, and Neovim.

![The laptop display with Waybar across the top and Foot and Neovim tiled side by side](screenshots/laptop-desktop.png)

*The 1920×1200 laptop panel running MangoWC. Neovim is open to this repo’s editor settings.*

## Desktop

Waybar shows occupied workspaces, the focused app, and a compact clock. Network, audio, and recording indicators appear when relevant. Click the clock or press <kbd>Super</kbd> + <kbd>I</kbd> to open Settings. Highlight **Wallpaper** and press **→** to switch wallpapers (`swaybg`) and adapt the Carbon & Pewter accent color across the desktop, or press <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>W</kbd> to cycle directly. Highlight **AI agent usage** and press **→** to open cached quotas for **agy** and **Codex** immediately from a background-refreshed cache (press **Ctrl+R** to force a refresh). Press **←** to go back one level or **Esc** to close Settings from any level. The notification bell opens the notification menu on left click, toggles Do Not Disturb on right click, and clears history on middle click.

![Fuzzel Settings menu showing Wi-Fi, Bluetooth, Do Not Disturb, night light, brightness, power, and sound](screenshots/laptop-settings.png)

*An earlier version of Settings on the laptop panel, cropped for readability.*

## Install

This setup targets an existing Arch installation with SDDM, NetworkManager, and PipeWire. Keep the repo at `~/dotmango` so the bundled fonts resolve, or change the font directory in [fonts.conf](fontconfig/.config/fontconfig/fonts.conf). Run the installer as your desktop user.

```bash
./setup.sh plan
./setup.sh install
```

`plan` previews packages and links. `install` runs a full Arch upgrade, installs the packages in [packages.txt](packages.txt), validates the configuration, and links it with GNU Stow. It also sets Nautilus as the directory handler and requests dark mode for GTK. Save your work before the upgrade, then log out or reboot and select **Mango** in SDDM.

| Command | When to use it |
| --- | --- |
| `./setup.sh link` | Apply all configs on an existing installation without upgrading packages or changing desktop preferences |
| `./setup.sh link waybar` | Link Waybar and its Mango and Fuzzel helpers |
| `./setup.sh validate` | Check installed packages, bundled fonts, shell syntax, and app configs |
| `./setup.sh configure` | Resume after package installation if configuration failed |

Stow links individual files into `~/.config` or `$XDG_CONFIG_HOME`. Edit the files in this repo and run `./setup.sh link` again after adding new files.

### SDDM login theme

The optional Qt 6 greeter uses the Carbon & Pewter palette and bundled Maple Mono NF. From the repository root, preview it in a window:

```sh
sddm-greeter-qt6 --test-mode --theme "$PWD/sddm/dotmango"
```

The greeter shows local time in 24-hour format and a localized date. Apply or update the theme system-wide with:

```sh
sudo ./sddm/apply.sh
```

The theme takes effect the next time SDDM starts. If `/etc/sddm.conf` sets `[Theme] Current`, update that setting too because it takes precedence.

## Shortcuts

| Keys | Action |
| --- | --- |
| Super + Enter / Space / E / W | Open Foot / launcher / Nautilus / Zen Browser |
| Super + I / V / X | Open Settings / clipboard history / power menu |
| Super + Shift + W | Cycle wallpaper and accent color |
| Super + 1–9 or 0 | Switch tags. Add Shift to move the focused window |
| Super + H/J/K/L or arrow keys | Focus in that direction. Add Shift to swap windows |
| Super + comma / period | Focus the display to the left / right. Add Shift to move the window there |
| Super + minus / equals | Adjust master tile width |
| Super + left / right drag | Move / resize a window |
| Super + Shift + Space | Toggle floating |
| Super + F / M / D | Fullscreen / maximize / overview |
| Super + Tab / mouse wheel | Switch to the previous tag / cycle tags |
| Super + S / Shift + Super + S | Toggle the scratchpad / minimize the focused window |
| Super + B / N | Toggle Waybar / restore the latest notification |
| Super + [ / ] | Lower / raise brightness on the focused display |
| Super + Q / R | Close the focused window / reload Mango |
| Super + Escape / Shift + Super + E | Lock / end the Mango session |
| Print / Shift + Print / Ctrl + Print | Copy a region / selected display / full desktop |

The hardware media keys control volume, playback, and brightness. See [Mango bindings](mango/.config/mango/bindings.conf) and [tag bindings](mango/.config/mango/tags.conf) for the full mapping.

## Customize

| Area | Configuration |
| --- | --- |
| Monitor layout and scaling | [Mango monitor rules](mango/.config/mango/monitors.conf) |
| Touchpad and pointer tuning | [Mango input settings](mango/.config/mango/input.conf) |
| Gaps, borders, and colors | [Mango appearance](mango/.config/mango/appearance.conf) |
| Bar widgets and styling | [Waybar config](waybar/.config/waybar/config.jsonc) · [Waybar CSS](waybar/.config/waybar/style.css) |
| Launcher and quick settings | [Fuzzel config](fuzzel/.config/fuzzel/fuzzel.ini) · [Fuzzel menus](fuzzel/.config/fuzzel/menus) |
| Notifications and OSD | [Mako config](mako/.config/mako/config) |
| Terminal and editor | [Foot config](foot/.config/foot/foot.ini) · [Neovim guide](nvim/.config/nvim/README.md) |
| Fonts and fallback families | [Fontconfig](fontconfig/.config/fontconfig/fonts.conf) · [Maple Mono NF license](fonts/OFL.txt) |
| Startup and idle behavior | [Session script](mango/.config/mango/session.sh) · [Idle script](mango/.config/mango/scripts/idle.sh) |
| Wallpapers and accent credits | [Wallpaper credits](wallpapers/CREDITS.md) · [Theme script](mango/.config/mango/scripts/theme.sh) |

The monitor rules place the 1920×1200 laptop panel (`eDP-1`) at the origin and the 2560×1440 HDMI display at x=1920, both at scale 1. The HDMI rule requests 100 Hz. Run `mmsg get all-monitors` inside Mango to check connector names and active modes. Update the HDMI offset if the laptop’s logical width changes, then press **Super + R**.

The brightness keys target the focused display. The laptop panel uses `brightnessctl`. External monitors use `ddcutil` and need DDC/CI enabled in the monitor’s menu and access to the corresponding `/dev/i2c-*` device.

The session starts Waybar, the MATE polkit agent, the clipboard, idle, and AI agent usage cache helpers. It also restores the active wallpaper (`swaybg` + OKLCH accent theme) and saved night light state. Run `./mango/.config/mango/scripts/theme.sh fetch` to download the curated Picture of the Year photographs into `wallpapers/`, or place custom images in `~/Pictures/Wallpapers`. The session locks after five minutes of inactivity, turns displays off after ten, and locks before sleep.

## Recovery and Qtile migration

Setup prints a run directory under `~/.local/state/dotmango` or `$XDG_STATE_HOME/dotmango`. Each run records its actions in `setup.log` and saves conflicting files under `backup/`. To restore the previous config, remove the Stow links, then copy the backed-up files to their original paths. For the default home layout, run this from the repo to remove the links.

```bash
stow --no-folding -D -t "$HOME" mango waybar foot fuzzel mako fontconfig gtk-3.0 gtk-4.0 swaylock nvim
```

To restore the previous GTK preference, run `gsettings set org.gnome.desktop.interface color-scheme "$(cat previous-color-scheme)"` from the install run directory. For session errors, check `journalctl --user -b` and `~/.local/share/sddm/wayland-session.log`.

If you’re switching from Qtile, test launching apps, sound, Wi-Fi, notifications, locking, and browser screen sharing in Mango first. You can check notifications, authentication, and the file manager from Foot.

```bash
notify-send 'Mango' 'Notifications are working'
pkexec /usr/bin/id
xdg-open "$HOME"
```

When you’re ready to retire Qtile, run `./setup.sh remove-qtile` from Mango. It removes the Qtile package and moves its config to the run backup. To restore Qtile, reinstall it with `sudo pacman -Syu qtile` and restore `backup/qtile`.
