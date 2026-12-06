# gsettings

GNOME settings (appearance, windows, touchpad, power, shortcuts, dock, extensions, terminal), stored in `dconf/*.ini` in dconf's own text format.  GNOME's settings database is binary and can't be symlinked, so they're copied in and out instead:

- `pull_gsettings.sh`: Copy this computer's settings (eg added with the GUI) to this folder.
- `push_gsettings.sh`: Apply the settings in this folder to the computer's settings.

Push never removes anything from the computer: settings not in the files are left alone, and extensions, custom shortcuts and dock apps only get added.  It first checks for changes on this computer it would undo, and asks before undoing them (bypass with `--force`).  A full push also downloads missing extensions and sets the wallpaper (`scripts/set_wallpaper.sh`, from `~/Pictures/Wallpapers`).  `setup.sh` runs push through `setup_gsettings.sh`, which has to sit here for `setup.sh` to find it.

More details on pull/push and dconf: [dconf/README.md](dconf/README.md).
