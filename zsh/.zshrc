## ~/.zshrc
#
# Startup rule: no external processes on the hot path. Init scripts of tools
# (fzf, zoxide) are cached in ~/.cache/zsh and regenerated only when the tool
# binary or this file changes. After editing other inputs: rm -rf ~/.cache/zsh
#
# Measure:  time zsh -i -c exit
# Profile:  ZPROF=1 zsh -i -c exit

[[ -n $ZPROF ]] && zmodload zsh/zprof

# Directory with the real files (this .zshrc is a symlink into the dotfiles repo).
_zdir=${${(%):-%x}:A:h}
_zcache=${XDG_CACHE_HOME:-$HOME/.cache}/zsh
[[ -d $_zcache ]] || mkdir -p -- $_zcache

# _zcache_init <name> <command...>: REPLY = path of the cached command output.
_zcache_init() {
    local file=$_zcache/$1.zsh bin=${commands[$2]}
    shift
    [[ -n $bin ]] || return 1
    if [[ ! -s $file || $bin -nt $file || $_zdir/.zshrc -nt $file ]]; then
        "$@" >| $file 2>/dev/null || return 1
        zcompile -- $file
    fi
    REPLY=$file
}


# Environment

export EDITOR=nvim
export VISUAL=nvim
export GPG_TTY=$TTY
export ANDROID_HOME=$HOME/Android/Sdk
export JAVA_HOME=$HOME/droid/jdk

typeset -U path PATH
path=(
    $ANDROID_HOME/cmdline-tools/latest/bin(N-/)
    $ANDROID_HOME/emulator(N-/)
    $ANDROID_HOME/platform-tools(N-/)
    $JAVA_HOME/bin(N-/)
    ~/.local/bin(N-/)
    ~/.npm-global/bin(N-/)
    ~/.cargo/bin(N-/)
    ~/.bun/bin(N-/)
    $path
)

# ssh-agent socket (systemd user unit).
if [[ -S ${XDG_RUNTIME_DIR:-/run/user/$UID}/ssh-agent.sock ]]; then
    export SSH_AUTH_SOCK=${XDG_RUNTIME_DIR:-/run/user/$UID}/ssh-agent.sock
fi


# Shell

setopt NO_BEEP


# History

HISTFILE=$HOME/.zsh_history
HISTSIZE=50000
SAVEHIST=50000

setopt SHARE_HISTORY
setopt EXTENDED_HISTORY
setopt HIST_IGNORE_ALL_DUPS
setopt HIST_FIND_NO_DUPS
setopt HIST_IGNORE_SPACE
setopt HIST_REDUCE_BLANKS


# Vi mode

bindkey -v

# Escape-sequence timeout, in 1/100 s. 1 = 10 ms instead of the 50 ms of 5.
KEYTIMEOUT=1

# `p` in normal mode pastes from the Wayland clipboard (falls back to the register).
vi-paste-clipboard() {
    if (( ! $+commands[wl-paste] )); then
        zle vi-put-after
        return
    fi
    local saved=$CUTBUFFER
    CUTBUFFER=$(wl-paste --no-newline 2>/dev/null) || { CUTBUFFER=$saved; return 1 }
    zle vi-put-after
    CUTBUFFER=$saved
}
zle -N vi-paste-clipboard
bindkey -M vicmd 'p' vi-paste-clipboard


# Completion

autoload -Uz compinit

# Full compinit (with the security check) at most once a day; otherwise load
# the compiled dump. The .zwc mtime is the timer: zcompile always rewrites it,
# while compinit leaves the dump untouched when nothing changed.
() {
    setopt local_options extended_glob
    local dump=$_zcache/zcompdump
    if [[ -s $dump && -n $dump.zwc(#qN.mh-24) ]]; then
        compinit -C -d $dump
    else
        compinit -d $dump
        zcompile -- $dump
    fi
}

zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'
zstyle ':completion:*' menu no
zstyle ':completion:*' use-cache on
zstyle ':completion:*' cache-path $_zcache/compcache


# fzf-tab (after compinit, before plugins that wrap widgets)

if [[ -r $HOME/.local/share/zsh/fzf-tab/fzf-tab.plugin.zsh ]]; then
    source $HOME/.local/share/zsh/fzf-tab/fzf-tab.plugin.zsh

    zstyle ':fzf-tab:*' fzf-min-height 20
    zstyle ':fzf-tab:*' fzf-flags --border=rounded --padding=0,1
    # Preview directory contents with elx.
    zstyle ':fzf-tab:complete:cd:*' fzf-preview 'elx -l -a --no-hyperlinks "$realpath"'
fi


# fzf (after `bindkey -v`, which resets keymaps)

if (( $+commands[fzf] )); then
    export FZF_DEFAULT_OPTS='
        --height=80%
        --layout=reverse
        --border=rounded
        --padding=0,1
        --margin=1,2
        --info=inline
        --color=border:#cba6f7
        --color=bg+:#313244
        --color=fg+:#cdd6f4
        --color=hl:#cba6f7
        --color=hl+:#cba6f7
        --color=prompt:#cba6f7
        --color=pointer:#f5c2e7
        --color=marker:#a6e3a1
    '
    _zcache_init fzf fzf --zsh && source $REPLY
fi


# Bun completions

[[ -r $HOME/.bun/_bun ]] && source $HOME/.bun/_bun


# Personal config

source $_zdir/aliases.zsh


# Zoxide

_zcache_init zoxide zoxide init zsh && source $REPLY


# Prompt

source $_zdir/prompt.zsh


# Plugins
#
# Order matters: autosuggestions → syntax highlighting → history substring
# search (its README requires loading it after syntax highlighting).

ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=#585b70'
ZSH_AUTOSUGGEST_USE_ASYNC=1
# Bind widgets once instead of re-checking them before every prompt.
ZSH_AUTOSUGGEST_MANUAL_REBIND=1
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=100
[[ -r /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh ]] &&
    source /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh

# Don't highlight very long buffers (pastes): it is slow and not useful.
ZSH_HIGHLIGHT_MAXLENGTH=512
[[ -r /usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]] &&
    source /usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh

if [[ -r /usr/share/zsh/plugins/zsh-history-substring-search/zsh-history-substring-search.zsh ]]; then
    source /usr/share/zsh/plugins/zsh-history-substring-search/zsh-history-substring-search.zsh

    HISTORY_SUBSTRING_SEARCH_HIGHLIGHT_FOUND=''
    HISTORY_SUBSTRING_SEARCH_HIGHLIGHT_NOT_FOUND=''

    # Arrow keys in normal and application cursor mode.
    bindkey -M viins '^[[A' history-substring-search-up
    bindkey -M viins '^[[B' history-substring-search-down
    bindkey -M viins '^[OA' history-substring-search-up
    bindkey -M viins '^[OB' history-substring-search-down
    bindkey -M vicmd 'k' history-substring-search-up
    bindkey -M vicmd 'j' history-substring-search-down
fi

if [[ -n $ZPROF ]]; then zprof; fi
