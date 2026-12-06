# claude

Claude Code setup for several accounts (currently personal and CMU):

- a launcher that chooses which folder Claude Code starts in;
- instructions (`CLAUDE.md`) and skills, shared by every account or specific to one.

## Files

```
claude-launcher.bash     the claude / cmuclaude shell functions
accounts                 list of accounts: name, command, config folder
setup_claude.sh          installs everything below; safe to re-run
add_claude_account.sh    walks through adding another account
shared/CLAUDE.md         instructions for EVERY account (always used)
shared/skills/           skills for every account
personal/CLAUDE-personal.md, personal/skills/   personal account (claude) only
cmu/CLAUDE-cmu.md, cmu/skills/                  CMU account (cmuclaude) only
<name>/linked-as-CLAUDE.md   don't edit: what ~/.claude/CLAUDE.md etc. point to
```

**Where to make changes:** edit `shared/CLAUDE.md` or `<name>/CLAUDE-<name>.md`.  These apply from the next Claude Code session, with nothing to re-run.  After adding or removing a skill, re-run `setup_claude.sh`.

## Install

Run `setup_claude.sh`, or enable `claude` in `optional/enabled` and run `setup.sh`.  It does three things:

1. **Launcher.**  It symlinks `claude-launcher.bash` to `~/.claude_launcher.bash`.  `core/bash/bashrc` sources that file, and defines the `personalclaude` alias, only if the symlink exists and a `claude` binary is on PATH.  On a machine where this program is disabled or Claude Code isn't installed, nothing is added to the shell.
2. **Instructions.**  For each account in `accounts`, it symlinks the account's `CLAUDE.md` (`~/.claude/CLAUDE.md`, `~/.cmuclaude/CLAUDE.md`) to `<name>/linked-as-CLAUDE.md`.  Claude Code reads only that one file per account.  So `linked-as-CLAUDE.md` holds a "don't edit this" note plus two `@` imports: `shared/CLAUDE.md`, then `<name>/CLAUDE-<name>.md`.  An existing `CLAUDE.md` that isn't a symlink is moved to `~/backup_dotfiles/CLAUDE.md.<name>` first.  An account file that holds only an HTML comment counts as empty, so Claude Code loads nothing from it, which is fine.
3. **Skills.**  It symlinks each folder in `shared/skills/` and `<name>/skills/` into the account's `skills/` folder, one link per skill.  This leaves Claude Code's own `skills/synced/` (Anthropic's built-in skills, downloaded per account) alone.  Links to skills that have been removed from the repo are cleaned up.  A skill with the same name in `shared/` and an account folder is a warning and is linked for neither.

An account whose config folder doesn't exist yet (you haven't logged in to it on this machine) is skipped.  Run its command once, log in, then re-run `setup_claude.sh`.

At the end, it prints a summary.  Here it shows at a glance whether anything is account-only:

```
Claude Code accounts:
  claude     (~/.claude): CLAUDE.md = shared (15 lines) + personal-only (0 lines);  skills: shared 0, personal-only 0
  cmuclaude  (~/.cmuclaude): CLAUDE.md = shared (15 lines) + cmu-only (0 lines);  skills: shared 0, cmu-only 0
```

Line counts skip blank lines and one-line `<!-- comments -->`.

## Adding an account

Run `add_claude_account.sh`.  It asks for a short name, a command, a config folder, a home base and any extra environment variables.  It shows exactly what it will change and asks before doing it.  Then it creates `<name>/` (with `CLAUDE-<name>.md`, `linked-as-CLAUDE.md` and `skills/`), adds a line to `accounts` and adds a function to the end of `claude-launcher.bash`.  It prints the remaining steps: log in, run `setup_claude.sh`, add the command to the check in `core/bash/bashrc`, add the account to the table below, and commit.

## The launcher

### Commands

| Command | Home base | Extra environment |
|---|---|---|
| `claude` | `~/claude` | none |
| `cmuclaude` | `~/cmuclaude` | `CLAUDE_CONFIG_DIR=~/.cmuclaude`, `BROWSER=~/bin/ask-claude`, `ASK_CLAUDE_OPEN_CONTAINER=claude-cmu` |

- `claude --here ...` starts in the current folder without prompting.  The guard still applies, and `--here` is removed before the real `claude` runs.
- `command claude ...` bypasses the launcher completely.
- The launcher runs in a subshell, so your terminal's folder and environment don't change.
- If the home base doesn't exist, the launcher creates it.

### How the folder is chosen

A folder counts as a **project root** if it contains `.git` (a file or a folder, so submodules and worktrees count), `CLAUDE.md` or a `.claude/` folder.

1. **Pass straight through, with no prompts and no `cd`,** in any of these cases:
	- stdin or stdout is not a terminal (scripts and pipes);
	- `CLAUDECODE` is set;
	- any argument is `-v`, `--version`, `-h` or `--help`;
	- the first argument is a subcommand that doesn't depend on the folder (`update`, `auth`, `doctor`, ...; see `_CL_GLOBAL_CMDS`).

	In the non-terminal case the guard still applies: if the folder is blocked, the launcher starts in the home base instead and prints a one-line warning.
2. **Guard.**  The launcher never starts in `$HOME`, above it, outside it, or in a hidden folder directly under it (such as `~/.config`).  It also refuses anywhere whose real, symlink-resolved path is `/`, `$HOME` or above, or a system folder.  If `~/Projects` is a symlink to `/data/Projects`, that's fine.
3. **Open here** if the current folder is the home base or a project root.
4. **`[Y/n/q]` prompt** if a folder above this one is a project root or the home base.  The nearest one wins.  Enter or `y` opens at that root, `n` stays here, and `q` cancels.
5. **Otherwise, show a menu.**  It lists the current folder's subfolders, numbered and with marker badges, then offers:
	- **A** open in the home base (the default);
	- **B** open here (refused when the guard applies);
	- **C** type a path or a subfolder number (with tab completion);
	- **Q** cancel.

### Settings

These are at the top of `claude-launcher.bash`:

- `_CL_ALLOW_HIDDEN`: hidden folders under `$HOME` that may still be used as a start folder, such as `"$HOME/.config/nvim"`.
- `_CL_GLOBAL_CMDS`: subcommands that always run in place, without prompts.
- `_CL_MAX_LIST`: the most subfolders the menu shows (default 30).
- `_CL_SYSTEM_DIRS`: real paths that are never allowed as a start folder.

To add another account like `cmuclaude`, use `add_claude_account.sh` (see above).
