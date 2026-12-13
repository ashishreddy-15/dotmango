# Keybindings tailored for Foot / Wayland terminals

bindkey -e
KEYTIMEOUT=1

# Ensure terminal is in application mode during zle for reliable terminfo keys
if (( ${+terminfo[smkx]} && ${+terminfo[rmkx]} )); then
    _zle_app_mode_start() { echoti smkx }
    _zle_app_mode_stop()  { echoti rmkx }
    autoload -Uz add-zle-hook-widget
    add-zle-hook-widget zle-line-init _zle_app_mode_start
    add-zle-hook-widget zle-line-finish _zle_app_mode_stop
fi

# Prefix-based history search on Up / Down
autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
zle -N up-line-or-beginning-search
zle -N down-line-or-beginning-search

[[ -n ${terminfo[kcuu1]:-} ]] && bindkey "${terminfo[kcuu1]}" up-line-or-beginning-search
[[ -n ${terminfo[kcud1]:-} ]] && bindkey "${terminfo[kcud1]}" down-line-or-beginning-search
bindkey '^[[A' up-line-or-beginning-search
bindkey '^[[B' down-line-or-beginning-search

# Navigation & editing
[[ -n ${terminfo[khome]:-} ]] && bindkey "${terminfo[khome]}" beginning-of-line
[[ -n ${terminfo[kend]:-}  ]] && bindkey "${terminfo[kend]}"  end-of-line
[[ -n ${terminfo[kdch1]:-} ]] && bindkey "${terminfo[kdch1]}" delete-char
[[ -n ${terminfo[kbs]:-}   ]] && bindkey "${terminfo[kbs]}"   backward-delete-char
[[ -n ${terminfo[kcbt]:-}  ]] && bindkey -M menuselect "${terminfo[kcbt]}" reverse-menu-complete

bindkey '^[[H'  beginning-of-line
bindkey '^[[F'  end-of-line
bindkey '^[[3~' delete-char

# Word movement and deletion (Foot / xterm sequences)
bindkey '^[[1;5C' forward-word      # Ctrl+Right
bindkey '^[[1;5D' backward-word     # Ctrl+Left
bindkey '^[[3;5~' kill-word         # Ctrl+Delete
bindkey '^H'      backward-kill-word # Ctrl+Backspace
bindkey '^[[127;5u' backward-kill-word
bindkey '^[^?'    backward-kill-word # Alt+Backspace

# Reverse history search
bindkey '^R' history-incremental-pattern-search-backward

# Edit current command line in $EDITOR (Ctrl+X Ctrl+E)
autoload -Uz edit-command-line
zle -N edit-command-line
bindkey '^X^E' edit-command-line
