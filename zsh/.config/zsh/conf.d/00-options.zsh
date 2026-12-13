# Core shell options and history behavior

_zsh_state="${XDG_STATE_HOME:-$HOME/.local/state}/zsh"
_zsh_cache="${XDG_CACHE_HOME:-$HOME/.cache}/zsh"
[[ -d $_zsh_state ]] || mkdir -p -- "$_zsh_state"
[[ -d $_zsh_cache ]] || mkdir -p -- "$_zsh_cache"

# History
HISTFILE="$_zsh_state/history"
HISTSIZE=50000
SAVEHIST=50000

setopt EXTENDED_HISTORY       # Record timestamp and duration
setopt HIST_EXPIRE_DUPS_FIRST # Expire duplicates first when trimming
setopt HIST_IGNORE_DUPS       # Ignore consecutive duplicate commands
setopt HIST_IGNORE_ALL_DUPS   # Remove older duplicate entries
setopt HIST_FIND_NO_DUPS      # Skip duplicates during history search
setopt HIST_IGNORE_SPACE      # Prefix with space to omit from history
setopt HIST_REDUCE_BLANKS     # Strip superfluous whitespace
setopt HIST_VERIFY            # Preview history expansions before running
setopt SHARE_HISTORY          # Share history across concurrent Foot windows

# Navigation & ergonomics
setopt AUTO_CD                # Type a directory path to cd into it
setopt AUTO_PUSHD             # Push previous directories onto the stack
setopt PUSHD_IGNORE_DUPS      # Don't push duplicate directories
setopt PUSHD_SILENT           # Don't print directory stack after pushd/popd
setopt INTERACTIVE_COMMENTS   # Allow # comments in interactive commands
setopt EXTENDED_GLOB          # Powerful globbing (#, ~, ^)
setopt NO_BEEP                # Silence terminal bell
setopt NO_FLOW_CONTROL        # Free Ctrl+S / Ctrl+Q for shell/editor use
setopt COMPLETE_IN_WORD       # Complete from both ends of a word
setopt ALWAYS_TO_END          # Move cursor to end after completion

# Stop Ctrl+W / Alt+Backspace at path separators
WORDCHARS='*?_-.[]~=&;!#$%^(){}<>'

unset _zsh_state _zsh_cache
