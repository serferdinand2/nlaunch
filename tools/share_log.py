"""share_log.py [Launch.log] [game.log]: makes a copy of the last session's logs that is safe to give to others.

Writes share/nosgoth-log-<time>.txt: the private match attempts, the network traffic with the game
server (only recorded by SHARE_LOGS=1 ./play.sh), then the whole game log. Removes SteamIDs, login
tickets, names (Steam, Mac, user folder), private network addresses and the lines that the game
encrypts, whose contents nobody here can check. Stops without writing if anything personal is left.
"""
import datetime, getpass, os, pathlib, re, socket, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
C = ROOT / "prefix/drive_c"
STEAM = C / "Program Files (x86)/Steam"
LOGS = C / "users" / getpass.getuser() / "Documents/My Games/Nosgoth/BCMPGame/Logs"
read = lambda p: pathlib.Path(p).read_text(errors="replace").replace("\r", "").replace("\0", "")
run = lambda *a: subprocess.run(a, capture_output=True, text=True).stdout.strip()

launch = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else LOGS / "Launch.log"
trace = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "logs/game.log"
game = read(launch)

# Everything that identifies the player. Short or everyday words would mangle the log, so skip those.
names = {getpass.getuser(), run("scutil", "--get", "ComputerName"), run("scutil", "--get", "LocalHostName"),
         run("scutil", "--get", "HostName"), socket.gethostname(), socket.gethostname().split(".")[0], run("id", "-F")}
names |= set(re.findall(r"\?Name=([^?\s]+)", game))
vdf = STEAM / "config/loginusers.vdf"
if vdf.exists():
    names |= set(re.findall(r'"(?:AccountName|PersonaName)"\s+"([^"]+)"', read(vdf)))
names |= {n.upper()[:15] for n in names}  # the Windows computer name
names |= {p for n in names for p in re.split(r"[ ._-]", n) if len(p) > 5}
names = {n for n in names if n}
common = {n for n in names if n.lower() in ("macbook", "player", "nosgoth", "unknown", "localhost")}
short = {n for n in names - common if len(n) <= 3}
names = sorted(names - common - short, key=len, reverse=True)
ids = set(re.findall(r"\b7656119\d{10}\b", game + (read(vdf) if vdf.exists() else "")))
accounts = {str(int(i) - 76561197960265728) for i in ids}

RULES = [
    (r"^(\[[\d.]+\] )\*: .*$", r"\1[encrypted by the game, removed]"),
    (r"(?i)(eims=|ticket[\"']?[:=] ?[\"']?|token[\"']?[:=] ?[\"']?|password[\"']?[:=] ?[\"']?|authorization: ?)[A-Za-z0-9+/=._-]{16,}", r"\1[removed]"),
    (r"\b7656119\d{10}\b", "[SteamID]"), (r"(?i)0x0110000[0-9a-f]{9}\b", "[SteamID]"), (r"\[?U:1:\d+\]?", "[SteamID]"),
    (r"[\w.+-]+@[\w-]+\.[\w.]+", "[email]"), (r"\b[0-9a-fA-F]{40,}\b", "[long code removed]"),
    (r"(?<![\w/+])[A-Za-z0-9+/]{60,}={0,2}", "[long code removed]"),
    (r"\b(?:192\.168|10\.\d+|172\.(?:1[6-9]|2\d|3[01]))\.\d+\.\d+\b", "[local address]"),
    (r"\b(?:[0-9a-f]{1,4}:){3,7}[0-9a-f:]{1,30}\b", "[IPv6 address]"),
]
if accounts:
    RULES.append((r"\b(?:%s)\b" % "|".join(accounts), "[SteamID]"))
RULES += [(r"(?i)" + re.escape(n), "[name]") for n in names]
# Short names only as whole words; everyday words only where they are clearly a name.
IN_CONTEXT = r"(?i)(\busers[\\/]+|[?&]Name=|\"(?:AccountName|PersonaName)\"\s+\")%s(?![\w.-])"
WHOLE_WORD = r"(?i)(?<![^\W_])%s(?![^\W_])"
RULES += [(WHOLE_WORD % re.escape(n), "[name]") for n in short]
RULES += [(IN_CONTEXT % re.escape(n), r"\1[name]") for n in common]
RULES += [(re.escape(c), "[match code]") for c in set(re.findall(r"NEW CODE:(\w+?)From:", game)) if len(c) > 5]

def clean(t):
    for a, b in RULES:
        t = re.sub(a, b, t, flags=re.M)
    return t

out = [f"Nosgoth log, {datetime.datetime.fromtimestamp(launch.stat().st_mtime):%Y-%m-%d %H:%M}, made by share_log.py",
       f"Setup: {run('sysctl', '-n', 'machdep.cpu.brand_string')}, macOS {run('sw_vers', '-productVersion')}, game run with Wine, "
       "started with the mod's own command line instead of its .NET launcher",
       "Personal details and the lines that the game encrypts ('*:') are removed.", ""]

# 1. Each private match attempt: from the request until the game gives up
L = game.split("\n")
starts = [i for i, l in enumerate(L) if "PrivateMatchPlaylistSearch" in l]
servers = set(re.findall(r'"ServerIP":"([\d.]+)"', game))
out += [f"== Private match attempts: {len(starts)}", ""]
for n, i in enumerate(starts, 1):
    out.append(f"-- attempt {n}")
    for l in L[i:i + 120]:
        out.append(l)
        if "Num Client Sessions after removal" in l or "LS_SearchCancelled" in l:
            break
    out.append("")

# 2. What was sent to and received from the game server, per connection
W = re.compile(r"^(?:(\d+\.\d+):)?(?:[0-9a-f]{4}:)?([0-9a-f]{4}):(trace|warn|err|fixme):winsock:(.*)$")
net, follow = [], {}
if trace.exists() and servers:
    for l in read(trace).split("\n"):
        m = W.match(l)
        if not m:
            continue
        t, _, _, msg = m.groups()
        s = re.search(r"(?:socket|handle|created) (0x[0-9a-f]+)", msg)
        s = s and s[1]
        if any(f"address {ip}," in msg for ip in servers) and s:
            if s not in follow:
                net.append(f"-- socket {s}")
            follow[s] = follow.get(s, 0)
        if s in follow and follow[s] < 400:
            follow[s] += 1
            net.append(f"{t or '-'} {msg}")
            if msg.startswith("closesocket"):
                del follow[s]
out += ["== Network calls to the game server " + (", ".join(sorted(servers)) or "(no server was assigned)"), ""]
out += net or ["(not recorded: start the game with SHARE_LOGS=1)"]

# Bytes per connection, only the lines where something changed
out += ["", "== Data exchanged with the game server (clock time, state, bytes received, bytes sent)", ""]
last, seen, nettop = {}, 0, ROOT / "logs/nettop.log"
if len(sys.argv) < 2 and nettop.exists():
    for l in read(nettop).split("\n"):
        t, _, rest = l.partition(",")
        conn, _, state = rest.partition(",")
        if any(ip in conn for ip in servers) and last.get(conn) != state:
            last[conn] = state
            seen += 1
            out.append(f"{t} {conn} {state.strip(',').replace(',', ' ')}")
if not seen:
    out.append("(none recorded)")

# 3. The mod's log and the whole game log
mod = STEAM / "steamapps/common/Nosgoth/BCMPMod.log"
out += ["", "== BCMPMod.log", "", read(mod) if mod.exists() else "(none)", "", "== Launch.log", "", game]

text = clean("\n".join(out))
left = [k for k, v in {"a name": names, "a SteamID": ids | accounts}.items() if any(x.lower() in text.lower() for x in v)]
left += [k for k, r in {"a SteamID": r"7656119\d{10}|0x0110000", "an encrypted line": r"(?m)^\[[\d.]+\] \*:", "an email address": r"[\w.]+@[\w-]+\.\w"}.items() if re.search(r, text)]
left += ["a name"] if any(re.search(WHOLE_WORD % re.escape(n), text) for n in short) else []
left += ["a name"] if any(re.search(IN_CONTEXT % re.escape(n), text) for n in common) else []
if left:
    sys.exit("Not written, the cleaned log still contains: " + ", ".join(sorted(set(left))))
(ROOT / "share").mkdir(exist_ok=True)
dest = ROOT / "share" / f"nosgoth-log-{datetime.datetime.fromtimestamp(launch.stat().st_mtime):%Y-%m-%d-%H%M}.txt"
dest.write_text(text)
if common:
    print(f"Note: these everyday words are also part of a name on this Mac or in the game, so they were only removed where "
          f"they're clearly a name: {', '.join(sorted({n.lower() for n in common}))}. Check the log before you share it.")
print(f"Log to share: {dest} ({len(text) // 1024} KB, {len(starts)} private match attempts, {len(net)} network calls, {seen} data samples)")
