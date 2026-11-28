# prompt.zsh — native zsh prompt, replaces Starship.
#
#   ~/projects/dotfiles git:main * + ? > 3.2s jobs:1 x1
#   $
#
# Cost per prompt:
#   - outside a Git repo: zero external processes (repo lookup walks up the
#     directory tree with test builtins);
#   - inside a repo: the branch is read from .git/HEAD directly, and the dirty
#     state comes from one `git status` that runs asynchronously, so the prompt
#     is drawn immediately and updated when git finishes.
#
# Colors are ANSI palette indexes, so they follow the Ghostty theme that
# Noctalia generates.

zmodload zsh/datetime    # EPOCHREALTIME
autoload -Uz add-zsh-hook

typeset -g _p_start _p_dur _p_status _p_char _p_git _p_git_dir _p_git_branch _p_git_flags _p_fd

# REPLY = .git directory of $PWD, or return 1.
_p_find_git_dir() {
    local dir=$PWD line
    while true; do
        if [[ -d $dir/.git ]]; then
            REPLY=$dir/.git
            return 0
        elif [[ -f $dir/.git ]]; then
            # Worktree or submodule: ".git" is a file with "gitdir: <path>".
            read -r line 2>/dev/null < $dir/.git || return 1
            line=${line#gitdir: }
            [[ $line == /* ]] || line=$dir/$line
            REPLY=$line
            return 0
        fi
        [[ -z $dir || $dir == / ]] && return 1
        dir=${dir%/*}
    done
}

_p_cancel_git() {
    [[ -n $_p_fd ]] || return 0
    zle -F $_p_fd 2>/dev/null
    exec {_p_fd}<&-
    _p_fd=
}

_p_render() {
    local git=
    if [[ -n $_p_git_branch ]]; then
        git=" %F{5}%Bgit:${_p_git_branch//\%/%%}%b%f"
        [[ -n $_p_git_flags ]] && git+="%F{1}%B${_p_git_flags}%b%f"
    fi
    PROMPT="%F{3}%B%(5~|.../%4~|%4~)%b%f${git}${_p_dur}%(1j. %F{4}%Bjobs:%j%b%f.)${_p_status}"$'\n'"%F{${_p_char}}%B\$%b%f "
}

# Called by zle when the async `git status` output is ready.
_p_git_done() {
    local fd=$1 line flags= ahead=0 behind=0
    local -i staged=0 unstaged=0 untracked=0 conflicted=0
    zle -F $fd
    while IFS= read -r -u $fd line; do
        case $line in
            ('# branch.ab '*)
                local -a ab=(${=line#\# branch.ab })
                ahead=${ab[1]#+} behind=${ab[2]#-} ;;
            ([12]' '*)
                [[ ${line[3]} != . ]] && staged=1
                [[ ${line[4]} != . ]] && unstaged=1 ;;
            ('u '*) conflicted=1 ;;
            ('? '*) untracked=1 ;;
        esac
    done
    exec {fd}<&-
    [[ $fd == $_p_fd ]] && _p_fd=

    (( conflicted )) && flags+=' !'
    [[ -s $_p_git_dir/logs/refs/stash ]] && flags+=' $'
    (( unstaged )) && flags+=' *'
    (( staged )) && flags+=' +'
    (( untracked )) && flags+=' ?'
    if (( ahead && behind )); then flags+=' <>'
    elif (( ahead )); then flags+=' >'
    elif (( behind )); then flags+=' <'
    fi

    [[ $flags == $_p_git_flags ]] && return 0
    _p_git_flags=$flags
    _p_render
    zle .reset-prompt
}

_p_preexec() {
    _p_start=$EPOCHREALTIME
}

_p_precmd() {
    local -i st=$?    # must stay the first statement

    # Exit status and prompt character. Only after a command actually ran:
    # an empty Enter or Ctrl+C at the prompt keeps the old $? (or sets 130),
    # and the status left by .zshrc must not show on the first prompt.
    if [[ -n $_p_start ]] && (( st )); then
        _p_status=" %F{1}%Bx$st%b%f" _p_char=1
    else
        _p_status= _p_char=2
    fi

    # Duration of the last command, shown from 2 seconds.
    _p_dur=
    if [[ -n $_p_start ]]; then
        local d=$(( EPOCHREALTIME - _p_start ))
        local -i s=$d
        _p_start=
        if (( s >= 3600 )); then
            _p_dur=" %F{3}%B$(( s / 3600 ))h$(( s % 3600 / 60 ))m%b%f"
        elif (( s >= 60 )); then
            _p_dur=" %F{3}%B$(( s / 60 ))m$(( s % 60 ))s%b%f"
        elif (( s >= 2 )); then
            printf -v _p_dur ' %%F{3}%%B%.1fs%%b%%f' $d
        fi
    fi

    # Git.
    _p_cancel_git
    if (( $+commands[git] )) && _p_find_git_dir; then
        local head
        # A new repository: drop flags of the previous one instead of showing them.
        [[ $REPLY != $_p_git_dir ]] && _p_git_flags=
        _p_git_dir=$REPLY
        if read -r head 2>/dev/null < $_p_git_dir/HEAD; then
            if [[ $head == 'ref: refs/heads/'* ]]; then
                _p_git_branch=${head#ref: refs/heads/}
                _p_git_branch=${_p_git_branch[1,20]}
            else
                _p_git_branch=${head[1,7]}    # detached HEAD
            fi
            exec {_p_fd}< <(command git --no-optional-locks status --porcelain=v2 --branch 2>/dev/null)
            zle -F $_p_fd _p_git_done
        else
            _p_git_branch=
        fi
    else
        _p_git_dir= _p_git_branch= _p_git_flags=
    fi

    _p_render
}

add-zsh-hook preexec _p_preexec
# Run first, before other precmd hooks, so $? still holds the command status.
precmd_functions=(_p_precmd ${precmd_functions:#_p_precmd})
