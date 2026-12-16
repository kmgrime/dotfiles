# Set up paths before loading completions and fzf, including on the first run.
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
typeset -U path fpath
if [[ $OSTYPE == darwin* ]]; then
  path=(/opt/homebrew/bin(N-/) /opt/homebrew/sbin(N-/) /usr/local/bin $path)
  fpath=(/opt/homebrew/share/zsh/site-functions(N-/) /usr/local/share/zsh/site-functions(N-/) $fpath)
  export BROWSER=open
  alias l='ls -lahG'
else
  fpath=(/usr/share/zsh/site-functions(N-/) /usr/share/zsh/*/functions(N-/) $fpath)
  export BROWSER=xdg-open
  alias l='ls -lah --color=auto --group-directories-first'
fi
path=("$HOME/.local/bin" "$HOME/.opencode/bin" $path /usr/local/go/bin(N-/))

# shell
PROMPT='%F{#9ccfd8}%~%f${vcs_info_msg_0_} %F{#eb6f92}$%f '

autoload -Uz compinit vcs_info
compinit

# autocomplete
if command -v kubectl &>/dev/null; then
  source <(kubectl completion zsh)
fi
if command -v helm &>/dev/null; then
  source <(helm completion zsh)
fi
if command -v argo &>/dev/null; then
  source <(argo completion zsh)
fi

# git
precmd() { vcs_info }
zstyle ':vcs_info:git:*' formats ' %F{#f6c177}(%b)%f'
setopt PROMPT_SUBST

# general
if [[ -o zle && -t 0 ]] && (( $+commands[fzf] )); then
  source <(fzf --zsh 2>/dev/null)
fi

export LANG="${LANG:-en_US.UTF-8}"
export VISUAL="nvim"
export DOCKER_COMMAND=podman

if [[ -n $SSH_CONNECTION ]] && (( $+commands[vim] )); then
  export EDITOR='vim'
else
  export EDITOR="$VISUAL"
fi
HISTFILE=$HOME/.zsh_history
HISTFILESIZE=100000
HISTSIZE=100000
SAVEHIST=500000
setopt EXTENDED_HISTORY
setopt SHARE_HISTORY
export FZF_DEFAULT_COMMAND="find . -name '.*' ! -name . -prune -o -print"
fzf_cd() {
  local dir
  dir=$(find . -name '.*' ! -name . -prune -o -type d -print | fzf) || return 1
  cd -- "$dir" || return 1
  zle reset-prompt
}
zle -N fzf_cd_widget fzf_cd
bindkey '^E' fzf_cd_widget
autoload -U edit-command-line
zle -N edit-command-line
bindkey "^X^E" edit-command-line
bindkey -M vicmd v edit-command-line
zstyle ':completion:*' matcher-list '' 'm:{a-zA-Z}={A-Za-z}' 'r:|=*' 'l:|=* r:|=*'

# aliases
alias v="nvim"
alias lg="lazygit"
alias k="kubectl"
alias docker="podman"
