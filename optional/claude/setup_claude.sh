#!/bin/bash
# Set up Claude Code: the claude/cmuclaude launcher, plus CLAUDE.md and skills
# for every account listed in ./accounts.  Safe to re-run.
DOTFILES=$HOME/dotfiles
BACKUP=$HOME/backup_dotfiles
CL=$DOTFILES/optional/claude
mkdir -p "$BACKUP"

######## Launcher ########
# core/bash/bashrc sources ~/.claude_launcher.bash if it exists.
TARGET=$HOME/.claude_launcher.bash
[ -f "$TARGET" ] && [ ! -L "$TARGET" ] && mv "$TARGET" "$BACKUP"
ln -sfv "$CL/claude-launcher.bash" "$TARGET"

######## Helpers ########

# Lines of real content: not blank, and not a one-line <!-- comment -->.
content_lines() {
	[ -f "$1" ] || { echo 0; return; }
	grep -cvE '^[[:space:]]*(<!--.*-->)?[[:space:]]*$' "$1"
}

# Skill folder names in a skills/ folder, one per line.
skill_names() {
	local d
	for d in "$1"/*/; do
		[ -d "$d" ] && basename "$d"
	done
}

# Link one skill folder into an account's skills/ folder.
link_skill() {
	local src="$1" dest="$2"
	if [ -L "$dest" ]; then
		rm "$dest"
	elif [ -e "$dest" ]; then
		mv "$dest" "$BACKUP/skill-$(basename "$(dirname "$(dirname "$dest")")")-$(basename "$dest")"
		echo "Backed up existing skill $dest to $BACKUP" >&2
	fi
	ln -sv "$src" "$dest"
}

######## Accounts ########
summary=()
while read -r name cmd config _; do
	[[ -z "$name" || "$name" == \#* ]] && continue
	config=${config/#\~/$HOME}
	acct=$CL/$name
	acct_md=$acct/CLAUDE-$name.md
	label=$(printf '%-10s (%s)' "$cmd" "${config/#"$HOME"/"~"}")

	if [ ! -d "$config" ]; then
		summary+=("$label: skipped, ${config/#"$HOME"/"~"} does not exist.  Run \`$cmd\` once to log in, then re-run this script.")
		continue
	fi
	if [ ! -f "$acct_md" ]; then
		echo "Warning: $acct_md is missing; $cmd gets shared instructions only." >&2
	fi

	# CLAUDE.md: a symlink to <name>/linked-as-CLAUDE.md, which imports
	# shared/CLAUDE.md and <name>/CLAUDE-<name>.md.
	entry=$config/CLAUDE.md
	if [ -f "$acct/linked-as-CLAUDE.md" ]; then
		if [ -L "$entry" ]; then
			rm "$entry"
		elif [ -e "$entry" ]; then
			mv "$entry" "$BACKUP/CLAUDE.md.$name"
			echo "Backed up $entry to $BACKUP/CLAUDE.md.$name"
		fi
		ln -s "$acct/linked-as-CLAUDE.md" "$entry"
	else
		echo "Warning: $acct/linked-as-CLAUDE.md is missing; not setting up $entry." >&2
	fi

	# Skills: link each shared and account-only skill folder separately,
	# leaving Claude Code's own skills/synced/ alone.
	mkdir -p "$config/skills"
	# Remove links to skills that are no longer in the repo (or have moved).
	for l in "$config/skills"/*; do
		[ -L "$l" ] || continue
		case "$(readlink "$l")" in
			"$CL"/*) [ -d "$l" ] || { rm "$l"; echo "Removed stale skill link $l"; } ;;
		esac
	done
	n_shared=0 n_own=0
	clashes=$(comm -12 <(skill_names "$CL/shared/skills" | sort) <(skill_names "$acct/skills" | sort))
	for s in $clashes; do
		echo "Warning: skill '$s' is in both shared/skills and $name/skills; not linking either for $cmd." >&2
		rm -f "$config/skills/$s" 2>/dev/null
	done
	for s in $(skill_names "$CL/shared/skills"); do
		grep -qxF "$s" <<< "$clashes" && continue
		link_skill "$CL/shared/skills/$s" "$config/skills/$s" >/dev/null && n_shared=$((n_shared + 1))
	done
	for s in $(skill_names "$acct/skills"); do
		grep -qxF "$s" <<< "$clashes" && continue
		link_skill "$acct/skills/$s" "$config/skills/$s" >/dev/null && n_own=$((n_own + 1))
	done

	summary+=("$label: CLAUDE.md = shared ($(content_lines "$CL/shared/CLAUDE.md") lines) + $name-only ($(content_lines "$acct_md") lines);  skills: shared $n_shared, $name-only $n_own")
done < "$CL/accounts"

echo
echo "Claude Code accounts:"
printf '  %s\n' "${summary[@]}"
