"""Nautilus 4.x extension adding 'Open in Terminal' for local folders."""

import os
import shutil
import subprocess

import gi

if "Nautilus" not in gi.Repository.get_default().get_loaded_namespaces():
    for _version in ("4.1", "4.0"):
        try:
            gi.require_version("Nautilus", _version)
            break
        except ValueError:
            pass

from gi.repository import GObject, Nautilus  # noqa: E402


def _local_path(file_info):
    if file_info is None or file_info.get_uri_scheme() != "file":
        return None
    location = file_info.get_location()
    if location is None:
        return None
    path = location.get_path()
    return path if path and os.path.isdir(path) else None


def _terminal_command(workdir):
    xte = shutil.which("xdg-terminal-exec")
    if xte:
        return [xte, f"--dir={workdir}"]

    for candidate in (
        shutil.which("kitty"),
        os.path.expanduser("~/.local/bin/kitty"),
        os.path.expanduser("~/.local/kitty.app/bin/kitty"),
    ):
        if candidate and os.access(candidate, os.X_OK):
            return [candidate, "--single-instance", "--working-directory", workdir]

    return None


def _open_terminal(_menu_item, workdir):
    cmd = _terminal_command(workdir)
    if cmd:
        subprocess.Popen(cmd, cwd=workdir, start_new_session=True)


class OpenInTerminalExtension(GObject.GObject, Nautilus.MenuProvider):
    def _make_item(self, name, workdir):
        item = Nautilus.MenuItem(
            name=name,
            label="Open in Terminal",
            tip="Open this folder in the default terminal",
        )
        item.connect("activate", _open_terminal, workdir)
        return item

    def get_file_items(self, files):
        if len(files) != 1 or not files[0].is_directory():
            return []
        workdir = _local_path(files[0])
        if not workdir:
            return []
        return [self._make_item("OpenInTerminal::open_folder", workdir)]

    def get_background_items(self, current_folder):
        workdir = _local_path(current_folder)
        if not workdir:
            return []
        return [self._make_item("OpenInTerminal::open_background", workdir)]
