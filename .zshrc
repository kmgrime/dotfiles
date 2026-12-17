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
# Keep system packages ahead of unrelated standalone copies in ~/.local/bin.
path=(${path:#$HOME/.local/bin})
path=(${path:#$HOME/.opencode/bin} "$HOME/.local/bin" "$HOME/.opencode/bin" /usr/local/go/bin(N-/))
if [[ $OSTYPE == linux* ]]; then
  # Only the release commands managed by the installer get shortcuts in ~/bin.
  path=("$HOME/bin" "$HOME/.opencode/bin" $path)
  rehash
fi

# shell
PROMPT='%F{#9ccfd8}%~%f${vcs_info_msg_0_} %F{#eb6f92}$%f '

autoload -Uz compinit vcs_info
compinit

# Load completions only for tools available on this machine.
for cli in kubectl helm argo k9s; do
  if (( $+commands[$cli] )); then
    source <("$cli" completion zsh)
  fi
done
unset cli

# git
precmd() { vcs_info }
zstyle ':vcs_info:git:*' formats ' %F{#f6c177}(%b)%f'
setopt PROMPT_SUBST

# general
export LANG="${LANG:-en_US.UTF-8}"
export VISUAL="nvim"
export EDITOR="$VISUAL"
export DOCKER_COMMAND=podman
if [[ -n $SSH_CONNECTION ]] && (( $+commands[vim] )); then
  export EDITOR=vim
fi

HISTFILE=$HOME/.zsh_history
HISTSIZE=100000
SAVEHIST=500000
setopt EXTENDED_HISTORY
setopt SHARE_HISTORY

if [[ -o zle && -t 0 ]] && (( $+commands[fzf] )); then
  source <(fzf --zsh 2>/dev/null)
  export FZF_DEFAULT_COMMAND="find . -name '.*' ! -name . -prune -o -print"
  fzf_cd() {
    local dir
    dir=$(find . -name '.*' ! -name . -prune -o -type d -print | fzf) || return 1
    cd -- "$dir" || return 1
    zle reset-prompt
  }
  zle -N fzf_cd_widget fzf_cd
  bindkey '^E' fzf_cd_widget
fi

autoload -U edit-command-line
zle -N edit-command-line
bindkey "^X^E" edit-command-line
bindkey -M vicmd v edit-command-line
zstyle ':completion:*' matcher-list '' 'm:{a-zA-Z}={A-Za-z}' 'r:|=*' 'l:|=* r:|=*'

# aliases
alias v="nvim"
alias lg="lazygit"
alias k=kubectl
alias docker=podman
