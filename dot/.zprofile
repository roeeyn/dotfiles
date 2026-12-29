# Login-shell environment. Runs for every login shell, interactive or not, so
# commands started as `zsh -l -c …` (terminal layout commands, GUI-launched tools)
# get the same PATH as an interactive terminal. Interactive-only setup
# (prompt, plugins, keybindings, completion) stays in .zshrc.

# Drop duplicate PATH entries; .zshrc may prepend again in login shells.
typeset -U PATH path

# For loading local binaries
export PATH="$HOME/.local/bin:$HOME/bin:$PATH"

# Homebrew, after ~/.local/bin on purpose: brew ends up first, which decides
# the claude/node/npm/npx name collisions. Set by hand instead of running
# `brew shellenv`: launching brew at startup delays the next program launch by
# ~130 ms on this machine. These are the parts of its output this setup needs;
# compare with `brew shellenv zsh` after major Homebrew upgrades.
if [[ -d /opt/homebrew/bin ]]; then
  export HOMEBREW_PREFIX=/opt/homebrew
  path=(/opt/homebrew/bin /opt/homebrew/sbin $path)
  fpath=(/opt/homebrew/share/zsh/site-functions $fpath)
else
  eval "$(brew shellenv zsh 2>/dev/null)"
fi

export LANG=en_US.UTF-8

export EDITOR=slim-nvim
export VISUAL=slim-nvim

# mise tools for non-interactive shells; .zshrc's `mise activate` takes over
# in interactive ones.
[[ -o interactive ]] || eval "$(mise activate zsh --shims)"

# Profile-specific opencode MCP servers: opencode deep-merges this file on
# top of the shared ~/.config/opencode/opencode.jsonc.
[[ -f "$HOME/.opencode-profile.jsonc" ]] && export OPENCODE_CONFIG="$HOME/.opencode-profile.jsonc"

# Added by Obsidian
export PATH="$PATH:/Applications/Obsidian.app/Contents/MacOS"

# Jenkins login for background programs
[[ -f "$HOME/.mcpenv/jenkins.env" ]] && source "$HOME/.mcpenv/jenkins.env"
