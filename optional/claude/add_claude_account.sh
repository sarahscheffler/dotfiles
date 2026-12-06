#!/bin/bash
# Walk through adding another Claude Code account (like cmuclaude).
# It asks a few questions, shows what it will change, and asks before changing
# anything.  Then it:
#   1. creates optional/claude/<name>/ with CLAUDE-<name>.md, linked-as-CLAUDE.md
#      and skills/
#   2. adds the account to optional/claude/accounts (used by setup_claude.sh)
#   3. adds a <command>() function to claude-launcher.bash
# and prints the remaining manual steps (log in, run setup_claude.sh, commit).
set -e
CL=$HOME/dotfiles/optional/claude
LAUNCHER=$CL/claude-launcher.bash
ACCOUNTS=$CL/accounts

die() { echo "Error: $*" >&2; exit 1; }

# Ask with a default: ask VAR "question" "default"
ask() {
	local reply
	read -rep "$2${3:+ [$3]}: " reply || exit 1
	printf -v "$1" '%s' "${reply:-$3}"
}

# Turn a leading ~ into $HOME (for checking) or the literal text $HOME (for code).
expand() { printf '%s' "${1/#\~/$HOME}"; }
as_code() {
	local p=${1/#\~/\$HOME}
	p=${p/#$HOME/\$HOME}
	p=${p//\\/\\\\}; p=${p//\"/\\\"}; p=${p//\`/\\\`}
	printf '%s' "$p"
}

existing_names=$(awk '!/^#/ && NF { print $1 }' "$ACCOUNTS")
existing_cmds=$(awk '!/^#/ && NF { print $2 }' "$ACCOUNTS")

echo "Existing accounts:"
awk '!/^#/ && NF { printf "  %-10s %-12s %s\n", $1, $2, $3 }' "$ACCOUNTS"
echo

######## Questions ########

while :; do
	ask name "Short name, used for the folder and CLAUDE-<name>.md (e.g. work)" ""
	if [[ ! "$name" =~ ^[a-z][a-z0-9-]*$ ]]; then
		echo "  Use lowercase letters, digits and dashes, starting with a letter."
	elif [[ "$name" == shared ]] || grep -qxF "$name" <<< "$existing_names" || [ -e "$CL/$name" ]; then
		echo "  '$name' is already taken."
	else
		break
	fi
done

while :; do
	ask cmd "Command that starts it" "${name}claude"
	if [[ ! "$cmd" =~ ^[a-zA-Z_][a-zA-Z0-9_-]*$ ]]; then
		echo "  Not a valid command name."
	elif grep -qxF "$cmd" <<< "$existing_cmds" || grep -qE "^${cmd}\(\)" "$LAUNCHER"; then
		echo "  '$cmd' is already defined."
	elif [[ "$cmd" == claude ]] || type -P "$cmd" >/dev/null; then
		echo "  '$cmd' is already a program on your PATH; pick another name."
	else
		break
	fi
done

ask config "Config folder (CLAUDE_CONFIG_DIR, keeps its login and settings)" "~/.$cmd"
[[ "$(expand "$config")" == "$HOME"/* ]] || die "the config folder must be inside your home folder."
[[ "$(expand "$config")" == "$HOME/.claude" ]] && die "~/.claude is the personal account's config folder."

ask base "Home base (the default start folder)" "~/$cmd"
[[ "$(expand "$base")" == "$HOME"/* ]] || die "the home base must be inside your home folder."

echo
echo "Extra environment variables for this account, one VAR=value per line."
echo "(cmuclaude, for example, sets BROWSER and ASK_CLAUDE_OPEN_CONTAINER.)  Enter on an empty line to finish."
envs=()
while :; do
	ask e "  VAR=value" ""
	[[ -z "$e" ]] && break
	if [[ ! "$e" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then
		echo "  Use the form VAR=value."
		continue
	fi
	[[ "$e" == CLAUDE_CONFIG_DIR=* ]] && { echo "  CLAUDE_CONFIG_DIR is set from the config folder above."; continue; }
	envs+=("$e")
done

######## The new launcher function ########

func="
# $name Claude Code, home $base, with its own config.  Added by add_claude_account.sh.
$cmd() {
	_cl_launch $cmd \"$(as_code "$base")\" \\
		\"CLAUDE_CONFIG_DIR=$(as_code "$config")\" \\"
for e in "${envs[@]}"; do
	func+="
		\"${e%%=*}=$(as_code "${e#*=}")\" \\"
done
func+="
		-- \"\$@\"
}"

######## Confirm ########

echo
echo "This will:"
echo "  1. Create $CL/$name/ with CLAUDE-$name.md, linked-as-CLAUDE.md and skills/"
echo "  2. Add this line to $ACCOUNTS:"
printf '       %-9s %-10s %s\n' "$name" "$cmd" "$config"
echo "  3. Add this to the end of $LAUNCHER:"
sed 's/^/       /' <<< "$func"
echo
ask ok "Go ahead? (y/N)" ""
[[ "$ok" == [yY]* ]] || { echo "Nothing changed."; exit 0; }

######## Do it ########

mkdir -p "$CL/$name/skills"
touch "$CL/$name/skills/.gitkeep"
printf '%s\n' "<!-- Instructions for the $name account (\`$cmd\`) only.  Instructions for every account go in ../shared/CLAUDE.md. -->" \
	> "$CL/$name/CLAUDE-$name.md"
cfg_disp=${config/#"$HOME"/"~"}
cat > "$CL/$name/linked-as-CLAUDE.md" <<EOF
<!--
	DON'T EDIT THIS FILE.  setup_claude.sh symlinks $cfg_disp/CLAUDE.md to it, so
	that Claude Code's $cmd command reads it.  Instead, edit:
		~/dotfiles/optional/claude/shared/CLAUDE.md          for every account
		~/dotfiles/optional/claude/$name/CLAUDE-$name.md    for $cmd only
	Edits there apply from the next Claude Code session; nothing needs re-running.
	Re-run ~/dotfiles/optional/claude/setup_claude.sh only after adding a skill
	or an account.  See ~/dotfiles/optional/claude/README.md.
-->
@~/dotfiles/optional/claude/shared/CLAUDE.md
@~/dotfiles/optional/claude/$name/CLAUDE-$name.md
EOF
printf '%-9s %-10s %s\n' "$name" "$cmd" "$config" >> "$ACCOUNTS"
printf '%s\n' "$func" >> "$LAUNCHER"
bash -n "$LAUNCHER" || die "claude-launcher.bash no longer parses; check the end of the file."

cat <<EOF

Done.  Remaining steps:
  1. Open a new terminal (or run \`src\`) so \`$cmd\` exists.
  2. Run \`$cmd\` once and log in.  This creates $config.
  3. Run $CL/setup_claude.sh.  It links CLAUDE.md and skills for $cmd and
     prints a summary that should now include a line for $cmd.
  4. Put $name-only instructions in $CL/$name/CLAUDE-$name.md
     and $name-only skills in $CL/$name/skills/<skill-name>/.
  5. Add $cmd to the "for _cl_cmd in claude cmuclaude" check in
     ~/dotfiles/core/bash/bashrc, so you get a warning if it ever goes missing.
  6. Add $cmd to the table in $CL/README.md, then commit.
EOF
