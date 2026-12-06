#!/bin/bash
# push_gsettings.sh: apply the dconf/*.ini files TO this computer.
# (pull_gsettings.sh goes the other way: computer -> files.)  Safe to re-run.
#
#   push_gsettings.sh                 apply every file
#   push_gsettings.sh keyboard        apply only dconf/keyboard.ini (any file names work)
#   push_gsettings.sh --force [...]   skip the check below
#
# First it checks for changes on this computer that it would undo, and asks
# before undoing them.  Then, for each file:
#   dconf load / < dconf/NAME.ini
# Push never removes anything: settings not in the files are left alone, and
# lists (turned-on extensions, custom shortcuts, terminal profiles) only get
# items added.  Extensions are never uninstalled.
# After a full push (no file names) it also downloads extensions that are
# turned on in extensions.ini but missing, and sets up the wallpaper.
# See README.md.
source "$HOME/dotfiles/core/gsettings/scripts/lib.sh"

force=
names=()
for arg in "$@"; do
	case "$arg" in
		--force) force=1 ;;
		-*) echo "Unknown option $arg.  See the top of push_gsettings.sh." >&2; exit 2 ;;
		*) names+=("$arg") ;;
	esac
done

if ! gs_session_ok; then
	echo "No desktop session found; skipping GNOME settings.  Run" \
		"~/dotfiles/core/gsettings/push_gsettings.sh from a desktop terminal." >&2
	exit 0
fi
if ! gsettings list-schemas | grep -qx org.gnome.desktop.interface; then
	echo "GNOME isn't installed here; skipping GNOME settings." >&2
	exit 0
fi

files=()
if (( ${#names[@]} )); then
	for n in "${names[@]}"; do
		n=$(basename "$n" .ini)
		if [ ! -f "$GS_DIR/dconf/$n.ini" ]; then
			echo "No file dconf/$n.ini." >&2
			exit 2
		fi
		files+=("$GS_DIR/dconf/$n.ini")
	done
else
	files=("$GS_DIR"/dconf/*.ini)
fi

if [[ -z "$force" ]]; then
	gs_check_unsaved "${names[@]}" || exit 1
fi

######## Settings ########
# Lists like the turned-on extensions only grow: --for-push adds back the
# items this computer has that the file doesn't, so nothing gets removed.
for f in "${files[@]}"; do
	if merged=$(python3 -I "$GS_DIR/scripts/pull_gsettings.py" --for-push "$f") &&
		dconf load / <<< "$merged"; then
		echo "Applied $(grep -c '^[A-Za-z0-9-]\+=' "$f") settings from dconf/$(basename "$f")."
	else
		echo "dconf couldn't read dconf/$(basename "$f"); nothing from it was applied." >&2
	fi
done

(( ${#names[@]} )) && exit 0

######## Extensions ########
# Download extensions that are turned on but not installed.  Their settings
# are already loaded above: dconf keeps them until the extension is there.
ext_installed() {
	[ -d "$HOME/.local/share/gnome-shell/extensions/$1" ] || [ -d "/usr/share/gnome-shell/extensions/$1" ]
}

ext_download() {
	local uuid="$1" shell info url zip
	shell=$(gnome-shell --version 2>/dev/null | awk '{print $3}')
	shell=${shell%%.*}
	if ! info=$(curl -fsS "https://extensions.gnome.org/extension-info/?uuid=$uuid&shell_version=$shell" 2>/dev/null); then
		echo "Extension $uuid isn't installed and isn't on extensions.gnome.org for GNOME $shell; skipped."
		return 1
	fi
	url=$(python3 -I -c 'import json,sys; print(json.load(sys.stdin)["download_url"])' <<< "$info") || return 1
	zip=$(mktemp --suffix=.zip) || return 1
	if curl -fsSL "https://extensions.gnome.org$url" -o "$zip" && gnome-extensions install --force "$zip"; then
		echo "Installed extension $uuid.  Log out and back in to start it."
	else
		echo "Extension $uuid: download or install failed." >&2
	fi
	rm -f "$zip"
}

if command -v gnome-extensions >/dev/null; then
	for uuid in $(gs_list_items "$(gsettings get org.gnome.shell enabled-extensions)"); do
		ext_installed "$uuid" || ext_download "$uuid"
	done
else
	echo "gnome-extensions isn't installed, so missing extensions weren't downloaded."
fi

######## Wallpaper ########
if [ -e "$HOME/.config/background" ]; then
	bash "$GS_DIR/scripts/set_wallpaper.sh" --current
elif [ -t 0 ]; then
	echo "No wallpaper yet (~/.config/background)."
	bash "$GS_DIR/scripts/set_wallpaper.sh"
else
	echo "No wallpaper yet: save one in ~/Pictures/Wallpapers, then run" \
		"~/dotfiles/core/gsettings/scripts/set_wallpaper.sh"
fi
