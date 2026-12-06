# Claude Code Guidelines

## Git "Writing" commands (commit, push, add, etc)

- Never create git commits without explicit user request. When work is complete, present changes and ask before committing. The user should maintain full control over commits including timing, messages, and history organization.
- Present completed work and state "Ready to commit." or similar, do not run commits yourself.
- Never suggest running `git add` or `git commit` or `git push` or anything else that is "writing" (not "reading") unless the user specifically asks you to.
- Never write your own commit message.
- "Reading" style commands like `git diff` or `git log` or `git cat-file` are OK to use without user confirmation.

## Code style

- Indent with tabs, never spaces.

## Preferred editor

- Use $EDITOR if it exists and we are on CLI.
- If that doesn't work, use neovim.
- If that doesn't work, use vim.
- If that doesn't work, use vi.
- If that doesn't work, use whatever the default is.
