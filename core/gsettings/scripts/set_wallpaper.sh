#!/bin/bash
# Set the desktop wallpaper from ~/Pictures/Wallpapers.
#
#   set_wallpaper.sh            pick an image from ~/Pictures/Wallpapers
#   set_wallpaper.sh FILE       use FILE
#   set_wallpaper.sh --current  just point GNOME at ~/.config/background again
#
# ~/.config/background, which is what GNOME shows, becomes a symlink to the
# chosen image.  Moving or deleting the image leaves no wallpaper; run this
# again to pick another.
source "$HOME/dotfiles/core/gsettings/scripts/lib.sh"
WALLS=$HOME/Pictures/Wallpapers
BG=$HOME/.config/background

# Point GNOME at ~/.config/background.  Resetting first makes GNOME reload
# the image even though its file name hasn't changed.
show_background() {
	gs_session_ok || { echo "No desktop session found; wallpaper not set." >&2; return 1; }
	local s=org.gnome.desktop.background
	gsettings reset $s picture-uri
	gsettings set $s picture-uri "'file://$BG'"
	gsettings set $s picture-uri-dark "'file://$BG'"
	gsettings set $s picture-options "'zoom'"
}

if [[ "$1" == --current ]]; then
	if [ ! -e "$BG" ]; then
		if [ -L "$BG" ]; then
			echo "~/.config/background points to $(readlink "$BG"), which is gone.  Run ~/dotfiles/core/gsettings/scripts/set_wallpaper.sh to pick another." >&2
		else
			echo "No ~/.config/background yet.  Run ~/dotfiles/core/gsettings/scripts/set_wallpaper.sh to pick one." >&2
		fi
		exit 1
	fi
	show_background
	exit
fi

src=$1
if [[ -z "$src" ]]; then
	mkdir -p "$WALLS"
	shopt -s nullglob nocaseglob
	images=("$WALLS"/*.{jpg,jpeg,png,webp})
	if (( ${#images[@]} == 0 )); then
		echo "No images in ~/Pictures/Wallpapers yet."
		echo "Save a wallpaper there, then run: ~/dotfiles/core/gsettings/scripts/set_wallpaper.sh"
		exit 0
	fi
	echo "Wallpapers in ~/Pictures/Wallpapers:"
	for i in "${!images[@]}"; do
		printf '  %2d  %s\n' $((i + 1)) "$(basename "${images[i]}")"
	done
	read -rp "Number (Enter to cancel): " n
	[[ -z "$n" ]] && { echo "Wallpaper not changed."; exit 0; }
	if [[ ! "$n" =~ ^[0-9]+$ ]] || (( n < 1 || n > ${#images[@]} )); then
		echo "No wallpaper $n." >&2
		exit 1
	fi
	src=${images[n-1]}
fi

[ -f "$src" ] || { echo "No file at $src." >&2; exit 1; }
src=$(readlink -f -- "$src")
mkdir -p "$(dirname "$BG")"
# An older setup copied the image here.  Keep that copy if it's the only one.
if [ -f "$BG" ] && [ ! -L "$BG" ] && ! cmp -s "$BG" "$src"; then
	mkdir -p "$HOME/backup_dotfiles"
	mv "$BG" "$HOME/backup_dotfiles/background"
	echo "Moved the old ~/.config/background to ~/backup_dotfiles/background."
fi
ln -sfn -- "$src" "$BG"
show_background && echo "Wallpaper set to $(basename "$src")."
