# PATH, LANG, EDITOR and other environment live in .zprofile.

# Vim keybindings in shell
set -o vi

## Files & sizes (matches OMZ defaults)
HISTFILE=${HISTFILE:-$HOME/.zsh_history}
HISTSIZE=50000
SAVEHIST=10000

### Core history behavior
setopt EXTENDED_HISTORY         # store :epoch:elapsed;command in $HISTFILE
setopt HIST_EXPIRE_DUPS_FIRST   # when trimming, drop older duplicates first
setopt HIST_IGNORE_DUPS         # ignore a command if it's identical to the previous one
setopt HIST_IGNORE_SPACE        # don't store commands that start with a space
setopt HIST_REDUCE_BLANKS      # normalize whitespace so dup detection is consistent
setopt HIST_VERIFY              # after "!" expansion, load back into the editor instead of running
setopt SHARE_HISTORY            # merge history across terminals & append incrementally


# Load aliases from separate file
if [ -f "$HOME/.config/zsh/aliases.zsh" ]; then
  source "$HOME/.config/zsh/aliases.zsh"
fi

# Load read-only psql DB helper (db function + completion)
if [ -f "$HOME/.config/zsh/db.zsh" ]; then
  source "$HOME/.config/zsh/db.zsh"
fi

# Homebrew cask defaults (user-level ~/Applications, no admin needed)
if [ -f "$HOME/.config/zsh/homebrew.zsh" ]; then
  source "$HOME/.config/zsh/homebrew.zsh"
fi

# Load global ENV variables
# Load private env vars (secrets)
ENV_PRIVATE="$HOME/.dotfiles/dot/env/.env"
if [[ -f "$ENV_PRIVATE" ]]; then
  source "$ENV_PRIVATE"
fi

# Personal aliases
alias lg=lazygit
alias ldo=lazydocker
alias cl=claude
alias cls="claude --dangerously-skip-permissions --add-dir $HOME/src"
alias ca=cursor-agent
alias oc=opencode
# gwa is now a script in ~/.local/bin/gwa
alias gwl="git worktree list"
alias gwp="git worktree prune"
# quick switch branches
alias se="switch-env"

source $(brew --prefix)/share/zsh-autosuggestions/zsh-autosuggestions.zsh
source $(brew --prefix)/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
source $(brew --prefix)/share/zsh-history-substring-search/zsh-history-substring-search.zsh

# For similar prefixed commands
bindkey -M vicmd 'k' history-substring-search-up
bindkey -M vicmd 'j' history-substring-search-down
bindkey '^[[A' history-substring-search-up
bindkey '^[[B' history-substring-search-down

# Option+Left/Right jump by word. Two encodings are bound because terminals
# send the key in whichever form the pane negotiated; `cat -v` then
# Option+Right shows which one you get.
bindkey '^[[1;3C' forward-word   # Alt+Right, xterm modifyOtherKeys
bindkey '^[[1;3D' backward-word  # Alt+Left
bindkey '^[[1;9C' forward-word   # Alt+Right, meta-flavored variant
bindkey '^[[1;9D' backward-word  # Alt+Left

# Great history tool
eval "$(mcfly init zsh)"

# Fast move between folders
eval "$(zoxide init zsh)"

# Nice terminal prompt
eval "$(starship init zsh)"

# tool version activation
eval "$(mise activate zsh)"

# Profile overlay (stowed by profiles/work on work machines only)
[[ -f "$HOME/.alert_media.zsh" ]] && source "$HOME/.alert_media.zsh"
source "$HOME/.switch_env.zsh"

# Initialize completion system
autoload -Uz compinit
# Check if .zcompdump is older than 24 hours
if [[ -f ${ZDOTDIR:-$HOME}/.zcompdump && -n $(find ${ZDOTDIR:-$HOME}/.zcompdump -mtime +1 2>/dev/null) ]]; then
  compinit
else
  compinit -C
fi

# bun completions
[ -s "/Users/roeeyn/.bun/_bun" ] && source "/Users/roeeyn/.bun/_bun"

# Per-pane Rex themes (rex-theme)
if [ -f "$HOME/.config/zsh/rex-theme.zsh" ]; then
  source "$HOME/.config/zsh/rex-theme.zsh"
fi

# Event hooks for rex-review blocks (inert elsewhere)
if [ -f "$HOME/.config/zsh/rex-review.zsh" ]; then
  source "$HOME/.config/zsh/rex-review.zsh"
fi

if [ -f "$HOME/.config/zsh/rex-restore.zsh" ]; then
  source "$HOME/.config/zsh/rex-restore.zsh"
fi
