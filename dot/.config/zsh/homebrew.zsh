# Install Homebrew cask apps into ~/Applications instead of /Applications.
# /Applications is root:admin and this account is a standard user, so every
# cask install/upgrade there needs admin elevation; ~/Applications does not.
# Casks that ship pkg installers or privileged helpers (docker-desktop,
# karabiner-elements, zoom, openvpn-connect) still need admin regardless.
export HOMEBREW_CASK_OPTS="--appdir=$HOME/Applications"
