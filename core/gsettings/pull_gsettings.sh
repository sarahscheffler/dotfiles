#!/bin/bash
# pull_gsettings.sh: copy GNOME changes made on this computer (in Settings,
# Extension Manager, the dock, ...) INTO the dconf/*.ini files.
# (push_gsettings.sh goes the other way: files -> computer.)
#
#   pull_gsettings.sh           show what's different, then ask before updating the files
#   pull_gsettings.sh --check   only show what's different; exit status 1 if anything is
#   pull_gsettings.sh --yes     update the files without asking
#   pull_gsettings.sh keyboard  look only at dconf/keyboard.ini (any file names work)
#
# The work is done by pull_gsettings.py, which uses GNOME's own libraries to
# read and compare settings.  See dconf/README.md for what it notices.
exec python3 -I "$HOME/dotfiles/core/gsettings/scripts/pull_gsettings.py" "$@"
