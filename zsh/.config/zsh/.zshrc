# Interactive Zsh configuration — tuned for minimal startup and zero typing lag.
[[ -o interactive ]] || return

# Compile a zsh file to .zwc bytecode when missing or stale
_zsh_compile() {
    local file=$1
    [[ -r $file ]] || return 0
    if [[ ! -f "${file}.zwc" || "$file" -nt "${file}.zwc" ]]; then
        zcompile -R -- "$file" 2>/dev/null
    fi
}

_zsh_compile "${ZDOTDIR:-$HOME/.config/zsh}/.zshrc"

# Load modular configuration files in order
for _conf in "${ZDOTDIR:-$HOME/.config/zsh}"/conf.d/*.zsh(N); do
    _zsh_compile "$_conf"
    source "$_conf"
done
unset _conf
unfunction _zsh_compile
