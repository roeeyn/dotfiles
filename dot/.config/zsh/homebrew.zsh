# Work machine only: install Homebrew cask apps into ~/Applications instead of
# /Applications. There this account is a standard user and /Applications is
# root:admin, so every cask install/upgrade there needs admin elevation;
# ~/Applications does not. Casks that ship pkg installers or privileged helpers
# (docker-desktop, karabiner-elements, zoom, openvpn-connect) still need admin
# regardless.
#
# Not on personal machines: the account there is an admin, and some apps
# refuse to run outside /Applications (1Password 8 exits silently).
#
# Profile resolution matches script/setup and script/brew-sync:
# $DOTFILES_PROFILE > ~/.dotfiles-profile marker > "personal".
_dotfiles_profile="${DOTFILES_PROFILE:-$(cat "$HOME/.dotfiles-profile" 2>/dev/null)}"
if [[ "${_dotfiles_profile:-personal}" == "work" ]]; then
  export HOMEBREW_CASK_OPTS="--appdir=$HOME/Applications"
fi
unset _dotfiles_profile
