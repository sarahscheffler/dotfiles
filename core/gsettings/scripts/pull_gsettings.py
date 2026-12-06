#!/usr/bin/env python3
# pull_gsettings.py: the engine behind pull_gsettings.sh (run that; its
# options are listed there).  Copies GNOME changes made on this computer INTO
# the dconf/*.ini files.
#
# What it notices:
#   - a setting in the files whose value is different here: the line is updated
#     in place, and comments and order are kept;
#   - a setting changed here that isn't in the files, in a section the files
#     already have (or any keyboard shortcut): it's added to that section;
#     dconf/pull-ignore.txt silences ones that are app state, not preferences;
#   - custom shortcuts added or removed;
#   - settings for an extension that was just turned on.
#
# Lists of things (turned-on extensions, custom shortcuts, terminal profiles,
# the dock; see GROWING_LISTS) only ever grow when pushed: an item that's on this
# computer but not in the files stays.  pull-ignore.txt can name items pull
# should never add, like an extension wanted on one computer only.
#
# --check lists only what a push would undo (push_gsettings.sh runs it first).
# --for-push FILE prints FILE as push applies it, with those lists merged.
# Only values set on this computer count, not GNOME's defaults, so a computer
# that hasn't been customized has nothing to pull.  (A setting reset to its
# default in the UI therefore isn't noticed.)  The wallpaper isn't pulled.
#
# It also warns about mistakes in the files: values GNOME can't read, settings
# that don't exist, and values of the wrong type.
#
# Exit status: 0 nothing to pull, 1 differences (or you said no), 2 error.

import glob
import json
import os
import re
import subprocess
import sys

try:
	import gi
	gi.require_version("Gio", "2.0")
	from gi.repository import Gio, GLib
except (ImportError, ValueError):
	print("pull_gsettings.py needs Python's GNOME bindings: sudo apt install python3-gi", file=sys.stderr)
	sys.exit(2)

DIR = os.path.expanduser("~/dotfiles/core/gsettings")
INI_DIR = os.path.join(DIR, "dconf")
KEYBOARD = "keyboard.ini"
EXTENSIONS = "extensions.ini"
CUSTOM_DIR = "org/gnome/settings-daemon/plugins/media-keys/custom-keybindings"
CUSTOM_LIST = ("org/gnome/settings-daemon/plugins/media-keys", "custom-keybindings")
CUSTOM_HEADING = "######## Custom shortcuts ########"
SHELL = "org/gnome/shell"
# Lists push adds to but never removes from.  (section, key)
GROWING_LISTS = {
	(SHELL, "enabled-extensions"),
	CUSTOM_LIST,
	("org/gnome/terminal/legacy/profiles:", "list"),
}
# The dock too, when pushing: apps pinned only on this computer stay, after
# the ones from the file.  (Pull handles the dock itself, to keep its order.)
DOCK = (SHELL, "favorite-apps")
SOURCE = Gio.SettingsSchemaSource.get_default()
# Schemas whose settings (shortcuts) are watched even if the files don't
# mention them.  New ones go in keyboard.ini.
KEYBINDING_SCHEMAS = [
	"org.gnome.desktop.wm.keybindings",
	"org.gnome.shell.keybindings",
	"org.gnome.mutter.keybindings",
	"org.gnome.mutter.wayland.keybindings",
	"org.gnome.settings-daemon.plugins.media-keys",
]
# Relocatable schemas: (section prefix, schema id).
RELOCATABLE = [
	(CUSTOM_DIR + "/", "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding"),
	("org/gnome/terminal/legacy/profiles:/:", "org.gnome.Terminal.Legacy.Profile"),
]

_data_home = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
APP_DIRS = [_data_home] + (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") + [
	"/var/lib/snapd/desktop",
	"/var/lib/flatpak/exports/share",
	os.path.expanduser("~/.local/share/flatpak/exports/share"),
]
EXT_DIRS = [os.path.join(_data_home, "gnome-shell/extensions"), "/usr/share/gnome-shell/extensions"]

SECTION_LINE = re.compile(r"^\[(.*)\]\s*$")
KEY_LINE = re.compile(r"^([A-Za-z0-9-]+)\s*=(.*)$")

######## The files ########


class Ini:
	"""A dconf keyfile, kept as lines so edits keep comments and order."""

	def __init__(self, name):
		self.name = name
		self.path = os.path.join(INI_DIR, name)
		try:
			with open(self.path) as f:
				self.lines = f.read().split("\n")
		except FileNotFoundError:
			self.lines = [""]
		self.changed = False

	def entries(self):
		"""(line index, section, key, value text) for each setting."""
		section = None
		for i, line in enumerate(self.lines):
			m = SECTION_LINE.match(line)
			if m:
				section = m.group(1).strip("/")
				continue
			m = KEY_LINE.match(line)
			if m and section is not None:
				yield i, section, m.group(1), m.group(2).strip()

	def sections(self):
		"""Section name -> line index of its [header]."""
		out = {}
		for i, line in enumerate(self.lines):
			m = SECTION_LINE.match(line)
			if m:
				out.setdefault(m.group(1).strip("/"), i)
		return out

	def set_line(self, i, key, value):
		self.lines[i] = f"{key}={value}"
		self.changed = True

	def add_key(self, section, key, value):
		"""Add a setting after the last setting of section."""
		start = self.sections()[section]
		end = start + 1
		for i in range(start + 1, len(self.lines)):
			if SECTION_LINE.match(self.lines[i]):
				break
			if KEY_LINE.match(self.lines[i]):
				end = i + 1
		self.lines[end:end] = [f"{key}={value}"]
		self.changed = True

	def add_section(self, section, items, heading=None, before=None):
		"""Add [section] with items ((key, value) pairs): before the line
		equal to before if there is one, else at the end."""
		block = ([heading] if heading else []) + [f"[{section}]"] + [f"{k}={v}" for k, v in items]
		if before in self.lines:
			at = self.lines.index(before)
			self.lines[at:at] = block + [""]
		else:
			while self.lines and self.lines[-1] == "":
				self.lines.pop()
			self.lines += [""] + block
		self.changed = True

	def remove_section(self, section):
		"""Remove [section] and its settings, up to the next section or
		######## heading."""
		start = self.sections()[section]
		end = start + 1
		while end < len(self.lines) and not SECTION_LINE.match(self.lines[end]) and not self.lines[end].startswith("########"):
			end += 1
		del self.lines[start:end]
		self.changed = True

	def save(self):
		while self.lines and self.lines[-1] == "":
			self.lines.pop()
		with open(self.path, "w") as f:
			f.write("\n".join(self.lines) + "\n")

######## Values and schemas ########


def parse(text):
	"""The GVariant a value means to dconf (which ignores schemas), or None."""
	try:
		return GLib.Variant.parse(None, text, None, None)
	except GLib.Error:
		return None


def list_items(text):
	"""The strings in a list value like ['a', 'b'], or None."""
	v = parse(text) if text is not None else None
	if v is None or not v.is_of_type(GLib.VariantType("as")):
		return None
	return list(v.unpack())


def make_list(items):
	return GLib.Variant("as", items).print_(True)


def same(a, b):
	va, vb = parse(a), parse(b)
	if va is not None and vb is not None:
		return va.equal(vb)
	return a.strip() == b.strip()


def ext_dir(uuid):
	for d in EXT_DIRS:
		if os.path.isdir(os.path.join(d, uuid)):
			return os.path.join(d, uuid)
	return None


def ext_metadata(uuid):
	try:
		with open(os.path.join(ext_dir(uuid), "metadata.json")) as f:
			return json.load(f)
	except (TypeError, OSError, ValueError):
		return {}


def ext_schema(uuid):
	"""The settings schema of an installed extension, or None."""
	sid = ext_metadata(uuid).get("settings-schema")
	if not sid:
		return None
	schemas = os.path.join(ext_dir(uuid), "schemas")
	if os.path.isdir(schemas):
		try:
			found = Gio.SettingsSchemaSource.new_from_directory(schemas, SOURCE, False).lookup(sid, True)
			if found is not None:
				return found
		except GLib.Error:
			pass
	return SOURCE.lookup(sid, True)


def build_schema_map():
	"""Section -> schema, for every schema installed here."""
	out = {}
	non_reloc, _ = SOURCE.list_schemas(True)
	for sid in non_reloc:
		s = SOURCE.lookup(sid, True)
		if s.get_path():
			out[s.get_path().strip("/")] = s
	for d in EXT_DIRS:
		for path in glob.glob(os.path.join(d, "*", "metadata.json")):
			s = ext_schema(os.path.basename(os.path.dirname(path)))
			if s is not None and s.get_path():
				out.setdefault(s.get_path().strip("/"), s)
	return out


SCHEMAS = build_schema_map()


def schema_for(section):
	if section in SCHEMAS:
		return SCHEMAS[section]
	for prefix, sid in RELOCATABLE:
		if section.startswith(prefix):
			return SOURCE.lookup(sid, True)
	return None

######## This computer ########


def dump_computer():
	"""Section -> {key: value text}, for everything set on this computer."""
	out = subprocess.run(["dconf", "dump", "/"], capture_output=True, text=True, check=True).stdout
	kf = GLib.KeyFile()
	kf.load_from_data(out, len(out.encode()), GLib.KeyFileFlags.NONE)
	data = {}
	for group in kf.get_groups()[0]:
		data[group.strip("/")] = {k: kf.get_value(group, k) for k in kf.get_keys(group)[0]}
	return data


def app_installed(app):
	return any(os.path.isfile(os.path.join(d, "applications", app)) for d in APP_DIRS)


def merge_dock(now_text, file_text):
	"""The dock's order here, plus apps from the file that aren't installed
	here (GNOME drops those when you change the dock), each kept after the
	app it followed in the file."""
	now, items = parse(now_text), parse(file_text)
	if now is None or items is None or not now.is_of_type(GLib.VariantType("as")) or not items.is_of_type(GLib.VariantType("as")):
		return now_text
	now, items = list(now.unpack()), list(items.unpack())
	merged = list(now)
	for j, x in enumerate(items):
		if x in merged or app_installed(x):
			continue
		at = 0
		for prev in reversed(items[:j]):
			if prev in merged:
				at = merged.index(prev) + 1
				break
		merged.insert(at, x)
	return GLib.Variant("as", merged).print_(True)


def check_files(files, chosen, warnings):
	"""Warn about duplicates and values GNOME would ignore."""
	where = {}
	for n, ini in files.items():
		for i, sec, key, text in ini.entries():
			if (sec, key) in where:
				warnings.append(f"{n} line {i + 1}: [{sec}] {key} is also in {where[(sec, key)]}; the later file wins")
			where.setdefault((sec, key), n)
		seen = set()
		for i, line in enumerate(ini.lines):
			m = SECTION_LINE.match(line)
			if m:
				sec = m.group(1).strip("/")
				if sec in seen:
					warnings.append(f"{n} line {i + 1}: [{sec}] appears twice in this file; put its settings in one place")
				seen.add(sec)
	for n in chosen:
		for i, line in enumerate(files[n].lines):
			s = line.strip()
			if s and not s.startswith("#") and not SECTION_LINE.match(s) and not KEY_LINE.match(line):
				warnings.append(f"{n} line {i + 1}: not a [section], key=value or # comment, so push skips this whole file")
		for i, sec, key, text in files[n].entries():
			v = parse(text)
			schema = schema_for(sec)
			t = schema.get_key(key).get_value_type() if schema is not None and schema.has_key(key) else None
			fixed = None
			if t is not None:
				try:
					fixed = GLib.Variant.parse(t, text, None, None).print_(True)
				except GLib.Error:
					pass
			if v is None:
				hint = f"  Write it as: {key}={fixed}" if fixed else ""
				warnings.append(f"{n} line {i + 1}: can't read the value of {key}, so push skips this whole file.{hint}")
			elif schema is None:
				pass	# an app or extension that isn't installed here
			elif t is None:
				warnings.append(f"{n} line {i + 1}: [{sec}] has no setting {key} on this computer (typo, or another version?)")
			elif not v.is_of_type(t):
				hint = f"write it as: {key}={fixed}" if fixed else f"it should be a {t.dup_string()}"
				warnings.append(f"{n} line {i + 1}: {key} has the wrong type, so GNOME will ignore it; {hint}")

######## Main ########


def resolve(names):
	"""(all file names, the ones asked for)."""
	all_files = sorted(os.path.basename(p) for p in glob.glob(os.path.join(INI_DIR, "*.ini")))
	if not names:
		return all_files, all_files
	chosen = []
	for n in names:
		n = os.path.basename(n)
		n = n if n.endswith(".ini") else n + ".ini"
		if n not in all_files:
			raise ValueError(f"No file dconf/{n}.  The files are: " + ", ".join(all_files))
		chosen.append(n)
	return all_files, chosen


def for_push(path):
	"""Print the file as push should load it: each list in GROWING_LISTS
	keeps the items this computer has that the file doesn't."""
	computer = dump_computer()
	ini = Ini(os.path.abspath(path))
	for i, sec, key, text in list(ini.entries()):
		if (sec, key) not in GROWING_LISTS and (sec, key) != DOCK:
			continue
		mine, here = list_items(text), list_items(computer.get(sec, {}).get(key))
		if mine is not None and here is not None:
			ini.set_line(i, key, make_list(mine + [x for x in here if x not in mine]))
	sys.stdout.write("\n".join(ini.lines))
	return 0


def main():
	args = sys.argv[1:]
	if args[:1] == ["--for-push"] and len(args) == 2:
		return for_push(args[1])
	check = "--check" in args
	yes = "--yes" in args
	for a in args:
		if a.startswith("--") and a not in ("--check", "--yes"):
			print(f"Unknown option {a}.  See the top of pull_gsettings.sh.", file=sys.stderr)
			return 2
	try:
		all_names, chosen = resolve([a for a in args if not a.startswith("--")])
	except ValueError as e:
		print(e, file=sys.stderr)
		return 2

	files = {n: Ini(n) for n in all_names}
	computer = dump_computer()
	ignored = set()	# "section/key"
	ignored_items = {}	# (section, key) -> list items never to add
	try:
		with open(os.path.join(INI_DIR, "pull-ignore.txt")) as f:
			for line in f:
				parts = line.split(None, 1)
				if not parts or parts[0].startswith("#"):
					continue
				path = parts[0].strip("/")
				if len(parts) == 1:
					ignored.add(path)
				else:
					sec, _, key = path.rpartition("/")
					ignored_items.setdefault((sec, key), set()).add(parts[1].strip())
	except FileNotFoundError:
		pass

	shown = []	# (file name, text)
	edits = []	# (order, function that changes the files)
	warnings = []
	check_files(files, chosen, warnings)

	def note(name, text, edit=None, order=1):
		shown.append((name, text))
		if edit:
			edits.append((order, edit))

	tracked = {}	# (section, key) -> (file name, line index, value text); first file wins
	for n, ini in files.items():
		for i, sec, key, text in ini.entries():
			tracked.setdefault((sec, key), (n, i, text))

	# 1. Settings in the files whose value is different here.  These edit
	# lines in place, so they run first, before line numbers shift.
	for (sec, key), (n, i, text) in tracked.items():
		if n not in chosen:
			continue
		now = computer.get(sec, {}).get(key)
		if now is None:
			continue
		if (sec, key) in GROWING_LISTS:
			mine, here = list_items(text), list_items(now)
			if mine is not None and here is not None:
				skip = ignored_items.get((sec, key), set())
				added = [x for x in here if x not in mine and x not in skip]
				removed = [x for x in mine if x not in here]
				if check:
					# Push keeps extra items, so only removals get undone.
					if removed:
						note(n, f"removed  [{sec}] {key}: {', '.join(removed)}  (push would add back)")
					continue
				if added or removed:
					desc = "; ".join(d for d in (
						"added here: " + ", ".join(added) if added else "",
						"removed here: " + ", ".join(removed) if removed else "") if d)
					new = make_list([x for x in mine if x in here] + added)
					note(n, f"changed  [{sec}] {key}:  {desc}",
						lambda ini=files[n], i=i, key=key, new=new: ini.set_line(i, key, new), 0)
				continue
		if (sec, key) == DOCK:
			mine, here = list_items(text), list_items(now)
			if check and mine is not None and here is not None and here == mine + [x for x in here if x not in mine]:
				continue	# only extra apps at the end, which push keeps
			now = merge_dock(now, text)
		if not same(now, text):
			note(n, f"changed  [{sec}] {key}:  {text}  ->  {now}",
				lambda ini=files[n], i=i, key=key, now=now: ini.set_line(i, key, now), 0)

	# Steps 2-4 only add to the files.  Push leaves settings that aren't in
	# the files alone, so --check skips them: they aren't undone.
	# 2. Settings set here that aren't in the files, in watched sections.
	watched = {}	# section -> file its new settings go in
	for n in ([] if check else chosen):
		for sec in files[n].sections():
			watched.setdefault(sec, n)
	if KEYBOARD in chosen and not check:
		for sid in KEYBINDING_SCHEMAS:
			s = SOURCE.lookup(sid, True)
			if s is not None and s.get_path():
				watched.setdefault(s.get_path().strip("/"), KEYBOARD)
	for sec, n in sorted(watched.items()):
		schema = schema_for(sec)
		new = []
		for key, now in sorted(computer.get(sec, {}).items()):
			if (sec, key) in tracked or f"{sec}/{key}" in ignored or (sec, key) == CUSTOM_LIST:
				continue
			if schema is not None and not schema.has_key(key):
				continue	# left behind by an old version; GNOME ignores it
			new.append((key, now))
			note(n, f"new      [{sec}] {key}={now}")
		if not new:
			continue
		if sec in files[n].sections():
			def edit(ini=files[n], sec=sec, new=new):
				for key, now in new:
					ini.add_key(sec, key, now)
		else:
			def edit(ini=files[n], sec=sec, new=new):
				ini.add_section(sec, new, before=CUSTOM_HEADING)
		edits.append((1, edit))

	# 3. Custom shortcuts added or removed.  (A change to an existing one is
	# step 1.)
	if KEYBOARD in chosen and not check and CUSTOM_LIST[1] in computer.get(CUSTOM_LIST[0], {}):
		listed = parse(computer[CUSTOM_LIST[0]][CUSTOM_LIST[1]])
		listed = [p.strip("/") for p in listed.unpack()] if listed is not None else []
		have = {s for ini in files.values() for s in ini.sections() if s.startswith(CUSTOM_DIR + "/")}
		skip = {p.strip("/") for p in ignored_items.get(CUSTOM_LIST, set())}
		for path in listed:
			if path in have or path in skip:
				continue
			order = {"name": 0, "binding": 1, "command": 2}
			items = sorted(computer.get(path, {}).items(), key=lambda kv: (order.get(kv[0], 3), kv[0]))
			desc = ", ".join(f"{k}={v}" for k, v in items)
			note(KEYBOARD, f"new custom shortcut      {desc}",
				lambda path=path, items=items: files[KEYBOARD].add_section(path, items), 2)
		for path in sorted(have - set(listed)):
			n = next(n for n, ini in files.items() if path in ini.sections())
			if n in chosen:
				note(n, f"removed custom shortcut  [{path}]", lambda ini=files[n], path=path: ini.remove_section(path), 2)

	# 4. Settings for extensions that were just turned on.
	key = (SHELL, "enabled-extensions")
	if not check and key in tracked and tracked[key][0] in chosen and EXTENSIONS in files and key[1] in computer.get(SHELL, {}):
		before = parse(tracked[key][2])
		now = parse(computer[SHELL][key[1]])
		before = set(before.unpack()) if before is not None else set()
		skip = ignored_items.get(key, set())
		for uuid in (now.unpack() if now is not None else []):
			schema = ext_schema(uuid) if uuid not in before and uuid not in skip and ext_dir(uuid) else None
			if schema is None or not schema.get_path():
				continue
			base = schema.get_path().strip("/")
			secs = sorted(s for s in computer if s == base or s.startswith(base + "/"))
			secs = [s for s in secs if not any(s in ini.sections() for ini in files.values())]
			if not secs:
				continue
			name = ext_metadata(uuid).get("name", uuid)
			note(EXTENSIONS, f"new      settings for {name} ({uuid})")

			def edit(secs=secs, name=name):
				for j, s in enumerate(secs):
					files[EXTENSIONS].add_section(s, sorted(computer[s].items()), heading=f"\n######## {name} ########" if j == 0 else None)
			edits.append((2, edit))

	for w in warnings:
		print("Warning: " + w, file=sys.stderr)
	if warnings:
		print(file=sys.stderr)

	if not shown:
		print("Nothing to pull: the files already match this computer." if not check else "Nothing on this computer that a push would undo.")
		return 0
	print("Changes on this computer that aren't in the files:" if not check else "Changes on this computer that a push would undo:")
	last = None
	for name, text in sorted(shown, key=lambda s: s[0]):
		if name != last:
			print(f"\n  dconf/{name}")
			last = name
		print(f"    {text}")
	print()
	if check:
		return 1
	if not yes:
		if not sys.stdin.isatty():
			print("Run pull_gsettings.sh in a terminal to update the files (or add --yes).")
			return 1
		if input("Update the files with these changes? [y/N] ").strip().lower() not in ("y", "yes"):
			print("Files not changed.")
			return 1

	for _, edit in sorted(edits, key=lambda e: e[0]):
		edit()
	written = [n for n, ini in files.items() if ini.changed]
	for n in written:
		files[n].save()
	print("Updated " + ", ".join("dconf/" + n for n in written) + ".")
	return 0


if __name__ == "__main__":
	sys.exit(main())
