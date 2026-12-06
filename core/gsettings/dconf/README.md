# The dconf/*.ini files

## The .ini format

```ini
# Comments go on their own line.
[org/gnome/desktop/interface]
color-scheme='prefer-dark'
idle-delay=uint32 300
xkb-options=@as []
```

- Sections are dconf paths.  To find one, run `dconf watch /` and change the setting in Settings, or let pull add it.
- Values are GVariant syntax.  A few need their type spelled out: empty lists (`@as []`) and unsigned numbers (`uint32 300`).  GNOME ignores a wrong-typed value, so pull and push warn about it and show the fix.
- One bad line or value makes push skip that whole file; pull and push warn about these too.
- Push never removes anything.  Deleting a line leaves that setting as it is on computers that have it (`dconf reset /path/key` resets it), and the lists below only ever get items added.
- Settings for apps a computer doesn't have are stored anyway and take effect once the app is installed.

## The files

- `keyboard.ini`: layout and all shortcuts.  A custom shortcut needs its path in the `custom-keybindings` list plus its own section (`name`, `binding`, `command`).  Push adds the listed shortcuts but leaves ones made on a computer alone.
- `dock.ini`: GNOME hides apps that aren't installed.  Pull keeps them in the file even if GNOME drops them on a computer that lacks them.
- `extensions.ini`: `enabled-extensions` lists the extensions to turn on everywhere, followed by each extension's settings.  Push turns them on but never turns anything off or uninstalls it.  Ubuntu's built-in ones don't need listing.  Log out and back in to start a newly downloaded one.
- `pull-ignore.txt`: what pull never offers to add.  A `section/key` line skips a setting (app state, not a preference).  A `section/key item` line skips one list item, like an extension wanted on one computer only (Citrix is there now).

## What pull notices

- Changed values of settings in the files (updated in place, comments kept).
- New settings in sections the files already have, and any new shortcut.
- Custom shortcuts added or removed, and settings of a newly turned-on extension.

It ignores GNOME's defaults, so a setting reset to its default in the UI isn't noticed; edit the file by hand.  The wallpaper isn't pulled.
