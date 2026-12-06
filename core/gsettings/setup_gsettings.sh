#!/bin/bash
# Run by ~/dotfiles/setup.sh.  The real work is in push_gsettings.sh.
exec bash "$HOME/dotfiles/core/gsettings/push_gsettings.sh" "$@"
