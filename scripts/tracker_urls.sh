#!/bin/sh
# Print Rocket League Tracker Network profile URLs for every player in a replay.
#
# Linux version. Needs only sh, awk, od and other basic tools that every distribution has.
# tracker_urls.ps1 is the Windows version: keep the behaviour of the two the same.

usage='usage: tracker_urls [replay] [--json] [--open] [--demos <folder>]

  replay            path, file name or replay ID; the first characters are enough
                    if only one replay matches (default: the newest replay)
  --json            print JSON
  --open            also open the profiles in the default browser
  --demos <folder>  folder with the replays'

die() {
    printf 'error: %s\n' "$1" >&2
    exit 1
}

# --- Finding the replay ----------------------------------------------------------------

# On Linux the game runs through Proton, so its Documents folder is inside the Steam library.
default_demos() {
    inside='steamapps/compatdata/252950/pfx/drive_c/users/steamuser/Documents/My Games/Rocket League/TAGame/Demos'
    for steam in "$HOME/.local/share/Steam" "$HOME/.steam/steam" \
        "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam" \
        "$HOME/snap/steam/common/.local/share/Steam"; do
        if [ -d "$steam/$inside" ]; then
            printf '%s\n' "$steam/$inside"
            return
        fi
        # The game may be in a Steam library on another drive.
        [ -f "$steam/steamapps/libraryfolders.vdf" ] || continue
        found=$(sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)".*/\1/p' \
            "$steam/steamapps/libraryfolders.vdf" | while IFS= read -r library; do
            if [ -d "$library/$inside" ]; then
                printf '%s\n' "$library/$inside"
                break
            fi
        done)
        if [ -n "$found" ]; then
            printf '%s\n' "$found"
            return
        fi
    done
}

lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# Sets $file, or stops with an error.
find_replay() {
    file=
    if [ -n "$wanted" ]; then
        for path in "$wanted" ${demos:+"$demos/$wanted" "$demos/$wanted.replay"}; do
            if [ -f "$path" ]; then
                file=$path
                return
            fi
        done
    fi
    [ -n "$demos" ] || die 'could not find the Rocket League replay folder, pass it with --demos <folder>'
    if [ -z "$wanted" ]; then
        # shellcheck disable=SC2012  # ls is the only portable way to sort by time
        file=$(ls -t "$demos"/*.replay 2>/dev/null | head -n 1)
        [ -n "$file" ] || die "no .replay files in $demos"
        return
    fi
    prefix=$(lower "$wanted")
    names=
    count=0
    for path in "$demos"/*.replay; do
        [ -f "$path" ] || continue
        name=${path##*/}
        case $(lower "$name") in
        "$prefix"*)
            file=$path
            names="$names${names:+, }$name"
            count=$((count + 1))
            ;;
        esac
    done
    [ "$count" -ne 0 ] || die "replay not found: $wanted (also looked in $demos)"
    [ "$count" -eq 1 ] || die "$wanted matches several replays: $names"
}

# --- Reading the header and building the links -----------------------------------------

# awk gets the bytes as numbers, because it cannot read binary data itself. It returns every
# special character as a \0ooo escape, which printf %b turns back into the right byte. That
# way it does not matter how a particular awk handles Unicode.
# shellcheck disable=SC2016
program='
function u32(    v) {
    if (pos + 4 > len) { bad = 1; return 0 }
    v = b[pos] + 256 * b[pos + 1] + 65536 * b[pos + 2] + 16777216 * b[pos + 3]
    pos += 4
    return v
}
function i32(    v) { v = u32(); return v >= 2147483648 ? v - 4294967296 : v }
function byte() { if (pos >= len) { bad = 1; return 0 } return b[pos++] }
function skip(n) { if (n < 0 || pos + n > len) bad = 1; else pos += n }

# 64-bit number as decimal text. awk numbers are only exact up to 2^53, and Steam IDs are
# larger, so this is a long division on four 16-bit pieces.
function u64(path,    d, i, r, out, left) {
    if (pos + 8 > len) { bad = 1; return "0" }
    for (i = 0; i < 8; i++) raw[path, i] = b[pos + i]
    for (i = 0; i < 4; i++) d[i] = b[pos + 2 * i] + 256 * b[pos + 2 * i + 1]
    pos += 8
    out = ""
    do {
        r = 0
        left = 0
        for (i = 3; i >= 0; i--) {
            r = r * 65536 + d[i]
            d[i] = int(r / 10)
            r -= d[i] * 10
            left += d[i]
        }
        out = r out
    } while (left > 0)
    return out
}

function utf8(c) {
    if (c < 128) return T[c]
    if (c < 2048) return T[192 + int(c / 64)] T[128 + c % 64]
    if (c < 65536) return T[224 + int(c / 4096)] T[128 + int(c / 64) % 64] T[128 + c % 64]
    return T[240 + int(c / 262144)] T[128 + int(c / 4096) % 64] T[128 + int(c / 64) % 64] T[128 + c % 64]
}
function text(    n, i, c, low, out) {
    n = i32()
    if (bad || n == 0) return ""
    out = ""
    if (n > 0) {
        if (pos + n > len) { bad = 1; return "" }
        for (i = 0; i < n - 1; i++) {
            c = b[pos + i]
            out = out utf8(c >= 128 && c < 160 ? W[c - 127] : c)
        }
        pos += n
        return out
    }
    n = -2 * n  # a negative length means UTF-16
    if (pos + n > len) { bad = 1; return "" }
    for (i = 0; i < n - 2; i += 2) {
        c = b[pos + i] + 256 * b[pos + i + 1]
        if (c >= 55296 && c < 57344) {
            low = i + 2 < n - 2 ? b[pos + i + 2] + 256 * b[pos + i + 3] : 0
            if (c < 56320 && low >= 56320 && low < 57344) {
                c = 65536 + (c - 55296) * 1024 + low - 56320
                i += 2
            } else c = 65533
        }
        out = out utf8(c)
    }
    pos += n
    return out
}

# Stores every value in V under its path, for example V["/PlayerStats/0/Name"].
function props(path, depth,    key, kind, size, idx) {
    if (depth > 50) bad = 1
    while (!bad) {
        key = text()
        if (bad || key == "None" || key == "") return
        kind = text()
        size = i32()
        idx = i32()
        if (idx) key = key "[" idx "]"  # fixed-size arrays repeat the key
        value(path "/" key, kind, size, depth)
    }
}
function value(path, kind, size, depth,    e, n, i) {
    if (kind == "IntProperty") V[path] = i32()
    else if (kind == "QWordProperty") V[path] = u64(path)
    else if (kind == "StrProperty" || kind == "NameProperty") V[path] = text()
    else if (kind == "BoolProperty") V[path] = byte() ? 1 : 0
    else if (kind == "FloatProperty") skip(4)
    else if (kind == "ByteProperty") {
        e = text()
        if (e == "None") V[path] = byte()
        # Some older replays store the value directly, without the enum type in front.
        else V[path] = (e == "OnlinePlatform_Steam" || e == "OnlinePlatform_PS4") ? e : text()
    } else if (kind == "ArrayProperty") {
        n = i32()
        for (i = 0; i < n && !bad; i++) props(path "/" i, depth + 1)
        V[path] = n
    } else if (kind == "StructProperty") { text(); props(path, depth + 1) }
    else skip(size)
}

# Percent-encode everything but plain characters, so that spaces, symbols and non-Latin
# names survive.
function url(slug, id,    i, c, out) {
    out = ""
    for (i = 1; i <= length(id); i++) {
        c = substr(id, i, 1)
        if (c == "\\") {
            out = out sprintf("%%%02X", substr(id, i + 2, 1) * 64 + substr(id, i + 3, 1) * 8 + substr(id, i + 4, 1))
            i += 4
        } else if (c ~ /[A-Za-z0-9_.~-]/) out = out c
        else out = out sprintf("%%%02X", ord[c])
    }
    return "https://rocketleague.tracker.network/rocket-league/profile/" slug "/" out "/overview"
}
# The PlayStation online ID stored in the replay, or "" (not every replay has it).
function psn_id(path,    i, c, out, zeros) {
    out = zeros = ""
    for (i = 0; i < 16; i++) {
        c = raw[path (i < 8 ? "/Data" : "/Data[1]"), i % 8] + 0
        if (c == 0) zeros = zeros T[0]
        else if (c < 128) { out = out zeros T[c]; zeros = "" }
    }
    return out
}
function either(a, c) { return a != "" && a != "0" ? a : c }

function plain(s) { gsub(/\\00[0-3][0-7]|\\0177/, "?", s); return s }
function quoted(s,    i, c, o, out) {
    if (s == "") return "null"
    out = ""
    for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (c == "\\") {
            o = substr(s, i + 2, 3)
            i += 4
            if (o == "134") out = out T[92] T[92]
            else if (o < "040") out = out T[92] sprintf("u%04x", substr(o, 2, 1) * 8 + substr(o, 3, 1))
            else out = out "\\0" o
        } else if (c == "\"") out = out T[92] c
        else out = out c
    }
    return "\"" out "\""
}
function stop(message) { print "error: " message | "cat >&2"; close("cat >&2"); exit 1 }

BEGIN {
    for (i = 0; i < 256; i++) {
        c = i > 31 && i < 127 ? sprintf("%c", i) : ""
        T[i] = c == "" || i == 92 ? sprintf("\\0%03o", i) : c
        if (c != "") ord[c] = i
    }
    # What bytes 128 to 159 mean in Windows-1252.
    split("8364 65533 8218 402 8222 8230 8224 8225 710 8240 352 8249 338 65533 381 65533 " \
          "65533 8216 8217 8220 8221 8226 8211 8212 732 8482 353 8250 339 65533 382 376", W, " ")
    # Platform name in the replay -> tracker slug and label. "Dingo" is the internal name of
    # the Xbox and "NNX" that of the Switch.
    n = split("Steam steam Steam Epic epic Epic PS4 psn PlayStation PS5 psn PlayStation " \
              "Dingo xbl Xbox NNX switch Switch OldNNX switch Switch Switch switch Switch", m, " ")
    for (i = 1; i < n; i += 3) { slugs[m[i]] = m[i + 1]; labels[m[i]] = m[i + 2] }
    len = pos = bad = 0
}
{ for (i = 1; i <= NF; i++) b[len++] = $i + 0 }

END {
    skip(8)  # header size, checksum
    engine = i32()
    licensee = i32()
    if (engine >= 866 && licensee >= 18) i32()  # net version
    kind = text()
    if (!bad && index(kind, "TAGame.Replay") != 1) stop("not a Rocket League replay")
    props("", 0)
    if (bad) stop("unexpected data at byte " pos)

    file = ENVIRON["RL_FILE"]
    gsub(/\\/, "\\0134", file)
    base = file
    sub(/.*\//, "", base)
    count = V["/PlayerStats"] + 0
    if (count < 1) stop(base " lists no players")

    for (i = 0; i < count; i++) {
        p = "/PlayerStats/" i
        id = p "/PlayerID"
        plat = V[p "/Platform"] != "" ? V[p "/Platform"] : V[id "/Platform"]
        sub(/^OnlinePlatform_/, "", plat)
        slug = slugs[plat]
        label[i] = slug != "" ? labels[plat] : (plat != "" ? plat : "unknown")
        name[i] = V[p "/Name"]
        team[i] = V[p "/Team"]
        online = either(V[p "/OnlineID"], V[id "/Uid"])
        epic[i] = slug == "epic"
        account[i] = V[id "/EpicAccountId"]
        psn = slug == "psn" ? psn_id(id "/NpId/Handle") : ""
        link[i] = note[i] = ""

        if (V[p "/bBot"]) { label[i] = "Bot"; note[i] = "bot, no profile" }
        else if (slug == "") note[i] = "unsupported platform: " label[i]
        else if (either(V[id "/SplitscreenID"], "") != "") note[i] = "split-screen guest, no profile of their own"
        else if (slug == "steam") {
            if (either(online, "") != "") link[i] = url(slug, online)
            else note[i] = "no Steam ID in the replay"
        } else if (psn != "") {
            # More reliable than the name, which the profanity filter of the game may have censored.
            name[i] = psn
            link[i] = url(slug, psn)
        } else if (name[i] ~ /^[*]+$/) note[i] = "name was censored by the game, so there is no name to look up"
        else if (name[i] != "") link[i] = url(slug, name[i])  # the tracker looks these up by name
        else note[i] = "no name in the replay"
    }

    blue = V["/Team0Score"] + 0
    orange = V["/Team1Score"] + 0
    if (format == "links") {
        for (i = 0; i < count; i++) if (link[i] != "") print link[i]
    } else if (format == "json") {
        print "{"
        print "  \"file\": " quoted(file) ","
        print "  \"name\": " quoted(V["/ReplayName"]) ","
        print "  \"date\": " quoted(V["/Date"]) ","
        print "  \"type\": " quoted(V["/MatchType"]) ","
        print "  \"map\": " quoted(V["/MapName"]) ","
        print "  \"score\": [" blue ", " orange "],"
        print "  \"players\": ["
        for (i = 0; i < count; i++) {
            print "    {"
            print "      \"name\": " (name[i] == "" ? "\"\"" : quoted(name[i])) ","
            print "      \"team\": " (team[i] == "" ? "null" : team[i]) ","
            print "      \"platform\": " quoted(label[i]) ","
            print "      \"url\": " quoted(link[i]) ","
            print "      \"note\": " quoted(note[i]) (epic[i] ? "," : "")
            if (epic[i]) print "      \"epic_account_id\": " quoted(account[i])
            print "    }" (i < count - 1 ? "," : "")
        }
        print "  ]"
        print "}"
    } else {
        print plain(base "  |  " V["/Date"] "  |  " V["/MatchType"]) "  |  Blue " blue " - " orange " Orange"
        # Spectators of private matches are stored with team -1.
        split("Blue Orange Spectators", titles, " ")
        for (t = 1; t <= 3; t++) {
            shown = 0
            for (i = 0; i < count; i++) {
                if ((team[i] == "0" ? 1 : team[i] == "1" ? 2 : 3) != t) continue
                if (!shown++) print "\n" titles[t]
                print "  " plain(name[i] " (" label[i] "): " (link[i] != "" ? link[i] : note[i]))
            }
        }
    }
}'

# Prints the replay in $file as text, json or links.
show() {
    # The first four bytes are the size of the header. The rest of the file is not needed.
    # shellcheck disable=SC2046
    set -- "$1" $(od -An -v -tu1 -N4 "$file")
    [ $# -eq 5 ] || die "${file##*/} is not a Rocket League replay"
    size=$(($2 + 256 * $3 + 65536 * $4 + 8))
    [ "$5" -eq 0 ] || die "${file##*/} is not a Rocket League replay"
    out=$(od -An -v -tu1 -N "$size" "$file" | RL_FILE=$file LC_ALL=C awk -v format="$1" "$program") || exit 1
    printf '%b\n' "$out"
}

# --- Command line ----------------------------------------------------------------------

wanted=
demos=
format=text
open=
while [ $# -gt 0 ]; do
    case $1 in
    --json) format=json ;;
    --open) open=1 ;;
    --demos)
        [ $# -gt 1 ] || die '--demos needs a folder'
        shift
        demos=${1%/}
        ;;
    -h | --help)
        printf '%s\n' "$usage"
        exit 0
        ;;
    -*) die "unexpected argument: $1
$usage" ;;
    *)
        [ -z "$wanted" ] || die "unexpected argument: $1
$usage"
        wanted=$1
        ;;
    esac
    shift
done

[ -n "$demos" ] || demos=$(default_demos)
find_replay
[ -r "$file" ] || die "cannot read $file"
show "$format"

if [ -n "$open" ]; then
    command -v xdg-open >/dev/null 2>&1 || die 'cannot open a browser: xdg-open is not installed'
    show links | while IFS= read -r link; do
        [ -z "$link" ] || xdg-open "$link" >/dev/null 2>&1
    done
fi
