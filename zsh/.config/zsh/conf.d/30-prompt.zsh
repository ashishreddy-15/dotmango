# Zero-lag native prompt with async git status and Foot OSC 7/133 integration

setopt PROMPT_SUBST
zmodload zsh/datetime

typeset -g _prompt_cmd_start=0
typeset -g _prompt_duration=""
typeset -g _prompt_git_info=""
typeset -g _prompt_git_pwd=""
typeset -g _prompt_git_fd=""

_prompt_git_callback() {
    local fd=$1
    local line=""
    if IFS= read -r -u "$fd" line 2>/dev/null; then
        _prompt_git_info="$line"
    else
        _prompt_git_info=""
    fi
    zle -F "$fd" 2>/dev/null
    { exec {fd}<&-; } 2>/dev/null
    _prompt_git_fd=""
    zle && zle reset-prompt
}

_prompt_git_async() {
    if [[ -n $_prompt_git_fd ]]; then
        zle -F "$_prompt_git_fd" 2>/dev/null
        { exec {_prompt_git_fd}<&-; } 2>/dev/null
        _prompt_git_fd=""
    fi

    if [[ $PWD != $_prompt_git_pwd ]]; then
        _prompt_git_info=""
        _prompt_git_pwd=$PWD
    fi

    (( $+commands[git] )) || { _prompt_git_info=""; return }

    exec {_prompt_git_fd}< <(
        local branch dirty=""
        branch=$(git symbolic-ref --short HEAD 2>/dev/null || git rev-parse --short HEAD 2>/dev/null) || exit 0
        if [[ -n $(git status --porcelain --ignore-submodules -uno 2>/dev/null) ]]; then
            dirty="%F{3}*%f"
        fi
        printf '%%F{8}%s%%f%s\n' "${branch//\%/%%}" "$dirty"
    )
    zle -F "$_prompt_git_fd" _prompt_git_callback
}

_prompt_preexec() {
    _prompt_cmd_start=$EPOCHSECONDS
    [[ -n ${TERM:-} ]] && printf '\e]133;C\e\\'
}

_prompt_precmd() {
    local last_status=$?

    # Command duration (only show if >= 2s)
    if (( _prompt_cmd_start > 0 )); then
        local elapsed=$(( EPOCHSECONDS - _prompt_cmd_start ))
        _prompt_cmd_start=0
        if (( elapsed >= 60 )); then
            _prompt_duration="$(( elapsed / 60 ))m$(( elapsed % 60 ))s"
        elif (( elapsed >= 2 )); then
            _prompt_duration="${elapsed}s"
        else
            _prompt_duration=""
        fi
    else
        _prompt_duration=""
    fi

    # Foot / terminal OSC 133 (command status) and OSC 7 (working directory)
    if [[ -t 1 ]]; then
        printf '\e]133;D;%s\e\\' "$last_status"
        printf '\e]7;file://%s%s\e\\' "${HOST:-localhost}" "${PWD// /%20}"
        _prompt_git_async
    fi
}

autoload -Uz add-zsh-hook
add-zsh-hook preexec _prompt_preexec
add-zsh-hook precmd _prompt_precmd

# Carbon & Pewter ANSI-mapped prompt (adapts cleanly to Foot dark & light themes)
PROMPT=$'%{\e]133;A\e\\%}%F{4}%(4~|.../%3~|%~)%f %(?.%F{8}.%F{1})›%f '
RPROMPT='${_prompt_git_info}${${_prompt_git_info:+${_prompt_duration:+  }}}%F{8}${_prompt_duration}%f'
