# Shared helpers for the core/gsettings scripts.  Sourced, not run.

GS_DIR=$HOME/dotfiles/core/gsettings

# Succeed if gsettings can save settings here.  Without a user session bus
# (some ssh logins, a bare console), gsettings silently keeps changes in
# memory and they are lost.
gs_session_ok() {
	command -v gsettings >/dev/null || return 1
	[ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/bus" ] || [ -n "$DBUS_SESSION_BUS_ADDRESS" ]
}

# Before applying the files, make sure that doesn't silently undo changes made
# on this computer that were never pulled into the files.  Arguments (file
# names) go to pull_gsettings.py.  Warnings about the files are shown either
# way.  Fails if the user says no.
gs_check_unsaved() {
	local out rc answer
	out=$(python3 -I "$GS_DIR/scripts/pull_gsettings.py" --check "$@")
	rc=$?
	(( rc == 0 )) && return 0
	if (( rc != 1 )); then
		echo "$out" >&2
		echo "(Couldn't check for unsaved changes; applying anyway.)" >&2
		return 0
	fi
	echo "$out"
	echo
	echo "Applying the files now would undo these changes on this computer."
	echo "To keep them, first copy them into the files by running:"
	echo "  ~/dotfiles/core/gsettings/pull_gsettings.sh"
	if [ -t 0 ]; then
		read -rp "Apply the files anyway? [y/N] " answer
		[[ "$answer" == [yY]* ]] && return 0
	fi
	echo "Nothing applied."
	return 1
}

# Print the items of a GVariant string list like ['a', 'b'], one per line.
gs_list_items() {
	grep -o "'[^']*'" <<< "$1" | sed "s/^'//; s/'\$//"
}
