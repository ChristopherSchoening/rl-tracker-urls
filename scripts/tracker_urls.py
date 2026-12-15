"""Print Rocket League Tracker Network profile URLs for every player in a replay.

Standard library only. Reads just the replay header, so it is fast and works offline.

    python tracker_urls.py                  newest replay in the Demos folder
    python tracker_urls.py <path|name|id>   a specific replay
    python tracker_urls.py --json           machine-readable output
    python tracker_urls.py --open           also open the profiles in the default browser
"""
import argparse
import json
import os
import struct
import sys
import webbrowser
from pathlib import Path
from urllib.parse import quote

URL ="https://rocketleague.tracker.network/rocket-league/profile/{slug}/{ident}/overview"

# Platform name in the replay -> (tracker slug, label). "Dingo" is Xbox's internal
# name and "NNX" is the Switch's.
PLATFORMS = {
    "Steam": ("steam", "Steam"),
    "Epic": ("epic", "Epic"),
    "PS4": ("psn", "PlayStation"),
    "PS5": ("psn", "PlayStation"),
    "Dingo": ("xbl", "Xbox"),
    "NNX": ("switch", "Switch"),
    "OldNNX": ("switch", "Switch"),
    "Switch": ("switch", "Switch"),
}


class ReplayError(Exception):
    pass


class Reader:
    def __init__(self, data):
        self.data, self.pos = data, 0

    def take(self, n):
        if n < 0 or self.pos + n > len(self.data):
            raise ReplayError(f"unexpected data at byte {self.pos}")
        chunk = self.data[self.pos : self.pos + n]
        self.pos += n
        return chunk

    def num(self, fmt):
        return struct.unpack("<" + fmt, self.take(struct.calcsize("<" + fmt)))[0]

    def string(self):
        n = self.num("i")
        if n == 0:
            return ""
        if n > 0:
            return self.take(n)[:-1].decode("cp1252", "replace")
        return self.take(-2 * n)[:-2].decode("utf-16-le", "replace")  # negative = UTF-16


def read_props(r):
    out = {}
    while (key := r.string()) not in ("None", ""):
        index, value = read_value(r)
        out[f"{key}[{index}]" if index else key] = value  # fixed-size arrays repeat the key
    return out


def read_value(r):
    kind = r.string()
    size = r.num("i")
    index = r.num("i")
    return index, read_typed(r, kind, size)


def read_typed(r, kind, size):
    if kind == "IntProperty":
        return r.num("i")
    if kind == "FloatProperty":
        return r.num("f")
    if kind == "QWordProperty":
        return r.num("Q")
    if kind in ("StrProperty", "NameProperty"):
        return r.string()
    if kind == "BoolProperty":
        return bool(r.num("B"))
    if kind == "ByteProperty":
        enum = r.string()
        if enum == "None":
            return r.num("B")
        # Some older replays store the value directly, without the enum type in front.
        return enum if enum in ("OnlinePlatform_Steam", "OnlinePlatform_PS4") else r.string()
    if kind == "ArrayProperty":
        return [read_props(r) for _ in range(r.num("i"))]
    if kind == "StructProperty":
        r.string()  # struct type
        return read_props(r)
    r.take(size)  # unknown type: skip it
    return None


def read_header(path):
    r = Reader(Path(path).read_bytes())
    r.num("I"), r.num("I")  # header size, CRC
    engine, licensee = r.num("i"), r.num("i")
    if engine >= 866 and licensee >= 18:
        r.num("i")  # net version
    if not r.string().startswith("TAGame.Replay"):
        raise ReplayError("not a Rocket League replay")
    return read_props(r)


def default_demos():
    docs = Path.home() / "Documents"
    if sys.platform == "win32":
        import winreg

        # Documents may have been moved, for example into OneDrive.
        key = r"Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders"
        try:
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, key) as k:
                docs = Path(os.path.expandvars(winreg.QueryValueEx(k, "Personal")[0]))
        except OSError:
            pass
    return docs / "My Games" / "Rocket League" / "TAGame" / "Demos"


def find_replay(arg, demos):
    if arg:
        for p in (Path(arg), demos / arg, demos / f"{arg}.replay"):
            if p.is_file():
                return p
        hits = [p for p in demos.glob("*.replay") if p.name.lower().startswith(arg.lower())]
        if len(hits) == 1:
            return hits[0]
        if hits:
            raise ReplayError(f"{arg} matches several replays: " + ", ".join(p.name for p in hits))
        raise ReplayError(f"replay not found: {arg} (also looked in {demos})")
    replays = [p for p in demos.glob("*.replay") if p.is_file()]
    if not replays:
        raise ReplayError(f"no .replay files in {demos}")
    return max(replays, key=lambda p: p.stat().st_mtime)


def psn_id(pid):
    """The PlayStation online ID stored in the replay, or "" (not every replay has it)."""
    handle = (pid.get("NpId") or {}).get("Handle") or {}
    raw = struct.pack("<QQ", handle.get("Data") or 0, handle.get("Data[1]") or 0)
    return raw.rstrip(b"\0").decode("ascii", "ignore")


def describe(player):
    pid = player.get("PlayerID") or {}
    raw = str(player.get("Platform") or pid.get("Platform") or "").replace("OnlinePlatform_", "")
    slug, label = PLATFORMS.get(raw, (None, raw or "unknown"))
    name = player.get("Name") or ""
    online_id = player.get("OnlineID") or pid.get("Uid") or 0
    info = {
        "name": name,
        "team": player.get("Team"),
        "platform": label,
        "url": None,
        "note": None,
    }
    if slug == "epic":
        info["epic_account_id"] = pid.get("EpicAccountId") or None
    if player.get("bBot"):
        info["platform"], info["note"] = "Bot", "bot, no profile"
    elif slug is None:
        info["note"] = f"unsupported platform: {label}"
    elif pid.get("SplitscreenID"):
        info["note"] = "split-screen guest, no profile of their own"
    elif slug == "steam":
        if online_id:
            info["url"] = URL.format(slug=slug, ident=online_id)
        else:
            info["note"] = "no Steam ID in the replay"
    elif slug == "psn" and psn_id(pid):
        # More reliable than the name, which the game's profanity filter may have censored.
        info["name"] = psn_id(pid)
        info["url"] = URL.format(slug=slug, ident=quote(info["name"], safe=""))
    elif name and not name.strip("*"):
        info["note"] = "name was censored by the game, so there is no name to look up"
    elif name:
        # The tracker looks up non-Steam players by name. quote() keeps spaces,
        # symbols and non-Latin names intact in the URL.
        info["url"] = URL.format(slug=slug, ident=quote(name, safe=""))
    else:
        info["note"] = "no name in the replay"
    return info


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description="Tracker Network URLs for the players in a replay")
    ap.add_argument("replay", nargs="?", help="path, file name or replay id (default: newest)")
    ap.add_argument("--demos", type=Path, default=default_demos(),
                    help="folder with the replays (default: %(default)s)")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--open", action="store_true", help="open the profiles in the default browser")
    args = ap.parse_args()

    try:
        path = find_replay(args.replay, args.demos)
        head = read_header(path)
    except (ReplayError, OSError, struct.error) as e:
        sys.exit(f"error: {e}")

    players = [describe(p) for p in head.get("PlayerStats") or []]
    if not players:
        sys.exit(f"error: {path.name} lists no players")
    match = {
        "file": str(path),
        "name": head.get("ReplayName"),
        "date": head.get("Date"),
        "type": head.get("MatchType"),
        "map": head.get("MapName"),
        "score": [head.get("Team0Score", 0), head.get("Team1Score", 0)],
        "players": players,
    }

    if args.json:
        print(json.dumps(match, indent=2, ensure_ascii=False))
    else:
        print(f"{path.name}  |  {match['date']}  |  {match['type']}  |  "
              f"Blue {match['score'][0]} - {match['score'][1]} Orange")
        blue = [p for p in players if p["team"] == 0]
        orange = [p for p in players if p["team"] == 1]
        # Spectators of private matches are stored with team -1.
        others = [p for p in players if p["team"] not in (0, 1)]
        for title, group in (("Blue", blue), ("Orange", orange), ("Spectators", others)):
            if group:
                print(f"\n{title}")
            for p in group:
                print(f"  {p['name']} ({p['platform']}): {p['url'] or p['note']}")

    if args.open:
        for p in players:
            if p["url"]:
                webbrowser.open_new_tab(p["url"])


if __name__ == "__main__":
    main()
