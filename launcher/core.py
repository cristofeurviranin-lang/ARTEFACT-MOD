"""Shared logic for the player launcher (joueur.pyw) and the admin tool (admin.pyw).

A *client* is a game client (IW8, Cold War, BO7, LUMEN...). Each one has a mods folder on the
player's PC. A *mod* belongs to one client and is a set of files dropped in that folder:
installing writes the files, uninstalling deletes them. Installed mods are active right away.

Files next to this script:
  settings.json   shipped to players, written by the admin tool: {"update_url": ...}
  state.json      local to each PC: client folders, auto-update, last manifest seen
  workspace/      admin only: workspace/<client>/<mod>/mod.json + the mod's files
  depot/          admin only: what gets pushed to GitHub (manifest.json + mods/)
"""

import array
import atexit
import ctypes
import datetime
import hashlib
import json
import math
import os
import queue
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import wave
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
SETTINGS_PATH = os.path.join(HERE, "settings.json")
STATE_PATH = os.path.join(HERE, "state.json")
WORKSPACE = os.path.join(HERE, "workspace")
DEPOT = os.path.join(HERE, "depot")
DIST = os.path.join(HERE, "dist")
CUSTOM_CLIENTS_PATH = os.path.join(WORKSPACE, "clients.json")

TIMEOUT = 15
PLAYER_FILES = ["core.py", "ui.py", "joueur.pyw"]

# files a mod may contain: scripts and data only, never programs
ALLOWED_EXTENSIONS = {
    ".gsc", ".gsh", ".gscbin", ".gscc", ".csc", ".lua", ".luac", ".json", ".csv", ".txt", ".cfg", ".ini",
    ".str", ".ff", ".pak", ".xml", ".png", ".jpg", ".dds", ".wav", ".ogg", ".bik",
}
# what the first launchers accept: a mod with any other file goes to "mods_extra" in the
# manifest, which they never read (they would reject the whole manifest and never update)
LEGACY_EXTENSIONS = ALLOWED_EXTENSIONS - {".gscc"}
SAFE_PART = re.compile(r"^[A-Za-z0-9_\-. ]+$")
SAFE_ID = re.compile(r"^[a-z0-9_\-]+$")

# built-in clients; the manifest (and the admin's clients.json) can add more
# pick: "game" = the player chooses the game folder and mods go in mods_subdir,
#       "mods" = the player chooses the mods folder itself
BUILTIN_CLIENTS = [
    {"id": "iw8", "name": "IW8 Warzone", "short": "IW8", "color": "#3aa0ff",
     "description": "Modern Warfare 2019 and Warzone on IW8-Mod.",
     "pick": "game", "marker": "! Start MW2019.bat", "mods_subdir": ".iw8-mod/custom_scripts",
     "folder_hint": "your Modern Warfare game folder (the one with \"! Start MW2019.bat\")"},
    {"id": "coldwar", "name": "Cold War", "short": "CW", "color": "#f2f2f2",
     "description": "Black Ops Cold War client.",
     "pick": "mods", "folder_hint": "the folder where your Cold War client loads mods"},
    {"id": "bo7", "name": "Black Ops 7", "short": "BO7", "color": "#2f8cff", "color2": "#ff7a1a",
     "description": "Black Ops 7 client.",
     "pick": "mods", "folder_hint": "the folder where your BO7 client loads mods"},
    {"id": "lumen", "name": "LUMEN", "short": "LU", "color": "#ff3b3b",
     "description": "Modern Warfare III on the LUMEN client.",
     "pick": "mods", "folder_hint": "the folder where LUMEN loads mods"},
]

APP_NAME = "ARTEFACT V1 LAUNCHER"
DISCORD_URL = "https://discord.gg/EmMRBTQdvj"


# ---------------------------------------------------------------- json files

def read_json(path, default):
    data = dict(default)
    try:
        with open(path, "r", encoding="utf-8") as f:
            loaded = json.load(f)
        if isinstance(loaded, dict):
            data.update(loaded)
    except (OSError, ValueError):
        pass
    return data


def write_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)


def load_settings():
    return read_json(SETTINGS_PATH, {"update_url": ""})


def save_settings(settings):
    write_json(SETTINGS_PATH, settings)


def load_state():
    state = read_json(STATE_PATH, {"folders": {}, "auto_update": True, "manifest": None})
    # launcher v1 kept the IW8 game folder as "game_dir"
    if state.get("game_dir") and "iw8" not in state["folders"]:
        state["folders"]["iw8"] = state["game_dir"]
    state.pop("game_dir", None)
    return state


def save_state(state):
    write_json(STATE_PATH, state)


# ---------------------------------------------------------------- clients and folders

def merge_clients(*lists):
    """Built-in clients first, then any new ones; later lists override fields of earlier ones."""
    merged = {}
    order = []
    for clients in (BUILTIN_CLIENTS,) + lists:
        for client in clients or []:
            cid = client.get("id", "")
            if not SAFE_ID.match(cid):
                continue
            if cid not in merged:
                order.append(cid)
                merged[cid] = {"pick": "mods", "short": cid[:3].upper(), "color": "#8b93a1",
                               "description": "", "folder_hint": "the folder where this client loads mods"}
            merged[cid].update(client)
    return [merged[cid] for cid in order]


def find_game_folder(marker):
    """For "game" clients: the launcher folder sits inside the game folder or next to it."""
    for base in (HERE, os.path.dirname(HERE)):
        if os.path.isfile(os.path.join(base, marker)):
            return base
        try:
            names = os.listdir(base)
        except OSError:
            continue
        for name in names:
            path = os.path.join(base, name)
            if os.path.isfile(os.path.join(path, marker)):
                return path
    return ""


def chosen_folder(client, state):
    """The folder the player picked (or that was auto-detected), or ""."""
    folder = state["folders"].get(client["id"], "")
    if client.get("pick") == "game":
        marker = client.get("marker", "")
        if not (folder and os.path.isfile(os.path.join(folder, marker))):
            folder = find_game_folder(marker) if marker else ""
    elif folder and not os.path.isdir(folder):
        folder = ""
    return folder


def validate_folder(client, path):
    """Returns an error message, or "" when the folder is fine for this client."""
    if not path or not os.path.isdir(path):
        return "This folder doesn't exist."
    if client.get("pick") == "game" and not os.path.isfile(os.path.join(path, client.get("marker", ""))):
        return "Wrong folder: it must contain \"%s\"." % client.get("marker", "")
    return ""


def mods_folder(client, state):
    folder = chosen_folder(client, state)
    if not folder:
        return ""
    if client.get("pick") == "game":
        return os.path.join(folder, *client.get("mods_subdir", "").split("/"))
    return folder


# ---------------------------------------------------------------- mod files

def safe_relpath(path):
    """Checks a relative path coming from a manifest; returns it with OS separators or raises."""
    parts = path.split("/")
    if not path or any(not SAFE_PART.match(p) or p in (".", "..") for p in parts):
        raise ValueError("unsafe file path: %r" % path)
    if os.path.splitext(path)[1].lower() not in ALLOWED_EXTENSIONS:
        raise ValueError("file type not allowed: %r" % path)
    return os.path.join(*parts)


_hash_cache = {}


def sha256_of(path):
    """File checksum, remembered until the file's size or modification time changes
    (the launcher checks every mod's files each time a page is shown)."""
    info = os.stat(path)
    key = (os.path.abspath(path), info.st_size, info.st_mtime_ns)
    if key not in _hash_cache:
        digest = hashlib.sha256()
        with open(path, "rb") as f:
            for chunk in iter(lambda: f.read(1 << 20), b""):
                digest.update(chunk)
        _hash_cache[key] = digest.hexdigest()
    return _hash_cache[key]


def mod_status(mod, folder):
    """"missing" (not installed), "installed" (up to date) or "update" (installed, files differ)."""
    present = 0
    up_to_date = True
    for entry in mod["files"]:
        path = os.path.join(folder, safe_relpath(entry["path"]))
        if os.path.exists(path):
            present += 1
            if sha256_of(path) != entry["sha256"]:
                up_to_date = False
        elif os.path.exists(path + ".disabled"):  # switched off by the old launcher
            present += 1
            up_to_date = False
        else:
            up_to_date = False
    if present == 0:
        # the old mods this one replaces are still active: offer it as their update
        return "update" if replaced_files(mod, folder) else "missing"
    return "installed" if up_to_date else "update"


def replaced_files(mod, folder):
    """Active files of older mods this mod replaces (e.g. three scripts merged into one)."""
    paths = [os.path.join(folder, safe_relpath(rel)) for rel in mod.get("replaces", [])]
    return [p for p in paths if os.path.exists(p)]


def remove_replaced(mod, folder):
    for rel in mod.get("replaces", []):
        target = os.path.join(folder, safe_relpath(rel))
        for path in (target, target + ".disabled"):
            if os.path.exists(path):
                os.remove(path)


# ---------------------------------------------------------------- network (player side)

def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": "mod-launcher"})
    with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
        return response.read()


def check_mod(mod):
    """Raises if one mod of the manifest is malformed or unsafe."""
    if not SAFE_ID.match(str(mod.get("id", ""))) or not SAFE_ID.match(str(mod.get("client", ""))):
        raise ValueError("invalid mod id")
    if not isinstance(mod.get("files"), list) or not mod["files"]:
        raise ValueError("mod %s has no files" % mod["id"])
    for entry in mod["files"]:
        safe_relpath(str(entry.get("path", "")))
        if not re.match(r"^[0-9a-f]{64}$", str(entry.get("sha256", ""))):
            raise ValueError("bad checksum in %s" % mod["id"])
    if not isinstance(mod.get("replaces", []), list):
        raise ValueError("bad replaces list in %s" % mod["id"])
    for rel in mod.get("replaces", []):
        safe_relpath(str(rel))


def check_manifest(manifest):
    """Raises if the manifest is malformed or a launcher file is unsafe. Mods are merged from "mods"
    and "mods_extra" (mods with files the first launchers reject: they only read "mods", so they
    can still update themselves); a mod this launcher cannot accept is left out, not the whole file."""
    if not isinstance(manifest, dict) or not isinstance(manifest.get("mods"), list):
        raise ValueError("invalid update file")
    extra = manifest.get("mods_extra", [])
    if not isinstance(extra, list):
        raise ValueError("invalid update file")
    accepted = []
    for mod in manifest["mods"] + extra:
        try:
            check_mod(mod)
        except (ValueError, TypeError, AttributeError):
            continue
        accepted.append(mod)
    manifest["mods"] = accepted
    manifest.pop("mods_extra", None)
    for entry in launcher_entries(manifest):
        safe_launcher_path(str(entry.get("path", "")))
        if not re.match(r"^[0-9a-f]{64}$", str(entry.get("sha256", ""))):
            raise ValueError("bad checksum in launcher files")
    return manifest


def fetch_manifest(url):
    return check_manifest(json.loads(fetch(url).decode("utf-8")))


def resolve_url(manifest_url, file_url):
    """File URLs in the manifest may be relative to the manifest itself."""
    if re.match(r"^[a-z]+://", file_url):
        return file_url
    return manifest_url.rsplit("/", 1)[0] + "/" + file_url


def install_mod(mod, folder, manifest_url, progress=lambda done, total: None):
    """Downloads every file of the mod into the client's mods folder (only the ones that changed)."""
    files = mod["files"]
    for index, entry in enumerate(files):
        progress(index, len(files))
        target = os.path.join(folder, safe_relpath(entry["path"]))
        if os.path.exists(target + ".disabled"):
            os.remove(target + ".disabled")
        if os.path.exists(target) and sha256_of(target) == entry["sha256"]:
            continue
        data = fetch(resolve_url(manifest_url, entry["url"]))
        if hashlib.sha256(data).hexdigest() != entry["sha256"]:
            raise ValueError("%s arrived damaged, try again later" % entry["path"])
        os.makedirs(os.path.dirname(target), exist_ok=True)
        # write next to the target then swap, so a failed download never leaves a half file
        handle, temp_path = tempfile.mkstemp(dir=os.path.dirname(target), suffix=".part")
        with os.fdopen(handle, "wb") as f:
            f.write(data)
        os.replace(temp_path, target)
    # only once the new files are in place, so a failed download never leaves the player with nothing
    remove_replaced(mod, folder)
    progress(len(files), len(files))


def uninstall_mod(mod, folder):
    for entry in mod["files"]:
        target = os.path.join(folder, safe_relpath(entry["path"]))
        for path in (target, target + ".disabled"):
            if os.path.exists(path):
                os.remove(path)
    remove_replaced(mod, folder)


# ---------------------------------------------------------------- launcher self-update

ASSET_NAME = re.compile(r"^[A-Za-z0-9_\-]+\.(png|wav)$")


def safe_launcher_path(path):
    """Only the player launcher's own files may be replaced: its three scripts, its artwork and sounds."""
    if path in PLAYER_FILES or (path.startswith("assets/") and ASSET_NAME.match(path[len("assets/"):])):
        return os.path.join(*path.split("/"))
    raise ValueError("unexpected launcher file: %r" % path)


def launcher_files():
    """Relative paths of everything that makes up the player launcher."""
    files = list(PLAYER_FILES)
    assets = os.path.join(HERE, "assets")
    if os.path.isdir(assets):
        files += ["assets/" + n for n in sorted(os.listdir(assets)) if ASSET_NAME.match(n)]
    return files


def launcher_entries(manifest):
    # "media" holds files the first launcher version (PNG only) would reject; it never reads that key
    launcher = manifest.get("launcher", {})
    return launcher.get("files", []) + launcher.get("media", [])


def is_admin_install():
    """The admin's own folder is the source of the launcher: it must never overwrite itself."""
    return os.path.exists(os.path.join(HERE, "admin.pyw"))


def update_launcher(manifest, manifest_url):
    """Replaces the launcher's files that differ from the published ones. Returns the paths replaced.

    Everything is downloaded and checked first, then written, so a failed download changes nothing.
    """
    if is_admin_install():
        return []
    downloads = []
    for entry in launcher_entries(manifest):
        target = os.path.join(HERE, safe_launcher_path(entry["path"]))
        if os.path.exists(target) and sha256_of(target) == entry["sha256"]:
            continue
        data = fetch(resolve_url(manifest_url, entry["url"]))
        if hashlib.sha256(data).hexdigest() != entry["sha256"]:
            raise ValueError("launcher update arrived damaged, try again later")
        downloads.append((entry["path"], target, data))
    for _path, target, data in downloads:
        os.makedirs(os.path.dirname(target), exist_ok=True)
        handle, temp_path = tempfile.mkstemp(dir=os.path.dirname(target), suffix=".part")
        with os.fdopen(handle, "wb") as f:
            f.write(data)
        os.replace(temp_path, target)
    return [path for path, _target, _data in downloads]


# ---------------------------------------------------------------- workspace (admin side)

def load_custom_clients():
    return read_json(CUSTOM_CLIENTS_PATH, {"clients": []})["clients"]


def save_custom_clients(clients):
    write_json(CUSTOM_CLIENTS_PATH, {"clients": clients})


def all_clients_admin():
    return merge_clients(load_custom_clients())


def slug(text):
    return re.sub(r"[^a-z0-9]+", "_", text.lower()).strip("_")[:40]


def mod_dir(client_id, mod_id):
    return os.path.join(WORKSPACE, client_id, mod_id)


def workspace_mods(client_id):
    """[(mod_id, info, [relative file paths])] for one client."""
    base = os.path.join(WORKSPACE, client_id)
    result = []
    try:
        names = sorted(os.listdir(base))
    except OSError:
        return result
    for mod_id in names:
        folder = os.path.join(base, mod_id)
        if not os.path.isdir(folder) or not SAFE_ID.match(mod_id):
            continue
        info = read_json(os.path.join(folder, "mod.json"),
                         {"title": mod_id, "description": "", "published": True, "sync_from_game": False})
        files = []
        for root, _dirs, filenames in os.walk(folder):
            for name in filenames:
                if name == "mod.json":
                    continue
                files.append(os.path.relpath(os.path.join(root, name), folder).replace(os.sep, "/"))
        result.append((mod_id, info, sorted(files)))
    return result


def save_mod_info(client_id, mod_id, info):
    write_json(os.path.join(mod_dir(client_id, mod_id), "mod.json"), info)


def create_mod(client_id, title):
    mod_id = slug(title)
    if not mod_id:
        raise ValueError("give the mod a name")
    folder = mod_dir(client_id, mod_id)
    if os.path.exists(folder):
        raise ValueError("a mod with this name already exists")
    os.makedirs(folder)
    save_mod_info(client_id, mod_id, {"title": title, "description": "", "published": True})
    return mod_id


def sync_from_game(client, state):
    """IW8 mods flagged sync_from_game take the latest copy of their files from the admin's game."""
    folder = mods_folder(client, state)
    if not folder:
        return
    for mod_id, info, files in workspace_mods(client["id"]):
        if not info.get("sync_from_game"):
            continue
        for rel in files:
            source = os.path.join(folder, *rel.split("/"))
            if not os.path.exists(source):
                source += ".disabled"
            if os.path.exists(source):
                shutil.copyfile(source, os.path.join(mod_dir(client["id"], mod_id), *rel.split("/")))


def build_depot(state):
    """Writes depot/manifest.json and depot/mods/ from the workspace. Returns the manifest."""
    clients = all_clients_admin()
    for client in clients:
        sync_from_game(client, state)

    out = os.path.join(DEPOT, "mods")
    if os.path.isdir(out):
        shutil.rmtree(out)
    os.makedirs(out)

    mods = []
    for client in clients:
        for mod_id, info, files in workspace_mods(client["id"]):
            if not info.get("published", True) or not files:
                continue
            entries = []
            for rel in files:
                safe_relpath(rel)  # refuse to publish something players would reject
                source = os.path.join(mod_dir(client["id"], mod_id), *rel.split("/"))
                url = "mods/%s/%s/%s" % (client["id"], mod_id, rel)
                target = os.path.join(DEPOT, *url.split("/"))
                os.makedirs(os.path.dirname(target), exist_ok=True)
                shutil.copyfile(source, target)
                entries.append({"path": rel, "url": url, "sha256": sha256_of(source)})
            fingerprint = hashlib.sha256("".join(e["path"] + e["sha256"] for e in entries).encode()).hexdigest()
            mod = {"id": mod_id, "client": client["id"], "title": info.get("title", mod_id),
                   "description": info.get("description", ""), "version": fingerprint[:8], "files": entries}
            if info.get("replaces"):
                for rel in info["replaces"]:
                    safe_relpath(rel)
                mod["replaces"] = list(info["replaces"])
            mods.append(mod)

    # the player launcher itself, so players get interface changes without a new zip
    launcher = []
    out_launcher = os.path.join(DEPOT, "launcher")
    if os.path.isdir(out_launcher):
        shutil.rmtree(out_launcher)
    for rel in launcher_files():
        source = os.path.join(HERE, safe_launcher_path(rel))
        target = os.path.join(out_launcher, *rel.split("/"))
        os.makedirs(os.path.dirname(target), exist_ok=True)
        shutil.copyfile(source, target)
        launcher.append({"path": rel, "url": "launcher/" + rel, "sha256": sha256_of(source)})
    launcher_version = hashlib.sha256("".join(e["path"] + e["sha256"] for e in launcher).encode()).hexdigest()[:8]
    media = [e for e in launcher if not e["path"].endswith(".png") and e["path"].startswith("assets/")]
    files = [e for e in launcher if e not in media]

    fingerprint = hashlib.sha256(("".join(m["client"] + m["id"] + m["version"] for m in mods) +
                                  launcher_version).encode()).hexdigest()
    legacy = [m for m in mods if all(os.path.splitext(e["path"])[1].lower() in LEGACY_EXTENSIONS for e in m["files"])]
    extra = [m for m in mods if m not in legacy]
    manifest = {"format": 2, "version": fingerprint[:8], "clients": load_custom_clients(), "mods": legacy,
                "mods_extra": extra, "launcher": {"version": launcher_version, "files": files, "media": media}}
    write_json(os.path.join(DEPOT, "manifest.json"), manifest)
    return manifest


def published_version():
    return read_json(os.path.join(DEPOT, "manifest.json"), {"version": ""})["version"]


def find_git():
    """git on PATH, or the copy bundled with GitHub Desktop."""
    found = shutil.which("git")
    if found:
        return found
    base = os.path.join(os.environ.get("LOCALAPPDATA", ""), "GitHubDesktop")
    try:
        apps = sorted(n for n in os.listdir(base) if n.startswith("app-"))
    except OSError:
        return None
    for app in reversed(apps):
        candidate = os.path.join(base, app, "resources", "app", "git", "cmd", "git.exe")
        if os.path.isfile(candidate):
            return candidate
    return None


def depot_is_repo():
    return os.path.isdir(os.path.join(DEPOT, ".git"))


def git_push(version):
    """Commits and pushes the depot. Returns (ok, message); message "manual" = do it in GitHub Desktop."""
    git = find_git()
    if not git or not depot_is_repo():
        return False, "manual"

    def run(*args):
        return subprocess.run([git, *args], cwd=DEPOT, capture_output=True, text=True,
                              timeout=120, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))

    run("add", "-A")
    commit = run("commit", "-m", "Update %s" % version)
    if commit.returncode != 0 and "nothing to commit" not in (commit.stdout + commit.stderr):
        return False, (commit.stderr or commit.stdout).strip()
    push = run("push")
    if push.returncode != 0:
        return False, (push.stderr or push.stdout).strip()
    return True, "ok"


def build_player_pack():
    """Zips everything a player needs. Returns the zip path."""
    folder_name = "ARTEFACT V1 Launcher"
    staging = os.path.join(DIST, folder_name)
    if os.path.isdir(staging):
        shutil.rmtree(staging)
    os.makedirs(staging)

    for name in PLAYER_FILES:
        shutil.copyfile(os.path.join(HERE, name), os.path.join(staging, name))
    assets = os.path.join(HERE, "assets")
    if os.path.isdir(assets):
        shutil.copytree(assets, os.path.join(staging, "assets"))
    write_json(os.path.join(staging, "settings.json"), {"update_url": load_settings()["update_url"]})

    with open(os.path.join(staging, "ARTEFACT Launcher.bat"), "w", encoding="ascii") as f:
        f.write('@echo off\r\ncd /d %~dp0\r\nstart "" pyw joueur.pyw\r\n')

    with open(os.path.join(staging, "README.txt"), "w", encoding="utf-8") as f:
        f.write(
            "ARTEFACT V1 LAUNCHER\n"
            "====================\n\n"
            "1. Put this folder next to your game folder.\n"
            "2. Double-click \"ARTEFACT Launcher.bat\" (Python must be installed).\n"
            "3. Pick a client on the left, then click Install on the mods you want.\n\n"
            "Installed mods are active in the game right away and update on their own.\n"
            "Discord: %s\n" % DISCORD_URL
        )

    zip_path = os.path.join(DIST, folder_name + ".zip")
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as archive:
        for root, _dirs, files in os.walk(staging):
            for name in files:
                path = os.path.join(root, name)
                archive.write(path, os.path.join(folder_name, os.path.relpath(path, staging)))
    return zip_path


# ---------------------------------------------------------------- BR95 world ranking sync
#
# The WORLD RANKING tab of the BR95 Ranked mod (LUMEN) shows an online ladder, but the game has
# no internet. This small job does it for the game: it sends the player's ranked SR and the
# profile chosen in the tab to the ranking server (Supabase) and downloads the ladder, through
# files in <game>\jupiter\IO. The player has nothing to set: when such a mod is installed the
# launcher starts the job with Windows (HKCU Run, pythonw: no window) and right away
# (`pythonw core.py --wz-sync <game folder>`). One copy runs at a time (mutex). It stops when the
# mod is uninstalled, when its switch in Settings is turned off, or when this file is updated
# (the launcher starts the new one).
#   br95_wr_profile.txt  game -> job  BR95WP1|joined|name|country|avatar|banner|title|weapon|discord|END
#   br95_wr_request.txt  game -> job  any change = refresh now
#   br95_wr_id.txt       job          BR95WI1|id|secret|END (copy in %LOCALAPPDATA%\BR95)
#   br95_wr_board.txt    job -> game  BR95WB1|fetched|total|season|END, then P|place|id|name|country|sr|
#                                     best|matches|kills|deaths|wins|avatar|banner|title|weapon|bot|
#                                     updated|created|discord|END rows (M| = the player outside the list)
#   br95_wr_status.txt   job -> game  BR95WS1|state|message|time|END (written every few seconds)
#   br95_wr_hint.txt     job -> game  BR95WH1|CC|END (Windows region: the tab picks it first)
# Clans (Ranked 0.7, CLANS tab), same job:
#   br95_clan_request.txt game -> job BR95CQ1|number|action|field|field..|END (create, edit: name, tag, motto,
#                                     emblem, color; join: code; kick, lead: player id; leave; code)
#   br95_clan_reply.txt  job -> game  BR95CR1|number|answer of the server|END
#   br95_clan_me.txt     job -> game  BR95CM1|clan id|leader 1/0|invite code|END (empty id = no clan)
#   br95_clan_board.txt  job -> game  BR95CB1|fetched|clans|season|state|END, then per clan C|place|id|name|tag|
#                                     motto|emblem|color|sr|created|END and its members U|id|leader|joined|name|
#                                     country|avatar|title|sr|matches|kills|deaths|wins|updated|banned|END

WZ_SYNC_MODS = {"br95_ranked_v1"}
HS_MODS = {"rust_sfx_hs"}          # headshot sound, played by the same job (see the end of this file)
WZ_TAB_FILE = os.path.join("jupiter", "Assets", "Lua", "br95_ranked_tab_world_post.lua")
# started with Windows by a shortcut in the user's Startup folder, not a registry Run value:
# Python from the Microsoft Store / Python Install Manager runs packaged, its registry writes
# land in a private copy Windows never reads at logon (its file writes are real)
WZ_SHORTCUT = "BR95 World Ranking.lnk"
WZ_RUN_KEY = r"Software\Microsoft\Windows\CurrentVersion\Run"
WZ_RANKING_OFF = "wz_ranking.off"                          # the job runs for the headshot sound only
WZ_RUN_VALUE = "BR95WzSync"                                # old way, removed when found
WZ_URL = "https://biaokohvbbgjkcxmtolg.supabase.co/rest/v1"
WZ_KEY = "sb_publishable_swYoipVjKkhnSK7spKFsOA_3f39aq8p"   # public key: reads the ladder, calls the server function
WZ_COLUMNS = ("player_id,name,country,sr,best_sr,matches,kills,deaths,wins,season,"
              "avatar,banner,title,weapon,discord,is_bot,updated_at,created_at,banned")
# seasons = time between two wipes, SAME CALENDAR as br95_ranked_post.lua (seasonAt): season 1
# from the epoch, rank wipe 06/11/2026 22:00 France, general wipe 13/11/2026 02:00 France, rank
# wipes 13:00 France on 22/11, 02/12, 12/12 and 22/12/2026, then one every 45 days (Ranked 0.7)
WZ_SEASON_EPOCH = 1792613644
WZ_WIPES = (1793998800, 1794531600)
WZ_WEEKLY_FROM = 1795348800       # Sunday 22/11/2026 13:00 France (the 15/11 wipe was cancelled)
WZ_SHORT_WIPES, WZ_SHORT_EVERY = 3, 864000   # the first intervals: 10 days (played, never change)
WZ_WIPE_EVERY = 3888000           # then every 45 days
WZ_NAME = re.compile(r"^[A-Za-z0-9_.-]{3,16}$")
WZ_DISCORD = re.compile(r"^[a-z0-9_.]{0,32}$")
WZ_COUNTRY = re.compile(r"^[A-Z]{2}$")
WZ_ID = re.compile(r"^BR95WI1\|([0-9a-f]{32})\|([0-9a-f]{48})\|END")


def wz_appdata():
    return os.path.join(os.environ.get("LOCALAPPDATA", HERE), "BR95")


def wz_shortcut_path():
    return os.path.join(os.environ.get("APPDATA", HERE), "Microsoft", "Windows", "Start Menu", "Programs",
                        "Startup", WZ_SHORTCUT)


def set_world_sync(game, on, sound=False):
    """Starts the background job with Windows and right away, or stops it for good (nothing to do).
    on = the world ranking, sound = the headshot sound mod is installed; the job does what is wanted.
    Never raises: the launcher works the same without it. Returns True when it was applied."""
    # no trailing backslash: in the shortcut ("...\1.21\") it would escape the closing quote
    # and the job would get the folder with a " at the end (mods_folder() ends with one)
    if not game:
        return False
    game = os.path.normpath(game)
    stop_file = os.path.join(wz_appdata(), "wz_sync.stop")
    shortcut = wz_shortcut_path()
    try:
        os.makedirs(wz_appdata(), exist_ok=True)
        try:
            import winreg
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, WZ_RUN_KEY, 0, winreg.KEY_SET_VALUE) as key:
                winreg.DeleteValue(key, WZ_RUN_VALUE)
        except (ImportError, OSError):
            pass
        if not on and not sound:
            if os.path.exists(shortcut):
                os.remove(shortcut)
            with open(stop_file, "w", encoding="ascii") as f:
                f.write("stop")
            return True
        if os.path.exists(stop_file):
            os.remove(stop_file)
        ranking_off = os.path.join(wz_appdata(), WZ_RANKING_OFF)
        if on and os.path.exists(ranking_off):
            os.remove(ranking_off)
        elif not on:
            with open(ranking_off, "w", encoding="ascii") as f:
                f.write("off")
        pythonw = os.path.join(os.path.dirname(sys.executable), "pythonw.exe")
        if not os.path.isfile(pythonw):
            pythonw = sys.executable
        script = os.path.join(HERE, "core.py")
        arguments = '"%s" --wz-sync "%s"' % (script, game)
        # the shortcut is written by Windows' own shortcut maker (values passed as environment
        # variables: nothing to quote); no window
        maker = ("$s = (New-Object -ComObject WScript.Shell).CreateShortcut($env:BR95_LNK);"
                 "$s.TargetPath = $env:BR95_TARGET; $s.Arguments = $env:BR95_ARGS;"
                 "$s.WorkingDirectory = $env:BR95_DIR; $s.WindowStyle = 7;"
                 "$s.Description = 'BR95 Ranked world ranking (ARTEFACT launcher)'; $s.Save()")
        env = dict(os.environ, BR95_LNK=shortcut, BR95_TARGET=pythonw, BR95_ARGS=arguments, BR95_DIR=HERE)
        subprocess.run(["powershell", "-NoProfile", "-NonInteractive", "-Command", maker], env=env, timeout=60,
                       creationflags=0x08000000, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        # a second copy quits at once (mutex): starting it every time is fine
        subprocess.Popen([pythonw, script, "--wz-sync", game], cwd=HERE, close_fds=True,
                         creationflags=0x00000008 | 0x00000200)   # detached, own process group
        return os.path.exists(shortcut)
    except (OSError, subprocess.SubprocessError):
        return False


class WorldSync:
    """The background job itself (pythonw core.py --wz-sync <game folder>)."""

    LOOP_SECONDS, BOARD_EVERY, RESEND_EVERY, BOARD_SIZE = 2, 40, 600, 300

    def __init__(self, game):
        # (a shortcut made by the first 0.6 launcher passed the folder with a " at the end)
        self.game = os.path.normpath(game.strip().strip('"'))
        self.io = os.path.join(self.game, "jupiter", "IO")
        self.appdata = wz_appdata()
        self.log_file = os.path.join(self.appdata, "wz_sync.log")
        self.headshot = None

    # ------------------------------------------------ files
    def log(self, text):
        try:
            os.makedirs(self.appdata, exist_ok=True)
            if os.path.exists(self.log_file) and os.path.getsize(self.log_file) > 200000:
                os.replace(self.log_file, self.log_file + ".old")
            with open(self.log_file, "a", encoding="utf-8") as f:
                f.write(time.strftime("%Y-%m-%d %H:%M:%S  ") + text + "\n")
        except OSError:
            pass

    def read(self, name):
        try:
            with open(os.path.join(self.io, name), "r", encoding="utf-8", errors="replace") as f:
                return f.read()
        except OSError:
            return ""

    def write(self, name, text):
        # whole file at once: the game never reads half a file
        path = os.path.join(self.io, name)
        try:
            with open(path + ".tmp", "w", encoding="utf-8", newline="\n") as f:
                f.write(text)
            os.replace(path + ".tmp", path)
        except OSError as error:
            self.log("write %s: %s" % (name, error))

    def status(self, state, message=""):
        message = re.sub(r"[|\r\n]", " ", message)[:120]
        self.write("br95_wr_status.txt", "BR95WS1|%s|%s|%d|END" % (state, message, int(time.time())))

    # ------------------------------------------------ server
    @staticmethod
    def http(method, path, body=None, headers=None):
        data = json.dumps(body).encode("utf-8") if body is not None else None
        request = urllib.request.Request(WZ_URL + path, data=data, method=method)
        request.add_header("apikey", WZ_KEY)
        request.add_header("Accept", "application/json")
        if data is not None:
            request.add_header("Content-Type", "application/json")
        for k, v in (headers or {}).items():
            request.add_header(k, v)
        with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
            return response.headers, json.loads(response.read().decode("utf-8") or "null")

    @staticmethod
    def total_of(headers):
        # Content-Range: 0-9/123 or */123
        match = re.search(r"/(\d+)$", headers.get("Content-Range", "") or "")
        return int(match.group(1)) if match else 0

    @staticmethod
    def epoch(iso):
        try:
            return int(datetime.datetime.fromisoformat(str(iso).replace("Z", "+00:00")).timestamp())
        except (TypeError, ValueError):
            return 0

    # ------------------------------------------------ this PC
    @staticmethod
    def weekly_wipe(k):
        t = (WZ_WEEKLY_FROM + min(k, WZ_SHORT_WIPES) * WZ_SHORT_EVERY
             + max(0, k - WZ_SHORT_WIPES) * WZ_WIPE_EVERY)
        d = datetime.datetime.fromtimestamp(t, datetime.timezone.utc)
        summer = 3 < d.month < 10 or (d.month == 3 and d.day >= 25) or (d.month == 10 and d.day < 25)
        return t - 3600 if summer else t

    @classmethod
    def season_at(cls, now):
        """(season number, its start): 1 + wipes passed."""
        number, start = 1, WZ_SEASON_EPOCH
        for t in WZ_WIPES:
            if now >= t:
                number, start = number + 1, t
        if now >= WZ_WIPES[-1]:
            k = 0
            while now >= cls.weekly_wipe(k):
                number, start = number + 1, cls.weekly_wipe(k)
                k += 1
        return number, start

    @classmethod
    def season_now(cls):
        return cls.season_at(time.time())[0]

    def identity(self):
        backup = os.path.join(self.appdata, "wr_id.txt")
        match = WZ_ID.match(self.read("br95_wr_id.txt"))
        if not match:
            # same id after a game reinstall
            try:
                with open(backup, "r", encoding="utf-8") as f:
                    match = WZ_ID.match(f.read())
            except OSError:
                match = None
            if match:
                self.write("br95_wr_id.txt", match.group(0))
        if not match:
            line = "BR95WI1|%s|%s|END" % (secrets.token_hex(16), secrets.token_hex(24))
            self.write("br95_wr_id.txt", line)
            match = WZ_ID.match(line)
            self.log("new identity")
        try:
            os.makedirs(self.appdata, exist_ok=True)
            with open(backup, "w", encoding="utf-8") as f:
                f.write(match.group(0))
        except OSError:
            pass
        return match.group(1), match.group(2)

    def profile(self):
        # once made, a profile is always in the ranking (there is no way to leave it)
        f = self.read("br95_wr_profile.txt").split("\n")[0].split("|")
        if len(f) < 10 or f[0] != "BR95WP1":
            return None

        def number(s):
            return int(s) if s.isdigit() else 0
        p = {"name": f[2], "country": f[3], "avatar": number(f[4]), "banner": number(f[5]),
             "title": number(f[6]), "weapon": number(f[7]), "discord": f[8]}
        if not WZ_NAME.match(p["name"]) or not WZ_COUNTRY.match(p["country"]) or not WZ_DISCORD.match(p["discord"]):
            return None
        return p

    def stats(self):
        """SR of the current season (0 when the saved SR belongs to an older season: the game resets it
        next time the RANKED tab opens) and the season's matches from the match history, so kills,
        deaths and wins come from the same matches (the profile's own counters only when the history
        has none)."""
        season, start = self.season_at(time.time())
        sr = matches = kills = 0
        profile = re.match(r"^BR95R1\|(-?\d+)\|(-?\d+)\|(-?\d+)\|", self.read("br95_ranked.txt"))
        stored = re.match(r"^BR95S1\|\d+\|(\d+)\|", self.read("br95_season.txt"))
        if profile and (not stored or int(stored.group(1)) == season):
            sr, matches, kills = (max(0, int(profile.group(i))) for i in (1, 2, 3))
        h_matches = h_kills = deaths = wins = 0
        for line in self.read("br95_ranked_history.txt").splitlines():
            f = line.split("|")
            if len(f) >= 8 and f[0] == "H":
                try:
                    t, delta, k, d = int(f[1]), int(f[3]), int(f[4]), int(f[5])
                except ValueError:
                    continue
                if t >= start:
                    h_matches += 1
                    h_kills += max(0, k)
                    deaths += max(0, d)
                    wins += 1 if delta > 0 else 0
        if h_matches:
            matches, kills = h_matches, h_kills
        return {"sr": min(sr, 100000), "matches": matches, "kills": kills, "deaths": deaths, "wins": wins,
                "season": season}

    def country_hint(self):
        try:
            import ctypes
            buffer = ctypes.create_unicode_buffer(85)
            if ctypes.windll.kernel32.GetUserDefaultLocaleName(buffer, 85):
                match = re.search(r"-([A-Z]{2})$", buffer.value)
                if match:
                    self.write("br95_wr_hint.txt", "BR95WH1|%s|END" % match.group(1))
        except (ImportError, AttributeError, OSError):
            pass

    # ------------------------------------------------ work
    def submit(self, pid, secret, p, s):
        _, result = self.http("POST", "/rpc/submit_wz_ranked2", {
            "p_id": pid, "p_secret": secret, "p_name": p["name"], "p_country": p["country"],
            "p_sr": s["sr"], "p_matches": s["matches"], "p_kills": s["kills"], "p_deaths": s["deaths"],
            "p_wins": s["wins"], "p_season": s["season"], "p_avatar": p["avatar"], "p_banner": p["banner"],
            "p_title": p["title"], "p_weapon": p["weapon"], "p_discord": p["discord"]})
        return str(result)

    def row(self, tag, place, r):
        def clean(v):
            return re.sub(r"[|\r\n]", "", str(v if v is not None else ""))

        def num(key):
            return str(int(r.get(key) or 0))
        return "|".join([tag, str(place), clean(r.get("player_id")), clean(r.get("name")), clean(r.get("country")),
                         num("sr"), num("best_sr"), num("matches"), num("kills"), num("deaths"), num("wins"),
                         num("avatar"), num("banner"), num("title"), num("weapon"), "1" if r.get("is_bot") else "0",
                         str(self.epoch(r.get("updated_at"))), str(self.epoch(r.get("created_at"))),
                         clean(r.get("discord")), "1" if r.get("banned") else "0", "END"])

    EVIDENCE_TEXT = 60000

    def evidence(self):
        """Proof kept by the server when the anti-cheat bans this PC (private table, admin only):
        the ranked save files as they are now, and every file of the BR95 mods checked against
        the launcher's manifest (modified or missing ones listed)."""
        files = {}
        try:
            names = sorted(os.listdir(self.io))
        except OSError:
            names = []
        for name in names:
            if name.endswith(".txt") and re.match(r"^br95_(ranked|season|srfix|rp|wr_profile)", name):
                files[name] = self.read(name)[-self.EVIDENCE_TEXT:]
        checked, changed = 0, []
        try:
            manifest = load_state().get("manifest") or {}
            for mod in (manifest.get("mods") or []) + (manifest.get("mods_extra") or []):
                if mod.get("id") not in WZ_SYNC_MODS | {"br95_mp_level"}:
                    continue
                for entry in mod.get("files") or []:
                    path = os.path.join(self.game, safe_relpath(entry["path"]))
                    if not os.path.exists(path):
                        continue        # (MP LEVEL may not be installed here)
                    checked += 1
                    digest = sha256_of(path)
                    if digest != entry.get("sha256"):
                        changed.append({"mod": mod.get("id"), "path": entry["path"], "sha256": digest,
                                        "official": entry.get("sha256"), "size": os.path.getsize(path),
                                        "modified_at": int(os.path.getmtime(path))})
        except Exception as error:      # never let the proof stop the sync
            changed.append({"error": str(error)[:200]})
        return files, {"checked": checked, "changed": changed}

    def send_evidence(self, pid, secret):
        files, scripts = self.evidence()
        _, result = self.http("POST", "/rpc/submit_wz_evidence",
                              {"p_id": pid, "p_secret": secret, "p_files": files, "p_scripts": scripts})
        self.log("evidence -> %s (%d files, %d scripts changed)" % (result, len(files), len(scripts["changed"])))

    def set_banned(self, banned):
        # read by the game: the SR is shown as BAN everywhere while this says 1
        line = "BR95WX1|%d|END" % (1 if banned else 0)
        if self.read("br95_wr_ban.txt") != line:
            self.write("br95_wr_ban.txt", line)

    def board(self, pid, registered):
        season = self.season_now()
        # banned players stay in the ranking for good (BAN tag), under every legit player
        shown = "or=(season.eq.%d,is_bot.is.true,banned.is.true)" % season
        headers, rows = self.http("GET", "/wz_ranked?select=%s&%s&order=banned.asc,sr.desc,updated_at.asc&limit=%d"
                                  % (WZ_COLUMNS, shown, self.BOARD_SIZE), headers={"Prefer": "count=exact"})
        rows = rows or []
        lines = ["BR95WB1|%d|%d|%d|END" % (int(time.time()), self.total_of(headers) or len(rows), season)]
        mine = False
        for place, r in enumerate(rows, 1):
            lines.append(self.row("P", place, r))
            if r.get("player_id") == pid:
                mine = True
                self.set_banned(r.get("banned"))
        if registered and not mine:
            _, me = self.http("GET", "/wz_ranked?select=%s&player_id=eq.%s&%s" % (WZ_COLUMNS, pid, shown))
            if me:
                self.set_banned(me[0].get("banned"))
                sr = int(me[0].get("sr") or 0)
                # places above: every legit player with more SR (+ every legit player and the banned
                # ones with more SR when I am banned)
                if me[0].get("banned"):
                    h1, _ = self.http("GET", "/wz_ranked?select=player_id&%s&banned=is.false&limit=1" % shown,
                                      headers={"Prefer": "count=exact"})
                    h2, _ = self.http("GET", "/wz_ranked?select=player_id&banned=is.true&sr=gt.%d&limit=1" % sr,
                                      headers={"Prefer": "count=exact"})
                    above = self.total_of(h1) + self.total_of(h2)
                else:
                    h1, _ = self.http("GET", "/wz_ranked?select=player_id&%s&banned=is.false&sr=gt.%d&limit=1"
                                      % (shown, sr), headers={"Prefer": "count=exact"})
                    above = self.total_of(h1)
                lines.append(self.row("M", above + 1, me[0]))
        self.write("br95_wr_board.txt", "\n".join(lines) + "\n")
        return len(rows)

    # ------------------------------------------------ clans
    CLAN_FIELDS = {"create": ("name", "tag", "motto", "emblem", "color"), "edit": ("name", "tag", "motto", "emblem", "color"),
                   "join": ("code",), "kick": ("player",), "lead": ("player",), "leave": (), "code": ()}

    def clan_request(self, pid, secret, last):
        """Runs the action asked by the CLANS tab, once. Returns its number (None = nothing asked yet)."""
        f = self.read("br95_clan_request.txt").split("\n")[0].split("|")
        if len(f) < 4 or f[0] != "BR95CQ1" or f[-1] != "END":
            return last
        number, action, values = f[1], f[2], f[3:-1]
        # already answered (also by the job that ran before this one)
        if number == last or self.read("br95_clan_reply.txt").startswith("BR95CR1|%s|" % number):
            return number
        fields = self.CLAN_FIELDS.get(action)
        if fields is None or len(values) != len(fields):
            answer = "bad action"
        else:
            _, answer = self.http("POST", "/rpc/wz_clan_action", {"p_id": pid, "p_secret": secret, "p_action": action,
                                                                  "p_args": dict(zip(fields, values))})
        answer = re.sub(r"[|\r\n]", " ", str(answer))[:60]
        self.log("clan %s -> %s" % (action, answer))
        try:
            self.clans(pid, secret)         # the new state first, then the answer
        finally:
            # (always written: without it the action would run again)
            self.write("br95_clan_reply.txt", "BR95CR1|%s|%s|END" % (number, answer))
        return number

    def clans(self, pid, secret):
        def clean(v):
            return re.sub(r"[|\r\n]", "", str(v if v is not None else ""))

        def num(v):
            return str(int(v or 0))
        season = self.season_now()
        _, me = self.http("POST", "/rpc/wz_clan_mine", {"p_id": pid, "p_secret": secret})
        me = me or {}
        _, board = self.http("POST", "/rpc/wz_clan_board", {"p_season": season, "p_clan": me.get("clan")})
        clans = (board or {}).get("clans") or []
        lines = ["BR95CB1|%d|%d|%d|OK|END" % (int(time.time()), int((board or {}).get("total") or 0), season)]
        for c in clans:
            lines.append("|".join(["C", num(c.get("place")), clean(c.get("id")), clean(c.get("name")), clean(c.get("tag")), clean(c.get("motto")),
                                   num(c.get("emblem")), num(c.get("color")), num(c.get("sr")), str(self.epoch(c.get("created_at"))), "END"]))
            for m in c.get("members") or []:
                lines.append("|".join(["U", clean(m.get("id")), "1" if m.get("leader") else "0", str(self.epoch(m.get("joined"))), clean(m.get("name")),
                                       clean(m.get("country")), num(m.get("avatar")), num(m.get("title")), num(m.get("sr")), num(m.get("matches")),
                                       num(m.get("kills")), num(m.get("deaths")), num(m.get("wins")), str(self.epoch(m.get("updated"))),
                                       "1" if m.get("banned") else "0", "END"]))
        self.write("br95_clan_me.txt", "BR95CM1|%s|%d|%s|END" % (clean(me.get("clan")), 1 if me.get("leader") else 0, clean(me.get("code"))))
        self.write("br95_clan_board.txt", "\n".join(lines) + "\n")

    def clan_step(self, pid, secret, registered, memory):
        """Clans never stop the ranking: any error here is logged and shown in the CLANS tab only."""
        try:
            if registered:
                memory["last"] = self.clan_request(pid, secret, memory.get("last"))
            if time.time() - memory.get("at", 0) > self.BOARD_EVERY:
                memory["at"] = time.time()
                self.clans(pid, secret)
        except Exception as error:
            code = getattr(error, "code", None)
            state = "SOON" if code == 404 else ("ERROR" if code else "OFFLINE")
            memory["at"] = time.time()
            if memory.get("error") != str(error):
                memory["error"] = str(error)
                self.log("clans: %s" % error)
            text = self.read("br95_clan_board.txt")
            if text.startswith("BR95CB1|"):
                self.write("br95_clan_board.txt", re.sub(r"^(BR95CB1\|\d+\|\d+\|\d+\|)[^|]*", r"\g<1>" + state, text))
            else:
                self.write("br95_clan_board.txt", "BR95CB1|0|0|%d|%s|END\n" % (self.season_now(), state))

    def ranking_on(self):
        return (os.path.exists(os.path.join(self.game, WZ_TAB_FILE))
                and not os.path.exists(os.path.join(self.appdata, WZ_RANKING_OFF)))

    def sound_on(self):
        return os.path.isfile(os.path.join(self.game, HS_SCRIPT))

    def sound_step(self):
        """Starts the headshot sound once; it goes quiet by itself when the mod is removed."""
        if self.headshot is None and self.sound_on():
            try:
                self.headshot = hs_start_hidden(self.game, self.log) or False
                self.log("headshot sound ready" if self.headshot else "headshot sound already running")
            except Exception as error:      # the world ranking goes on without it
                self.headshot = False
                self.log("headshot sound: %r" % error)

    def should_stop(self, started):
        if os.path.exists(os.path.join(self.appdata, "wz_sync.stop")):
            return "turned off in the launcher"
        if not self.ranking_on() and not self.sound_on():
            return "ranked mod not installed"
        try:
            if os.path.getmtime(os.path.join(HERE, "core.py")) != started:
                return "launcher updated"
        except OSError:
            return "launcher removed"
        return None

    def run(self):
        import ctypes
        kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel32.CreateMutexW(None, False, "BR95WzSyncMutex")
        if ctypes.get_last_error() == 183:          # ERROR_ALREADY_EXISTS: one copy is enough
            return
        if not os.path.isdir(self.io):
            self.log("game folder not found: " + self.game)
            return
        started = os.path.getmtime(os.path.join(HERE, "core.py"))
        self.log("start game=" + self.game)
        pid = secret = None
        last_sig, last_sent, last_board, last_request, registered = None, 0, 0, None, False
        state, message = "OK", "WAITING FOR YOUR PROFILE"
        evidence_sent = False
        clan_memory = {}
        while True:
            reason = self.should_stop(started)
            if reason:
                self.log("stop: " + reason)
                return
            self.sound_step()
            if not self.ranking_on():
                time.sleep(self.LOOP_SECONDS)
                continue
            try:
                if pid is None:
                    self.country_hint()
                    pid, secret = self.identity()
                p = self.profile()
                if p:
                    s = self.stats()
                    sig = tuple(p.values()) + tuple(s.values())
                    if sig != last_sig or time.time() - last_sent > self.RESEND_EVERY:
                        result = self.submit(pid, secret, p, s)
                        last_sig, last_sent, last_board = sig, time.time(), 0
                        if result in ("created", "updated"):
                            state, message, registered = "OK", "SENT SR %d" % s["sr"], True
                            self.set_banned(False)
                        elif result == "name taken":
                            state, message = "NAMETAKEN", "THIS NAME IS ALREADY TAKEN"
                        elif result == "banned":
                            # the server's anti-cheat refused this profile for good
                            state, message, registered = "BANNED", "BANNED: MODIFIED FILES", True
                            self.set_banned(True)
                            if not evidence_sent:
                                evidence_sent = True
                                try:
                                    self.send_evidence(pid, secret)
                                except Exception as error:
                                    self.log("evidence: %s" % error)
                        else:
                            state, message = "ERROR", "SERVER: " + result.upper()
                        self.log("submit %s sr=%d -> %s" % (p["name"], s["sr"], result))
                request = self.read("br95_wr_request.txt")
                if request != last_request or time.time() - last_board > self.BOARD_EVERY:
                    last_request = request
                    count = self.board(pid, registered)
                    last_board = time.time()
                    # the server answered: a past network / server error is over
                    if state in ("OFFLINE", "ERROR") or message == "WAITING FOR YOUR PROFILE" and not p:
                        state, message = "OK", "%d PLAYERS" % count
                self.status(state, message)
                self.clan_step(pid, secret, registered, clan_memory)
            except urllib.error.HTTPError as error:
                state, message = "ERROR", "SERVER ERROR %d" % error.code
                self.log("http %d %s" % (error.code, error.read()[:200]))
                self.status(state, message)
                time.sleep(20)
            except (urllib.error.URLError, OSError, TimeoutError) as error:
                state, message = "OFFLINE", "NO INTERNET"
                self.log("offline: %s" % error)
                self.status(state, message)
                time.sleep(15)
            except Exception as error:      # never stop: log it and go on
                state, message = "ERROR", type(error).__name__
                self.log("error: %r" % error)
                self.status(state, message)
                time.sleep(20)
            time.sleep(self.LOOP_SECONDS)


# ---------------------------------------------------------------- RUST SFX HS (headshot sound)
# Plays a sound file when the player hits a head in the game (Warzone and MP, the player who hosts).
# The game script br95_hs_sound.gscc writes jupiter\IO\br95_hs.txt at each headshot and keeps the game's own
# sound quiet while br95_hs_mode.txt says that somebody plays the other one. The sound and the settings are in
# jupiter\BR95\headshot. Two ways to run: hidden (background job of the launcher, only while the game runs) or
# the settings window; while the window is open it plays the sound itself and the hidden one keeps quiet.

HS_KINDS = "*.mp3 *.wav *.m4a *.aac *.wma *.flac *.ogg"
HS_BASE, HS_BASE_NAME = "rust_hs.wav", "Rust headshot"   # brought by the mod, next to his settings
HS_SCRIPT = os.path.join("jupiter", "Assets", "Scripts", "Custom", "br", "br95_hs_sound.gscc")
HS_FOLDER = os.path.join("jupiter", "BR95", "headshot")
HS_RATE = 48000
HS_MAX_SECONDS = 5
HS_WINDOW, HS_HIDDEN = "BR95SonHeadshot", "BR95SonHeadshotFond"  # mutex names
HS_GAME = "cod23-cod.exe"
HS_LEVEL = 32768 * 10 ** (-16 / 20)  # every file is brought to this loudness: no bad surprise for the ears


def hs_kernel():
    k = ctypes.WinDLL("kernel32", use_last_error=True)
    for n in ("OpenMutexW", "CreateMutexW", "CreateToolhelp32Snapshot", "FindFirstChangeNotificationW"):
        getattr(k, n).restype = ctypes.c_void_p
    for n in ("CloseHandle", "FindNextChangeNotification", "FindCloseChangeNotification"):
        getattr(k, n).argtypes = [ctypes.c_void_p]
    k.WaitForSingleObject.argtypes = [ctypes.c_void_p, ctypes.c_uint]
    return k


HS_K = hs_kernel()


def hs_take(name):
    """Says "I am running" to the other one. False = there is one already."""
    HS_K.CreateMutexW(None, False, name)
    return ctypes.get_last_error() != 183


def hs_running(name):
    h = HS_K.OpenMutexW(0x100000, False, name)
    if h:
        HS_K.CloseHandle(h)
    return bool(h)


class HsProcess(ctypes.Structure):
    _fields_ = [("size", ctypes.c_uint), ("usage", ctypes.c_uint), ("pid", ctypes.c_uint), ("heap", ctypes.c_void_p),
                ("module", ctypes.c_uint), ("threads", ctypes.c_uint), ("parent", ctypes.c_uint),
                ("priority", ctypes.c_long), ("flags", ctypes.c_uint), ("name", ctypes.c_wchar * 260)]


def hs_game_running():
    snap = HS_K.CreateToolhelp32Snapshot(2, 0)
    if snap in (None, ctypes.c_void_p(-1).value):
        return False
    snap = ctypes.c_void_p(snap)
    p = HsProcess(ctypes.sizeof(HsProcess))
    ok, found = HS_K.Process32FirstW(snap, ctypes.byref(p)), False
    while ok and not found:
        found = p.name.lower() == HS_GAME
        ok = HS_K.Process32NextW(snap, ctypes.byref(p))
    HS_K.CloseHandle(snap)
    return found


def hs_read_sound(path):
    """The samples, without the silence at the start, at most HS_MAX_SECONDS, at the same loudness for all."""
    with wave.open(path, "rb") as w:
        if (w.getnchannels(), w.getsampwidth(), w.getframerate()) != (2, 2, HS_RATE):
            raise ValueError("format")
        data = array.array("h", w.readframes(HS_RATE * (HS_MAX_SECONDS + 10)))
    start = next((i for i, v in enumerate(data) if v > 250 or v < -250), None)
    if start is None:
        raise ValueError("silence")
    start = max(0, start - start % 2 - 200)
    cut = len(data) - start > HS_RATE * 2 * HS_MAX_SECONDS
    data = data[start:start + HS_RATE * 2 * HS_MAX_SECONDS]
    if cut:  # no click at the cut
        n = min(len(data), HS_RATE // 5)
        for i in range(n):
            data[-1 - i] = int(data[-1 - i] * i / n)
    peak = max(max(data), -min(data))
    step = HS_RATE // 5  # loudest tenth of a second, left and right
    loud = max(math.sqrt(sum(v * v for v in data[i:i + step]) / step) for i in range(0, len(data), step))
    gain = min(10.0, 30000 / peak, HS_LEVEL / loud)
    return array.array("h", [int(v * gain) for v in data]), cut


# mp3, m4a... -> wav (48000 Hz, stereo, 16 bits) with Windows' own converter
HS_CONVERT = r"""
param([string]$src, [string]$dst)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
[void][Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
[void][Windows.Media.Transcoding.MediaTranscoder, Windows.Media, ContentType = WindowsRuntime]
[void][Windows.Media.MediaProperties.MediaEncodingProfile, Windows.Media, ContentType = WindowsRuntime]
$m = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 }
$op = $m | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' }
$ap = $m | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncActionWithProgress`1' }
function Wait-Op($o, $t) { $k = $op.MakeGenericMethod($t).Invoke($null, @($o)); [void]$k.Wait(15000); $k.Result }
$in = Wait-Op ([Windows.Storage.StorageFile]::GetFileFromPathAsync($src)) ([Windows.Storage.StorageFile])
$dir = Wait-Op ([Windows.Storage.StorageFolder]::GetFolderFromPathAsync((Split-Path $dst))) ([Windows.Storage.StorageFolder])
$out = Wait-Op ($dir.CreateFileAsync((Split-Path $dst -Leaf), [Windows.Storage.CreationCollisionOption]::ReplaceExisting)) ([Windows.Storage.StorageFile])
$p = [Windows.Media.MediaProperties.MediaEncodingProfile]::CreateWav('High')
$p.Audio = [Windows.Media.MediaProperties.AudioEncodingProperties]::CreatePcm(48000, 2, 16)
$t = New-Object Windows.Media.Transcoding.MediaTranscoder
$r = Wait-Op ($t.PrepareFileTranscodeAsync($in, $out, $p)) ([Windows.Media.Transcoding.PrepareTranscodeResult])
if (-not $r.CanTranscode) { exit 2 }
$k = $ap.MakeGenericMethod([double]).Invoke($null, @($r.TranscodeAsync()))
if (-not $k.Wait(20000)) { exit 3 }
"""


class HsFormat(ctypes.Structure):
    _pack_ = 1
    _layout_ = "ms"
    _fields_ = [("tag", ctypes.c_ushort), ("channels", ctypes.c_ushort), ("rate", ctypes.c_uint),
                ("per_second", ctypes.c_uint), ("align", ctypes.c_ushort), ("bits", ctypes.c_ushort),
                ("extra", ctypes.c_ushort)]


class HsHeader(ctypes.Structure):
    _fields_ = [("data", ctypes.c_void_p), ("length", ctypes.c_uint), ("recorded", ctypes.c_uint),
                ("user", ctypes.c_void_p), ("flags", ctypes.c_uint), ("loops", ctypes.c_uint),
                ("next", ctypes.c_void_p), ("reserved", ctypes.c_void_p)]


class HsSpeaker:
    """The sound kept in memory and the Windows outputs kept open: starts in a few ms (the usual
    Windows player needs 60). Four outputs, so that quick headshots do not cut each other."""
    OUTPUTS = 4

    def __init__(self):
        self.w = ctypes.windll.winmm
        for n in ("waveOutReset", "waveOutClose"):
            getattr(self.w, n).argtypes = [ctypes.c_void_p]
        for n in ("waveOutPrepareHeader", "waveOutUnprepareHeader", "waveOutWrite"):
            getattr(self.w, n).argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_uint]
        self.w.waveOutOpen.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_void_p, ctypes.c_void_p,
                                       ctypes.c_void_p, ctypes.c_uint]
        self.outs, self.buffer, self.turn = [], None, 0

    def set(self, samples, volume):
        self.close()
        k = (volume / 100) ** 1.5  # the slider follows the ear
        data = array.array("h", [int(v * k) for v in samples]).tobytes()
        self.buffer = ctypes.create_string_buffer(data, len(data))
        return self.open()

    def open(self):
        fmt = HsFormat(1, 2, HS_RATE, HS_RATE * 4, 4, 16, 0)
        for _ in range(self.OUTPUTS):
            h = ctypes.c_void_p()
            if self.w.waveOutOpen(ctypes.byref(h), 0xFFFFFFFF, ctypes.byref(fmt), None, None, 0):
                break
            head = HsHeader(ctypes.addressof(self.buffer), len(self.buffer))
            self.w.waveOutPrepareHeader(h, ctypes.byref(head), ctypes.sizeof(head))
            self.outs.append((h, head))
        return bool(self.outs)

    def play(self):
        for _ in range(2):
            if self.outs:
                self.turn = (self.turn + 1) % len(self.outs)
                h, head = self.outs[self.turn]
                if head.flags & 16:  # still playing since four sounds ago
                    self.w.waveOutReset(h)
                if self.w.waveOutWrite(h, ctypes.byref(head), ctypes.sizeof(head)) == 0:
                    return True
            if self.buffer is None:
                return False
            self.close()  # headphones unplugged...: opened again once
            self.open()
        return False

    def close(self):
        for h, head in self.outs:
            self.w.waveOutReset(h)
            self.w.waveOutUnprepareHeader(h, ctypes.byref(head), ctypes.sizeof(head))
            self.w.waveOutClose(h)
        self.outs = []


def hs_say(english, french):
    """French Windows: French, everybody else: English."""
    return french if ctypes.windll.kernel32.GetUserDefaultUILanguage() & 0x3FF == 0x0C else english


class HsSettings:
    def __init__(self, path):
        self.path = path
        self.volume, self.mode, self.sound, self.label, self.on = 50, "all", "", "", True
        try:
            with open(path, encoding="utf-8") as f:
                d = json.load(f)
            self.volume = max(0, min(100, int(d.get("volume", 50))))
            self.mode = "kill" if d.get("mode") == "kill" else "all"
            self.sound, self.label = str(d.get("sound", "")), str(d.get("label", ""))
            self.on = d.get("on", True) is not False
        except (OSError, ValueError, TypeError, AttributeError):
            pass

    def save(self):
        try:
            with open(self.path, "w", encoding="utf-8") as f:
                json.dump({"on": self.on, "volume": self.volume, "mode": self.mode, "sound": self.sound,
                           "label": self.label}, f)
        except OSError:
            pass


class HsPlayer(threading.Thread):
    """Plays the sound and watches the game's file."""
    TICK_MS = 15
    BEAT = 5.0
    WAIT = 2.0

    def __init__(self, game, hidden=False, log=None):
        super().__init__(daemon=True)
        self.hidden, self.log = hidden, log or (lambda text: None)
        self.io, self.script = os.path.join(game, "jupiter", "IO"), os.path.join(game, HS_SCRIPT)
        self.sounds = os.path.join(game, HS_FOLDER)
        self.set = HsSettings(os.path.join(self.sounds, "settings.json"))
        self.todo = queue.Queue()
        self.speaker = HsSpeaker()
        self.samples = None
        self.hits, self.message = 0, ""
        self.last_play = 0.0
        self.ready = threading.Event()
        self.stop_now = False

    def play(self):
        self.last_play = time.perf_counter()
        if not self.speaker.play():
            self.message = hs_say("Windows cannot play any sound", "Windows n'arrive pas à jouer de son")

    # ---- his file
    def load(self, name):
        try:
            self.samples, cut = hs_read_sound(os.path.join(self.sounds, name))
        except (OSError, ValueError, EOFError, wave.Error):
            return False
        self.speaker.set(self.samples, self.set.volume)
        self.message = hs_say(f"Long sound: only the first {HS_MAX_SECONDS} seconds are kept",
                           f"Son long : je garde les {HS_MAX_SECONDS} premières secondes") if cut else ""
        return True

    def load_saved(self):
        os.makedirs(self.sounds, exist_ok=True)
        if self.set.sound and self.load(self.set.sound):
            return
        self.set.sound, self.set.label = HS_BASE, ""
        if not self.load(HS_BASE):
            self.samples = None
            self.message = hs_say("The sound of the mod is missing: install it again",
                               "Le son du mod manque : réinstalle-le")

    def base(self):
        """Back to the sound of the mod."""
        self.set.sound = ""
        self.load_saved()
        self.set.save()
        self.play()

    def choose(self, src):
        """Keeps a converted copy next to the program (he can move or delete his file)."""
        self.message = hs_say("Preparing your sound...", "Je prépare ton son...")
        name = "my_sound_b.wav" if self.set.sound == "my_sound_a.wav" else "my_sound_a.wav"
        tmp = os.path.join(self.sounds, "convert_me" + os.path.splitext(src)[1].lower())
        script = os.path.join(self.sounds, "convert.ps1")
        try:
            shutil.copyfile(src, tmp)
            with open(script, "w", encoding="utf-8-sig") as f:
                f.write(HS_CONVERT)
            subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script, tmp,
                            os.path.join(self.sounds, name)], creationflags=0x08000000, timeout=45,
                           stdin=subprocess.DEVNULL, capture_output=True)
            ok = self.load(name)
        except (OSError, subprocess.SubprocessError):
            ok = False
        for f in (tmp, script) if ok else (tmp, script, os.path.join(self.sounds, name)):
            try:
                os.remove(f)
            except OSError:
                pass
        if ok:
            self.set.sound, self.set.label = name, os.path.basename(src)
            self.set.save()
            self.play()
        else:  # the sound of before stays
            self.message = hs_say("This file cannot be read: try a .mp3 or a .wav",
                               "Je n'arrive pas à lire ce fichier : essaie un .mp3 ou un .wav")

    # ---- the game
    def allowed(self):
        """Background job: only while the game runs, the mod is there, the sound on and the window closed."""
        return (os.path.isfile(self.script) and HsSettings(self.set.path).on and not hs_running(HS_WINDOW)
                and hs_game_running())

    def silence(self):
        for f in ("br95_hs_mode.txt", "br95_hs_mode.tmp"):  # the game's own sound comes back
            try:
                os.remove(os.path.join(self.io, f))
            except OSError:
                pass

    def beat(self, n):
        if not self.set.on or self.samples is None:  # the game keeps its own sound
            self.silence()
            return
        tmp = os.path.join(self.io, "br95_hs_mode.tmp")
        try:
            with open(tmp, "w", encoding="ascii") as f:
                f.write(f"BR95HM1|{self.set.mode}|{n}|END")
            os.replace(tmp, os.path.join(self.io, "br95_hs_mode.txt"))
        except OSError:
            pass  # the game is reading it: next beat

    def run(self):
        if not self.hidden:
            self.session()
            return
        while not self.stop_now:
            try:
                if self.allowed():
                    self.set = HsSettings(self.set.path)
                    self.session()
            except Exception as error:  # never stops the job it lives in
                self.log("headshot sound: %r" % error)
                time.sleep(20)
            time.sleep(self.WAIT)

    def session(self):
        self.load_saved()
        path = os.path.join(self.io, "br95_hs.txt")

        def stamp():
            try:
                s = os.stat(path)
                return s.st_mtime_ns, s.st_size
            except OSError:
                return None

        def read():
            try:
                with open(path, encoding="ascii", errors="replace") as f:
                    return f.read(64)
            except OSError:
                return ""

        k = HS_K  # wakes up as soon as the game writes in the folder
        watch = k.FindFirstChangeNotificationW(ctypes.c_wchar_p(self.io), False, 0x18)
        watch = None if watch in (None, ctypes.c_void_p(-1).value) else ctypes.c_void_p(watch)

        seen, last = stamp(), read()  # an old headshot must not play at the start
        n, next_beat, next_look, looks = int(time.time()), 0.0, 0.0, 0
        self.ready.set()
        while not self.stop_now:
            now = time.perf_counter()
            if self.hidden and now >= next_look:
                next_look = now + 1
                looks += 1
                if hs_running(HS_WINDOW) or (looks % 5 == 0 and not (hs_game_running() and os.path.isfile(self.script))):
                    break
            s = stamp()
            if s is not None and s != seen:
                text = read()
                if text.startswith("BR95HS1|") and text.endswith("|END"):  # complete
                    seen = s
                    if text != last:  # one line = one sound
                        last = text
                        self.play()
                        self.hits += 1
            if now >= next_beat:
                next_beat = now + self.BEAT
                n += 1
                self.beat(n)
            try:
                what, value = self.todo.get_nowait()
                while what == "volume" and not self.todo.empty() and self.todo.queue[0][0] == "volume":
                    what, value = self.todo.get_nowait()  # only the last place of the slider
                if what == "choose":
                    self.choose(value)
                elif what == "play":
                    self.play()
                elif what == "base":
                    self.base()
                elif what == "volume" and self.samples is not None:
                    self.speaker.set(self.samples, self.set.volume)
                elif what == "mode":
                    next_beat = 0.0
            except queue.Empty:
                if watch is None:
                    time.sleep(0.008)
                elif k.WaitForSingleObject(watch, self.TICK_MS) == 0:
                    k.FindNextChangeNotification(watch)
        if watch is not None:
            k.FindCloseChangeNotification(watch)
        self.speaker.close()
        self.silence()


def hs_start_hidden(game, log=None):
    """Called by the launcher's background job: nothing to open, nothing to see."""
    if not hs_take(HS_HIDDEN):
        return None
    player = HsPlayer(game, hidden=True, log=log)
    player.start()
    atexit.register(player.silence)
    return player


def hs_build_window(root, player, tk, filedialog):
    settings = player.set
    bg, panel, red, grey, white = "#101216", "#1a1d23", "#d4232b", "#9aa0aa", "#f2f2f2"
    root.title("RUST SFX HS")
    root.configure(bg=bg)
    root.resizable(False, False)

    def text(parent, value, size=10, color=white, bold=False, **kw):
        return tk.Label(parent, text=value, bg=parent["bg"], fg=color, anchor="w", justify="left",
                        font=("Segoe UI", size, "bold" if bold else "normal"), **kw)

    def button(parent, value, command, color):
        return tk.Button(parent, text=value, command=command, bg=color, fg=white, activebackground=color,
                         activeforeground=white, relief="flat", bd=0, padx=16, pady=8, cursor="hand2",
                         font=("Segoe UI", 10, "bold"))

    text(root, "RUST SFX HS", 18, bold=True).pack(fill="x", padx=20, pady=(16, 0))
    state = text(root, "", 10, grey)
    state.pack(fill="x", padx=20, pady=(0, 10))

    box = tk.Frame(root, bg=panel)
    box.pack(fill="x", padx=20)
    text(box, hs_say("Headshot sound", "Son des headshots"), 9, grey).pack(fill="x", padx=14, pady=(10, 0))
    name = text(box, "", 12, bold=True, width=36)
    name.pack(fill="x", padx=14)
    row = tk.Frame(box, bg=panel)
    row.pack(fill="x", padx=14, pady=(8, 4))

    def pick():
        f = filedialog.askopenfilename(parent=root, title=hs_say("Pick your sound", "Choisis ton son"),
                                       filetypes=[(hs_say("Sounds", "Sons"), HS_KINDS), (hs_say("All files", "Tous les fichiers"), "*.*")])
        if f:
            player.todo.put(("choose", f))

    button(row, hs_say("Listen", "Écouter"), lambda: player.todo.put(("play", None)), red).pack(side="left")
    button(row, hs_say("My own sound", "Mon propre son"), pick, "#2c313a").pack(side="left", padx=8)
    button(row, hs_say("Reset", "Remettre"), lambda: player.todo.put(("base", None)), "#2c313a").pack(side="left")
    warn = text(box, "", 9, "#ffb74a", wraplength=380)
    warn.pack(fill="x", padx=14, pady=(0, 8))

    text(root, "Volume", 9, grey).pack(fill="x", padx=20, pady=(12, 0))
    vol = tk.Scale(root, from_=0, to=100, orient="horizontal", bg=bg, fg=white, troughcolor=panel,
                   highlightthickness=0, bd=0, activebackground=red, font=("Segoe UI", 9))
    vol.set(settings.volume)

    def on_volume(v):
        settings.volume = int(float(v))
        player.todo.put(("volume", None))

    vol.configure(command=on_volume)
    vol.pack(fill="x", padx=20)

    on = tk.BooleanVar(value=settings.on)

    def on_switch():
        settings.on = on.get()
        settings.save()
        player.todo.put(("mode", None))

    tk.Checkbutton(root, text=hs_say("Headshot sound on", "Activer le son"), variable=on, command=on_switch, bg=bg, fg=white, selectcolor=panel,
                   activebackground=bg, activeforeground=white, anchor="w",
                   font=("Segoe UI", 10, "bold")).pack(fill="x", padx=16, pady=(4, 0))

    mode = tk.StringVar(value=settings.mode)

    def on_mode():
        settings.mode = mode.get()
        settings.save()
        player.todo.put(("mode", None))

    for value, label in (("all", hs_say("Every bullet in the head", "À chaque balle dans la tête")),
                         ("kill", hs_say("Only when it knocks or kills", "Seulement quand ça met à terre ou ça tue"))):
        tk.Radiobutton(root, text=label, value=value, variable=mode, command=on_mode, bg=bg, fg=white,
                       selectcolor=panel, activebackground=bg, activeforeground=white, anchor="w",
                       font=("Segoe UI", 10)).pack(fill="x", padx=16)
    foot = text(root, "\n", 9, grey)
    foot.pack(fill="x", padx=20, pady=(12, 16))

    def refresh():
        n = player.hits
        state.configure(text=hs_say("Off: you hear the normal sound of the game", "Coupé : tu entends le son normal du jeu")
                        if not settings.on else hs_say("Running, waiting for a headshot", "En marche, en attente d'un headshot")
                        if n == 0 else hs_say(f"Headshots played: {n}", f"Headshots joués : {n}"))
        foot.configure(text=hs_say("Done? Close this window: the sound works by itself\nas soon as the game runs.",
                                "C'est réglé ? Ferme cette fenêtre : le son marche tout seul\ndès que le jeu est lancé.")
                       if hs_running(HS_HIDDEN) else
                       hs_say("Keep this window open while you play (you can minimize it).\n"
                           "If you close it, the normal sound of the game is back.",
                           "Laisse cette fenêtre ouverte pendant que tu joues (tu peux la réduire).\n"
                           "Si tu la fermes, le son normal du jeu revient."))
        label = settings.label or HS_BASE_NAME
        name.configure(text=label if len(label) <= 38 else label[:35] + "...")
        warn.configure(text=player.message)
        root.after(250, refresh)

    refresh()

    def close():
        settings.save()
        player.stop_now = True
        player.join(2)
        root.destroy()

    root.protocol("WM_DELETE_WINDOW", close)


def hs_open_window(game):
    import tkinter as tk
    from tkinter import filedialog, messagebox
    already, there = not hs_take(HS_WINDOW), bool(game) and os.path.isfile(os.path.join(game, HS_SCRIPT))
    if already or not there:
        root = tk.Tk()
        root.withdraw()
        messagebox.showinfo("RUST SFX HS", hs_say("It is already open.", "C'est déjà ouvert.") if already else
                            hs_say("The mod is not in the game folder: copy the jupiter folder of the zip into it.",
                                "Le mod n'est pas dans le dossier du jeu : copie le dossier jupiter du zip dedans."))
        return
    try:
        ctypes.windll.shcore.SetProcessDpiAwareness(1)
    except (OSError, AttributeError):
        pass
    player = HsPlayer(game)
    root = tk.Tk()
    hs_build_window(root, player, tk, filedialog)
    player.start()
    root.mainloop()


def open_headshot(game):
    """The settings window of the headshot sound, in its own process."""
    pythonw = os.path.join(os.path.dirname(sys.executable), "pythonw.exe")
    if not os.path.isfile(pythonw):
        pythonw = sys.executable
    subprocess.Popen([pythonw, os.path.join(HERE, "core.py"), "--headshot", os.path.normpath(game)], cwd=HERE,
                     close_fds=True, creationflags=0x00000008 | 0x00000200)


if __name__ == "__main__" and len(sys.argv) >= 3 and sys.argv[1] == "--wz-sync":
    WorldSync(sys.argv[2]).run()
if __name__ == "__main__" and len(sys.argv) >= 3 and sys.argv[1] == "--headshot":
    hs_open_window(os.path.normpath(sys.argv[2].strip().strip('"')))
