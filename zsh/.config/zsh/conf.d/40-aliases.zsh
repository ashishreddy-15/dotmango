# Practical aliases and helper functions

# Listing (prefer eza if installed, otherwise GNU ls)
if (( $+commands[eza] )); then
    alias ls='eza --group-directories-first --icons=auto'
    alias ll='eza -lh --group-directories-first --icons=auto'
    alias la='eza -lha --group-directories-first --icons=auto'
    alias lt='eza --tree --level=2 --group-directories-first --icons=auto'
else
    alias ls='ls --color=auto --group-directories-first'
    alias ll='ls -lh --color=auto --group-directories-first'
    alias la='ls -lha --color=auto --group-directories-first'
fi

# Colored core utilities
alias grep='grep --color=auto'
alias diff='diff --color=auto'
alias ip='ip -color=auto'

# Safe defaults & quick navigation
alias cp='cp -i'
alias mv='mv -i'
alias mkdir='mkdir -p'
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'

# Arch / pacman shortcuts
if (( $+commands[pacman] )); then
    alias pacupg='sudo pacman -Syu'
    alias pacin='sudo pacman -S'
    alias pacss='sudo pacman -Ss'
    alias pacrem='sudo pacman -Rns'
    alias pacorph='pacman -Qtdq'
fi

# Git shortcuts
alias g='git'
alias gs='git status -sb'
alias gd='git diff'
alias gl='git log --oneline -n 20'
alias ga='git add'
alias gc='git commit'
alias gp='git push'

# Create directory and cd into it
mkcd() {
    mkdir -p -- "$1" && cd -- "$1"
}

# Extract common archive formats
extract() {
    [[ -f $1 ]] || { print -u2 "extract: '$1' is not a file"; return 1 }
    case $1 in
        *.tar.bz2|*.tbz2) tar xjf "$1" ;;
        *.tar.gz|*.tgz)   tar xzf "$1" ;;
        *.tar.xz|*.txz)   tar xJf "$1" ;;
        *.tar.zst)        tar --zstd -xf "$1" ;;
        *.tar)            tar xf "$1" ;;
        *.bz2)            bunzip2 "$1" ;;
        *.gz)             gunzip "$1" ;;
        *.xz)             unxz "$1" ;;
        *.zst)            unzstd "$1" ;;
        *.zip)            unzip "$1" ;;
        *.7z)             7z x "$1" ;;
        *.rar)            unrar x "$1" ;;
        *)                print -u2 "extract: unknown format '$1'"; return 1 ;;
    esac
}
