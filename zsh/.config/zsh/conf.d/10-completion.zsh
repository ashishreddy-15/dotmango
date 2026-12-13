# Fast cached completion system

autoload -Uz compinit

_zcompdump="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompdump"

# Regenerate zcompdump at most once every 24 hours; otherwise use -C to skip fpath scan
setopt LOCAL_OPTIONS EXTENDED_GLOB
if [[ -f "$_zcompdump"(#qNmh-24) ]]; then
    compinit -C -d "$_zcompdump"
else
    compinit -d "$_zcompdump"
    { zcompile -R -- "$_zcompdump" 2>/dev/null } &!
fi
unset _zcompdump

zmodload zsh/complist

# Populate LS_COLORS once for colored completion menus
if (( $+commands[dircolors] )) && [[ -z "${LS_COLORS:-}" ]]; then
    eval "$(dircolors -b)"
fi

# Completion behavior
zstyle ':completion:*' menu select
zstyle ':completion:*' use-cache on
zstyle ':completion:*' cache-path "${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompcache"

# Case-insensitive, partial-word, and substring matching
zstyle ':completion:*' matcher-list \
    'm:{a-zA-Z}={A-Za-z}' \
    'r:|[._-]=* r:|=*' \
    'l:|=* r:|=*'

zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
zstyle ':completion:*' group-name ''
zstyle ':completion:*:descriptions' format '%F{8}-- %d --%f'
zstyle ':completion:*:warnings' format '%F{1}-- no matches --%f'
zstyle ':completion:*' squeeze-slashes true
zstyle ':completion:*:cd:*' ignore-parents parent pwd

# Include hidden files in tab completion without enabling GLOB_DOTS globally
_comp_options+=(globdots)
