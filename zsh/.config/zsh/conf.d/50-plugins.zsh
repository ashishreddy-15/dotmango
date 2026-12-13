# Optional plugins & CLI integrations (zero overhead when not installed)

_zsh_plugin_dirs=(
    /usr/share/zsh/plugins
    "${XDG_DATA_HOME:-$HOME/.local/share}/zsh/plugins"
)

_source_zsh_plugin() {
    local name=$1 file=$2 dir
    for dir in "${_zsh_plugin_dirs[@]}"; do
        if [[ -r "$dir/$name/$file" ]]; then
            source "$dir/$name/$file"
            return 0
        fi
    done
    return 1
}

# fzf keybindings & completion
if (( $+commands[fzf] )); then
    _fzf_cache="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/fzf.zsh"
    if [[ ! -f $_fzf_cache || $commands[fzf] -nt $_fzf_cache ]]; then
        if fzf --zsh > "$_fzf_cache" 2>/dev/null; then
            zcompile -R -- "$_fzf_cache" 2>/dev/null
        else
            rm -f -- "$_fzf_cache"
        fi
    fi
    if [[ -r $_fzf_cache ]]; then
        source "$_fzf_cache"
    else
        [[ -r /usr/share/fzf/key-bindings.zsh ]] && source /usr/share/fzf/key-bindings.zsh
        [[ -r /usr/share/fzf/completion.zsh ]]   && source /usr/share/fzf/completion.zsh
    fi
    unset _fzf_cache
fi

# zoxide smart cd (cached init script)
if (( $+commands[zoxide] )); then
    _zoxide_cache="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zoxide.zsh"
    if [[ ! -f $_zoxide_cache || $commands[zoxide] -nt $_zoxide_cache ]]; then
        zoxide init zsh > "$_zoxide_cache" 2>/dev/null && zcompile -R -- "$_zoxide_cache" 2>/dev/null
    fi
    [[ -r $_zoxide_cache ]] && source "$_zoxide_cache"
    unset _zoxide_cache
fi

# zsh-autosuggestions (async + capped buffer so paste/long lines never lag)
ZSH_AUTOSUGGEST_USE_ASYNC=1
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=20
ZSH_AUTOSUGGEST_MANUAL_REBIND=1
ZSH_AUTOSUGGEST_STRATEGY=(history completion)
ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=8'
_source_zsh_plugin zsh-autosuggestions zsh-autosuggestions.zsh

# Syntax highlighting (must be sourced last; cap length to avoid paste lag)
ZSH_HIGHLIGHT_MAXLENGTH=512
_source_zsh_plugin fast-syntax-highlighting fast-syntax-highlighting.plugin.zsh || \
    _source_zsh_plugin zsh-syntax-highlighting zsh-syntax-highlighting.zsh

unset _zsh_plugin_dirs
unfunction _source_zsh_plugin
