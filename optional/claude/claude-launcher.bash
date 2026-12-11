# claude-launcher.bash: choose the folder Claude Code starts in.
#
# Defines `claude` and `cmuclaude`.  Source this file from ~/.bashrc.
#
#   claude ...          pick a folder by the rules below, then start claude there
#   claude --here ...   start in the current folder, no prompts (guard still applies)
#   command claude ...  skip all of this and run the real claude binary
#
# Rules, in order:
#   - Never start in $HOME, above it, outside it, in a hidden folder directly
#     under it (unless listed in _CL_ALLOW_HIDDEN), or in a system folder.
#   - Start right here if this is the Claude home (~/claude) or has a project
#     marker: [.git], [CLAUDE.md] or [.claude].
#   - If a folder above this one is a project root or the Claude home, ask
#     whether to start there instead (the nearest one wins).
#   - Otherwise, show a menu: 1) Claude home, 2) here, 3) pick a folder, 4/q) cancel.
#
# No prompts when claude is started by a program or by Claude itself (stdin or
# stdout not a terminal, or CLAUDECODE set), or for commands that don't depend
# on the folder (--version, update, auth, ...).

######## Settings ########

# Hidden folders under $HOME that may still be used as a start folder, along
# with everything under them.  Example: ( "$HOME/.config/nvim" )
_CL_ALLOW_HIDDEN=()

# Subcommands that don't depend on the folder: run in place, no prompts.
_CL_GLOBAL_CMDS=" update install doctor auth setup-token daemon agents attach logs respawn rm stop kill auto-mode plugin plugins purge gateway self-hosted-runner "

# Most subfolders listed in the menu.
_CL_MAX_LIST=30

# Real (symlink-resolved) locations that are never a start folder.
_CL_SYSTEM_DIRS=(/bin /boot /dev /etc /lib /lib32 /lib64 /libx32 /proc /run /sbin /snap /sys /usr /var)

######## Display helpers ########

_cl_colors() {
	_CL_R= _CL_B= _CL_D= _CL_S= _CL_PATH= _CL_KEY= _CL_OK= _CL_GIT= _CL_MD= _CL_CL=
	[[ -t 2 ]] || return 0
	local n
	n=$(tput colors 2>/dev/null) || return 0
	[[ "$n" =~ ^[0-9]+$ ]] && (( n >= 8 )) || return 0
	_CL_R=$(tput sgr0)
	_CL_B=$(tput bold)
	_CL_S=$'\e[9m'
	if (( n >= 256 )); then
		_CL_D=$(tput setaf 245) _CL_PATH=$(tput setaf 81) _CL_KEY=$(tput setaf 221)
		_CL_OK=$(tput setaf 113) _CL_GIT=$(tput setaf 209) _CL_MD=$(tput setaf 177) _CL_CL=$(tput setaf 79)
	else
		_CL_D=$(tput setaf 7) _CL_PATH=$(tput setaf 6) _CL_KEY=$(tput setaf 3)
		_CL_OK=$(tput setaf 2) _CL_GIT=$(tput setaf 1) _CL_MD=$(tput setaf 5) _CL_CL=$(tput setaf 6)
	fi
}

# Print a path with $HOME shown as ~.
_cl_tilde() {
	case "$1" in
		"$HOME") printf '~' ;;
		"$HOME"/*) printf '~/%s' "${1#"$HOME"/}" ;;
		*) printf '%s' "$1" ;;
	esac
}

# Print a path in the path color.
_cl_p() {
	printf '%s%s%s' "$_CL_PATH" "$(_cl_tilde "$1")" "$_CL_R"
}

######## Project markers ########

_cl_has_marker() {
	[[ -e "$1/.git" || -f "$1/CLAUDE.md" || -d "$1/.claude" ]]
}

# Print the colored marker badges for a folder, e.g. [.git][CLAUDE.md].
_cl_badges() {
	local d="$1" out=
	[[ -e "$d/.git" ]] && out+="${_CL_GIT}[.git]${_CL_R}"
	[[ -f "$d/CLAUDE.md" ]] && out+="${_CL_MD}[CLAUDE.md]${_CL_R}"
	[[ -d "$d/.claude" ]] && out+="${_CL_CL}[.claude]${_CL_R}"
	printf '%s' "$out"
}

######## Guard ########

# Succeed if claude may start in this folder (a logical path, as you see it).
# On failure, _CL_WHY says why.
_cl_allowed() {
	local p="$1" rel top a s phys hphys ok=
	_CL_WHY=
	if [[ "$p" == "$HOME" ]]; then
		_CL_WHY="your home folder"; return 1
	fi
	if [[ "$p" != "$HOME"/* ]]; then
		_CL_WHY="outside your home folder"; return 1
	fi
	rel=${p#"$HOME"/}
	top=${rel%%/*}
	if [[ "$top" == .* ]]; then
		for a in "${_CL_ALLOW_HIDDEN[@]}"; do
			if [[ "$p" == "$a" || "$p" == "$a"/* ]]; then ok=1; break; fi
		done
		if [[ -z "$ok" ]]; then
			_CL_WHY="a hidden folder"; return 1
		fi
	fi
	phys=$(cd -P -- "$p" 2>/dev/null && pwd -P) || { _CL_WHY="not a folder"; return 1; }
	hphys=$(cd -P -- "$HOME" 2>/dev/null && pwd -P)
	# Really inside home (even if home itself lives under /var, as on some distros).
	[[ "$phys" == "$hphys"/* ]] && return 0
	if [[ "$phys" == / || "$phys" == "$hphys" || "$hphys" == "$phys"/* ]]; then
		_CL_WHY="really your home folder or above it"; return 1
	fi
	for s in "${_CL_SYSTEM_DIRS[@]}"; do
		if [[ "$phys" == "$s" || "$phys" == "$s"/* ]]; then
			_CL_WHY="really in system folder $s"; return 1
		fi
	done
	# A symlink to somewhere else, like /data/Projects: fine.
	return 0
}

######## Finding a root above here ########

# Walk up from the given folder, stopping before $HOME.  The first folder that
# is the Claude home or has a project marker goes in _CL_ROOT.
_cl_find_root() {
	local base="$1" d="$2"
	_CL_ROOT=
	while :; do
		d=${d%/*}
		[[ "$d" == "$HOME"/* ]] || return 1
		if [[ "$d" == "$base" ]] || _cl_has_marker "$d"; then
			_cl_allowed "$d" || return 1
			_CL_ROOT=$d
			return 0
		fi
	done
}

######## Prompts ########

# Read one key into _CL_KEYIN, swallowing arrow keys and other escape sequences.
_cl_key() {
	local c
	while :; do
		IFS= read -rsn1 _CL_KEYIN || exit 1
		if [[ "$_CL_KEYIN" == $'\e' ]]; then
			# Swallow exactly one escape sequence, like ESC [ A for an arrow key.
			IFS= read -rsn1 -t 0.05 c || continue
			if [[ "$c" == [[O] ]]; then
				while IFS= read -rsn1 -t 0.05 c; do
					[[ "$c" == [@-~] ]] && break
				done
			fi
			continue
		fi
		return 0
	done
}

_cl_cancel() {
	printf '%sCancelled.%s\n' "$_CL_D" "$_CL_R" >&2
	exit 1
}

# Ask whether to start at the root above here.  Sets _CL_PICK.
_cl_ask_root() {
	local name="$1" base="$2" cwd="$3" root="$4" what
	if [[ "$root" == "$base" ]]; then
		what="your Claude home $(_cl_p "$root")"
	else
		what=$(_cl_p "$root")
	fi
	local badges
	badges=$(_cl_badges "$root")
	{
		printf '\n%s%s%s %s·%s you are in %s  %s(no markers)%s\n' \
			"$_CL_B" "$name" "$_CL_R" "$_CL_D" "$_CL_R" "$(_cl_p "$cwd")" "$_CL_D" "$_CL_R"
		printf '  This is inside %s%s\n\n' "$what" "${badges:+ $badges}"
		printf '  Open at %s instead?  %s[Y]%s %s   %sn%s stay in %s   %sq%s cancel: ' \
			"$(_cl_p "$root")" "$_CL_OK$_CL_B" "$_CL_R" "${root##*/}" \
			"$_CL_B" "$_CL_R" "${cwd#"$root"/}" "$_CL_B" "$_CL_R"
	} >&2
	while :; do
		_cl_key
		case "$_CL_KEYIN" in
			''|y|Y) printf 'y\n' >&2; _CL_PICK=$root; return 0 ;;
			n|N) printf 'n\n' >&2; _CL_PICK=$cwd; return 0 ;;
			q|Q) printf 'q\n' >&2; _cl_cancel ;;
		esac
	done
}

# Ask for a folder (option 3).  Sets _CL_PICK, or fails to go back to the menu.
_cl_ask_path() {
	local cwd="$1"; shift
	local -a subs=("$@")
	local input target num prompt o=$'\001' c=$'\002'
	# \001 and \002 tell readline the color codes take no space.
	prompt="  Folder ${o}${_CL_D}${c}(path or number, Enter to go back)${o}${_CL_R}${c}: "
	while :; do
		IFS= read -re -p "$prompt" input || exit 1
		[[ -z "$input" ]] && return 1
		num=0
		[[ "$input" =~ ^[0-9]+$ ]] && num=$(( 10#$input ))
		if (( num >= 1 && num <= ${#subs[@]} )); then
			target=${subs[num-1]}
		else
			[[ "$input" == "~" ]] && input=$HOME
			[[ "$input" == "~/"* ]] && input="$HOME/${input#"~/"}"
			[[ "$input" == /* ]] || input="$cwd/$input"
			if ! target=$(CDPATH= cd -L -- "$input" 2>/dev/null && pwd -L); then
				printf '  No folder at %s.\n' "$(_cl_p "$input")" >&2
				continue
			fi
		fi
		if ! _cl_allowed "$target"; then
			printf "  Can't open in %s: %s.\n" "$(_cl_p "$target")" "$_CL_WHY" >&2
			continue
		fi
		_CL_PICK=$target
		return 0
	done
}

# The 1/2/3/4 menu.  Sets _CL_PICK.
_cl_menu() {
	local name="$1" base="$2" cwd="$3" ok="$4" why="$5"
	local -a subs=()
	local d i w=0 n shown note
	shopt -s nullglob
	for d in "$cwd"/*/; do
		subs+=("${d%/}")
	done
	shown=${#subs[@]}
	(( shown > _CL_MAX_LIST )) && shown=$_CL_MAX_LIST
	for (( i = 0; i < shown; i++ )); do
		n=${subs[i]##*/}
		(( ${#n} + 1 > w )) && w=$(( ${#n} + 1 ))
	done
	(( w > 40 )) && w=40

	if [[ -n "$ok" ]]; then
		note="(no project markers)"
	else
		note="(can't open here: $why)"
	fi
	{
		printf '\n%s%s%s %s·%s you are in %s  %s%s%s\n\n' \
			"$_CL_B" "$name" "$_CL_R" "$_CL_D" "$_CL_R" "$(_cl_p "$cwd")" "$_CL_D" "$note" "$_CL_R"
		if (( ${#subs[@]} == 0 )); then
			printf '  %s(no subfolders)%s\n' "$_CL_D" "$_CL_R"
		else
			printf '  %sSubfolders:%s\n' "$_CL_D" "$_CL_R"
			for (( i = 0; i < shown; i++ )); do
				printf '    %s%2d%s  %-*s %s\n' "$_CL_KEY" $(( i + 1 )) "$_CL_R" \
					"$w" "${subs[i]##*/}/" "$(_cl_badges "${subs[i]}")"
			done
			if (( ${#subs[@]} > shown )); then
				printf '    %s+ %d more%s\n' "$_CL_D" $(( ${#subs[@]} - shown )) "$_CL_R"
			fi
		fi
		printf '\n'
		printf '  %s1%s  Open in %s  %s(default)%s\n' "$_CL_OK$_CL_B" "$_CL_R" "$(_cl_p "$base")" "$_CL_OK" "$_CL_R"
		if [[ -n "$ok" ]]; then
			printf '  %s2%s  Open here, in %s\n' "$_CL_B" "$_CL_R" "$(_cl_p "$cwd")"
		else
			printf '  %s%s2  Open here%s  %snot allowed: %s%s\n' "$_CL_D" "$_CL_S" "$_CL_R" "$_CL_D" "$why" "$_CL_R"
		fi
		if (( ${#subs[@]} > 0 )); then
			printf '  %s3%s  Pick a folder: type a path or a number above\n' "$_CL_B" "$_CL_R"
		else
			printf '  %s3%s  Pick a folder: type a path\n' "$_CL_B" "$_CL_R"
		fi
		printf '  %s4/q%s  Cancel\n\n' "$_CL_B" "$_CL_R"
	} >&2

	while :; do
		printf '  Choice %s[1]%s: ' "$_CL_OK" "$_CL_R" >&2
		while :; do
			_cl_key
			case "$_CL_KEYIN" in
				''|1) printf '1\n' >&2; _CL_PICK=$base; return 0 ;;
				2)
					printf '2\n' >&2
					if [[ -n "$ok" ]]; then
						_CL_PICK=$cwd; return 0
					fi
					printf "  Can't open here: %s.\n" "$why" >&2
					break ;;
				3)
					printf '3\n' >&2
					_cl_ask_path "$cwd" "${subs[@]}" && return 0
					break ;;
				4|q|Q) printf '4\n' >&2; _cl_cancel ;;
			esac
		done
	done
}

######## Sandbox read access ########

# Let sandboxed commands read the start folder.  User settings deny reading
# ~/, so each start folder gets an absolute allowRead entry in its own
# .claude/settings.local.json (the rest of that file is kept).  The file is
# also kept out of git through .git/info/exclude.  Failures only warn:
# without the entry the sandbox can't read the folder, which fails safe.
_cl_sandbox_allow() {
	local dir file tmp exclude
	if ! command -v jq >/dev/null; then
		printf 'claude: jq not found; sandbox read access not set for %s\n' "$1" >&2
		return 1
	fi
	dir=$(cd -P -- "$1" 2>/dev/null && pwd -P) || return 1
	file="$dir/.claude/settings.local.json"
	if [[ ! -s "$file" ]]; then
		mkdir -p -- "$dir/.claude" && printf '{}\n' > "$file" || {
			printf "claude: can't create %s\n" "$file" >&2
			return 1
		}
	fi
	if ! jq -e --arg d "$dir" '(.sandbox.filesystem.allowRead // []) | index($d) != null' "$file" >/dev/null 2>&1; then
		tmp=$(mktemp "$file.XXXXXX") || return 1
		if jq --tab --arg d "$dir" \
			'.sandbox.filesystem.allowRead = ((.sandbox.filesystem.allowRead // []) + [$d])' \
			"$file" > "$tmp" 2>/dev/null; then
			mv -- "$tmp" "$file"
		else
			rm -f -- "$tmp"
			printf "claude: can't update %s (not valid JSON?)\n" "$file" >&2
			return 1
		fi
	fi
	if git -C "$dir" rev-parse --git-dir >/dev/null 2>&1 &&
		! git -C "$dir" check-ignore -q -- "$file"; then
		exclude=$(git -C "$dir" rev-parse --path-format=absolute --git-path info/exclude) &&
			mkdir -p -- "${exclude%/*}" &&
			printf '**/.claude/settings.local.json\n' >> "$exclude"
	fi
	return 0
}

# Add sandbox read access to existing folders: claude-sandbox-allow [DIR ...]
# (the current folder if none given).
claude-sandbox-allow() {
	local d rc=0
	(( $# > 0 )) || set -- "$PWD"
	for d in "$@"; do
		if _cl_sandbox_allow "$d"; then
			printf 'Sandbox read access set for %s\n' "$(cd -P -- "$d" && pwd -P)"
		else
			rc=1
		fi
	done
	return $rc
}

######## Launching ########

# cd and replace this (sub)shell with the real claude.  `exec` never runs shell
# functions, so this always reaches the claude binary on PATH.
_cl_exec() {
	local name="$1" dir="$2"; shift 2
	cd -- "$dir" || exit 1
	_cl_sandbox_allow "$dir"
	if [[ -t 2 ]]; then
		printf '%s→%s %s%s%s in %s\n' "$_CL_D" "$_CL_R" "$_CL_B" "$name" "$_CL_R" "$(_cl_p "$dir")" >&2
	fi
	exec claude "$@"
}

_cl_main() {
	local name="$1" base="$2"; shift 2
	local here= a ok= why cwd=$PWD
	local -a args=()
	for a in "$@"; do
		if [[ "$a" == --here ]]; then here=1; else args+=("$a"); fi
	done
	set -- "${args[@]}"

	# Commands that don't depend on the folder: run in place.
	for a in "$@"; do
		case "$a" in
			-v|--version|-h|--help) exec claude "$@" ;;
		esac
	done
	if (( $# > 0 )) && [[ "$_CL_GLOBAL_CMDS" == *" $1 "* ]]; then
		exec claude "$@"
	fi

	_cl_colors
	_cl_allowed "$cwd" && ok=1
	why=$_CL_WHY

	# Started by a program or by Claude itself: no prompts.
	if [[ -n "${CLAUDECODE:-}" ]] || ! [[ -t 0 && -t 1 ]]; then
		if [[ -n "$ok" ]]; then
			_cl_sandbox_allow "$cwd"
			exec claude "$@"
		fi
		printf "%s: can't start in %s (%s); starting in %s instead.\n" \
			"$name" "$(_cl_tilde "$cwd")" "$why" "$(_cl_tilde "$base")" >&2
		mkdir -p -- "$base"
		_cl_exec "$name" "$base" "$@"
	fi

	mkdir -p -- "$base"

	if [[ -n "$here" ]]; then
		if [[ -z "$ok" ]]; then
			printf "%s --here: can't open in %s (%s).  Run without --here to pick a folder.\n" \
				"$name" "$(_cl_tilde "$cwd")" "$why" >&2
			exit 1
		fi
		_cl_exec "$name" "$cwd" "$@"
	fi

	if [[ -n "$ok" ]]; then
		if [[ "$cwd" == "$base" ]] || _cl_has_marker "$cwd"; then
			_cl_exec "$name" "$cwd" "$@"
		fi
		if _cl_find_root "$base" "$cwd"; then
			_cl_ask_root "$name" "$base" "$cwd" "$_CL_ROOT"
			_cl_exec "$name" "$_CL_PICK" "$@"
		fi
	fi

	_cl_menu "$name" "$base" "$cwd" "$ok" "$why"
	_cl_exec "$name" "$_CL_PICK" "$@"
}

# _cl_launch NAME BASE [VAR=value ...] -- [claude args ...]
# Runs in a subshell, so your terminal's folder and variables don't change.
_cl_launch() {
	local name="$1" base="$2"; shift 2
	local -a envs=()
	while (( $# > 0 )) && [[ "$1" != -- ]]; do
		envs+=("$1"); shift
	done
	(( $# > 0 )) && shift
	(
		for e in "${envs[@]}"; do export "$e"; done
		_cl_main "$name" "$base" "$@"
	)
}

######## Commands ########
# One function per account.  Each also needs a line in ./accounts, so that
# setup_claude.sh sets up its CLAUDE.md and skills.  add_claude_account.sh
# adds both.

# Personal Claude Code, home ~/claude.
claude() {
	_cl_launch claude "$HOME/claude" -- "$@"
}

# CMU Claude Code, home ~/cmuclaude, with its own config.
cmuclaude() {
	_cl_launch cmuclaude "$HOME/cmuclaude" \
		"CLAUDE_CONFIG_DIR=$HOME/.cmuclaude" \
		"BROWSER=$HOME/bin/ask-claude" \
		"ASK_CLAUDE_OPEN_CONTAINER=claude-cmu" \
		-- "$@"
}
