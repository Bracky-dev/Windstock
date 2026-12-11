"""
PoGO private server — ONE launcher that runs everything in a single process:
the DNS redirector (UDP 53) and the game server (TCP 443, fake PTC SSO + RPC).

  Local (same Wi-Fi as the phone):
      py run.py                      # auto-detects this PC's LAN IP
  Remote (server with a public IP / VPS):
      py run.py 203.0.113.7          # the IP the phone should be pointed at
      RUN_IP=203.0.113.7 py run.py

Point the phone's Wi-Fi DNS at the IP this prints. Both 53/udp and 443/tcp must be
reachable from the phone (open them in the firewall; on Windows low ports are fine
without admin, but a firewall *allow* rule for inbound may be needed).

Build a standalone .exe (no Python needed on the target):
      py -m PyInstaller --onefile --name pogo-server \
         --add-data "certs;certs" --collect-all s2sphere run.py
"""
import os
import re
import socket
import sys
import threading
import time

# ---- resource base (works when frozen by PyInstaller too) -------------------
if getattr(sys, "frozen", False):
    BASE = sys._MEIPASS                         # bundled read-only data
else:
    BASE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, BASE)


# Plain ASCII on purpose: the Windows console is cp1252, so block-drawing
# characters raise UnicodeEncodeError the moment they're printed.
BANNER = r"""
 __        _____ _   _ ____  ____ _____ ___   ____ _  __
 \ \      / /_ _| \ | |  _ \/ ___|_   _/ _ \ / ___| |/ /
  \ \ /\ / / | ||  \| | | | \___ \ | || | | | |   | ' /
   \ V  V /  | || |\  | |_| |___) || || |_| | |___| . \
    \_/\_/  |___|_| \_|____/|____/ |_| \___/ \____|_|\_\
"""


def _route_ip():
    """The address the OS would send internet traffic from."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("8.8.8.8", 80))              # no packets sent; reveals iface IP
        return s.getsockname()[0]
    except OSError:
        return ""
    finally:
        s.close()


def _local_ips():
    out = []
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ip = info[4][0]
            if ip not in out:
                out.append(ip)
    except OSError:
        pass
    return out


def is_cgnat(ip):
    """100.64.0.0/10 -- carrier-grade NAT, which is what Tailscale hands out."""
    try:
        a, b = (int(x) for x in ip.split(".")[:2])
    except ValueError:
        return False
    return a == 100 and 64 <= b <= 127


def _usable(ip):
    return bool(ip) and not ip.startswith(("127.", "169.254."))


def detect_ip():
    """This PC's address on the phone's network.

    The obvious trick -- open a UDP socket towards the internet and read back the
    local address -- returns whichever interface holds the DEFAULT ROUTE, and with
    Tailscale running that is the 100.x tailnet address. The DNS redirector then
    answers the game with an address the phone can only reach while its own
    Tailscale is up, so the game silently fails to connect while everything else
    looks fine. Prefer a real LAN address, and only fall back to the tailnet one.
    """
    route = _route_ip()
    if _usable(route) and not is_cgnat(route):
        return route
    # Host-only adapters (VMware, VirtualBox, Hyper-V) always take the .1 of their
    # own subnet, so a .1 is the last thing to try, not the first.
    lan = [ip for ip in _local_ips() if _usable(ip) and not is_cgnat(ip)]
    lan.sort(key=lambda ip: ip.endswith(".1"))
    if lan:
        return lan[0]
    return route or "127.0.0.1"


def _setup_logging(ui_stream=None):
    """Tee ALL console output to server-log.txt next to the exe/script, so the
    full RPC / asset / map trace can be sent for debugging (the game client strips
    its own logs, so this server log is our only window into what happened).
    `ui_stream` (the server window's activity pane) gets a copy too."""
    import datadir
    log_dir = datadir.ensure()
    # APPEND, don't truncate. Opening "w" wiped the log on every restart, so
    # anything that happened in the previous session -- exactly the session you
    # want to look at when something "stopped working" -- was already gone by the
    # time anyone went looking. Roll over at 5 MB so it can't grow forever.
    log_path = os.path.join(log_dir, "server-log.txt")
    try:
        if os.path.getsize(log_path) > 5_000_000:
            os.replace(log_path, log_path + ".1")
    except OSError:
        pass
    try:
        logf = open(log_path, "a", encoding="utf-8", buffering=1)  # line-buffered
    except OSError:
        logf = None
    try:
        import datetime as _dt
        stamp = _dt.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
        if logf:
            logf.write("\n" + "=" * 60 + "\n")
            logf.write(f"  bracky's PoGO private server  --  session started {stamp}\n")
            logf.write("=" * 60 + "\n")
    except Exception:
        pass

    class _Tee:
        def __init__(self, *streams):
            self.streams = streams

        def write(self, t):
            for s in self.streams:
                if s:
                    try:
                        s.write(t); s.flush()
                    except Exception:
                        pass
            return len(t)

        def flush(self):
            for s in self.streams:
                if s:
                    try:
                        s.flush()
                    except Exception:
                        pass

    # sys.__stdout__ is None in the windowed exe; _Tee skips missing streams.
    out = _Screen(sys.__stdout__) if sys.__stdout__ else None
    err = _Screen(sys.__stderr__) if sys.__stderr__ else None
    ui = _Screen(ui_stream) if ui_stream else None
    sys.stdout = _Tee(out, logf, ui)
    sys.stderr = _Tee(err, logf, ui)


# Online door / website lines: still written to server-log.txt, never shown on
# the screen (console or server window).
HIDDEN_PREFIXES = ("[online]", "[tunnel]", "[site]", "!! online port",
                   "!! website logins")
_REQ_LINE = re.compile(r"^\d\d:\d\d:\d\d\s+\[([^\]]+)\]\s+[A-Z_0-9]+(?:, [A-Z_0-9]+)*\s*$")
SEEN = set()                 # trainers that made a request this session
READY = set()                # parts that said they are listening
_READY_MARKS = {"game": "PoGO private server listening", "bridge": "[bridge] http://"}
STARTED = time.time()


class _Screen:
    """Line-buffers what goes to a screen and drops the hidden lines."""

    def __init__(self, stream):
        self.stream, self.buf = stream, ""

    def write(self, t):
        self.buf += t
        while "\n" in self.buf:
            line, self.buf = self.buf.split("\n", 1)
            m = _REQ_LINE.match(line)
            if m:
                SEEN.add(m.group(1))
            for k, mark in _READY_MARKS.items():
                if mark in line:
                    READY.add(k)
            if "[bridge] restarting" in line:
                READY.discard("bridge")
            if not line.lstrip().startswith(HIDDEN_PREFIXES):
                self.stream.write(line + "\n")
        return len(t)

    def flush(self):
        try:
            self.stream.flush()
        except Exception:
            pass


def main(ui_stream=None):
    """Run everything. Blocks in server.main(). The server window
    (server_gui.py) calls this on a background thread with its own stream."""
    _setup_logging(ui_stream)
    redirect_ip = (sys.argv[1] if len(sys.argv) > 1
                   else os.environ.get("RUN_IP") or detect_ip())
    # Show the alternatives. When the phone can't reach the server, the first
    # thing to check is whether this is even the right address for the network
    # the phone is on -- so make it impossible to miss.
    others = [ip for ip in _local_ips()
              if _usable(ip) and ip != redirect_ip]
    # hand config to the imported modules via env (read at their import time)
    os.environ["REDIRECT_IP"] = redirect_ip
    os.environ.setdefault("PORT", "443")
    os.environ.setdefault("BIND", "0.0.0.0")
    os.environ.setdefault("DNS_PORT", "53")
    os.environ.setdefault("CERT_DIR", os.path.join(BASE, "certs"))
    # Serve the real 2016 game master so the client has Pokemon templates and will
    # actually request + render the wild Pokemon (asset bundles now shipped in
    # assets/). Set SERVE_GAME_MASTER=0 to fall back to the bare template set.
    os.environ.setdefault("SERVE_GAME_MASTER", "1")

    import server
    import dns_redirect
    import sso_bridge

    if not (os.path.exists(server.CERT) and os.path.exists(server.KEY)):
        print(f"!! TLS certs not found in {os.environ['CERT_DIR']}.\n"
              f"   Run gen_certs.py once, or ship the certs/ folder alongside this.")
        sys.exit(1)

    # World Manager (localhost only -- never exposed to the phone/network)
    try:
        import settings as _cfg
        admin_port = _cfg.get("server", "world_manager_port", env="ADMIN_PORT", cast=int)
    except Exception:
        admin_port = int(os.environ.get("ADMIN_PORT", "8080"))
    try:
        import admin
        admin.start(port=admin_port)
        admin_url = f"http://127.0.0.1:{admin_port}"
    except Exception as e:
        admin_url = f"(failed to start: {e})"

    print(BANNER)
    from version import SERVER_VERSION
    print(f"  Pokemon GO 0.35 server  v{SERVER_VERSION}")
    print("-" * 60)
    print(f"  Phone Wi-Fi DNS : {redirect_ip}"
          + (f"   (also: {', '.join(others)})" if others else ""))
    print(f"  World Manager   : {admin_url}")
    if _commands_on(ui_stream):
        print("  Type help for commands, stop or Ctrl-C to quit")
    print("-" * 60)
    print()

    # DNS in a supervised background thread (auto-restarts if it ever dies)
    def dns_loop():
        # main() RETURNS when the port is taken (mDNSResponder owns 5353 on a
        # Mac). Retrying that instantly spun a core at 100% -- 227k "Could not
        # bind" lines in one log -- and starved every request of the GIL. Back
        # off, up to a minute, until a bind actually holds.
        wait = 1
        while True:
            try:
                dns_redirect.main()
            except Exception as e:
                print(f"[dns] restarting after: {e}", flush=True)
            time.sleep(wait)
            wait = min(60, wait * 2)
    # DNS_PORT=0 turns the redirect off -- a public VPS serving only Windstock
    # Online has no use for it, and an open :53 on the internet invites abuse.
    if int(os.environ["DNS_PORT"]):
        threading.Thread(target=dns_loop, name="dns", daemon=True).start()

    # Plain-HTTP door for the 0.35 client's PTC login, supervised the same way.
    # 0.35 dropped the permissive cert-validation callback 0.29 had, so its
    # Mono/C# login trusts NO certificate we can serve -- not our CA and not a
    # real Let's Encrypt one (Unity 5.3.5's root store predates ISRG Root X1).
    # The 0.35 build's SSO URLs are patched to http:// and land here; the hop is
    # inside the tailnet, so it is still encrypted end to end. 0.29 is untouched
    # and keeps using HTTPS. Only /sso is served; everything else gets a 404.
    def sso_bridge_loop():
        while True:
            try:
                sso_bridge.serve(int(os.environ.get("SSO_BRIDGE_PORT", "80")),
                                 int(os.environ["PORT"]))
            except Exception as e:
                print(f"[bridge] restarting after: {e}", flush=True)
                time.sleep(1)
    # SSO_BRIDGE_PORT=0 leaves it out: a public box that players reach only
    # through Windstock Online has no use for a cleartext login door.
    if int(os.environ.get("SSO_BRIDGE_PORT", "80") or 0):
        threading.Thread(target=sso_bridge_loop, daemon=True).start()

    # The online door: players reach it by IP from the launchers' "Windstock
    # Online" mode -- TLS only, no DNS, no certificate to install.
    try:
        import settings as _cfg
        online_port = _cfg.get("server", "online_port", env="ONLINE_PORT", cast=int)
    except Exception:
        online_port = int(os.environ.get("ONLINE_PORT", "8888"))
    if online_port:
        try:
            import online
            # ONLINE_BIND lets a public box keep the game's own ports on
            # loopback (BIND=127.0.0.1) and expose only this one.
            online.start(online_port, os.environ.get("ONLINE_BIND") or os.environ["BIND"])
        except OSError as e:
            print(f"!! online port {online_port} unavailable: {e}")

    # Logins on the Windstock website (the public server): its trainers' stats
    # go to the website's leaderboard from here. Off unless SITE_ACCOUNTS_URL
    # and SITE_GAME_KEY are set.
    try:
        import siteaccounts
        import world
        if siteaccounts.start_reporter(world.SAVES_DIR):
            print("[site] logins checked by the Windstock website; stats go to its leaderboard"
                  if siteaccounts.logins() else
                  "[site] every trainer's stats go to the Windstock website leaderboard")
    except Exception as e:
        print(f"!! website logins unavailable: {e}")

    # Open the map data now, not inside the first player's map refresh. An old
    # osm_forts.json / osm_biomes.json is converted into a SQLite world pack
    # first (one-off, a minute or two, RAM freed afterwards); until it finishes
    # the JSON path keeps serving.
    def warm_map():
        t0 = time.time()
        try:
            try:
                import worldbuild
                worldbuild.migrate_legacy()
            except Exception as e:
                print(f"  [map] legacy conversion skipped: {e}", flush=True)
            import pois
            import biomes
            import settings as _s
            if _s.get("pokestops", "use_osm", cast=bool):    # else never loaded at all
                pois.forts_by_cell()
            biomes._load_terrain()
            biomes._load_cells()
            if os.path.exists(pois.POIS_FILE):   # only the JSON path holds big objects
                pois._freeze()      # keep the GC off these ~1M never-changing objects
            print(f"  [map] forts and biomes loaded in {time.time() - t0:.1f} s", flush=True)
        except Exception as e:
            print(f"  [map] preload failed (loads on first map request instead): {e}",
                  flush=True)
    threading.Thread(target=warm_map, daemon=True).start()

    # systemd's stop/restart is SIGTERM, which by default ends Python without
    # running atexit -- and world.flush_saves() (batched saves) is registered
    # there. Turn it into a normal exit.
    try:
        import signal

        def _term(*_):
            raise SystemExit(0)
        signal.signal(signal.SIGTERM, _term)
    except (ImportError, ValueError):
        pass

    if _commands_on(ui_stream):
        threading.Thread(target=_command_loop, args=(redirect_ip, others, admin_port),
                         daemon=True).start()

    # HTTPS server on the main thread (blocks until Ctrl-C)
    try:
        server.main()
    except KeyboardInterrupt:
        print("\nshutting down.")


# ---- terminal commands ---------------------------------------------------------
COMMANDS = [
    ("help", "list the commands"),
    ("status", "game server, login bridge, DNS and World Manager state"),
    ("ip", "the address to set as the phone's DNS"),
    ("uptime", "how long the server has been running"),
    ("players", "trainers seen since the server started"),
    ("accounts", "every trainer account saved on this server"),
    ("clear", "clear the terminal"),
    ("manager", "open the World Manager"),
    ("data", "open the data folder"),
    ("log", "open the log file"),
    ("stop", "save and stop the server"),
]
# Trainer commands. <trainer> may be "me" = whoever played last.
TRAINER_COMMANDS = [
    ("trainer <trainer>", "level, XP, stardust, coins, Pokemon, km walked"),
    ("give <trainer> <item> [n]", "give items (see: items)"),
    ("items", "the item names give understands"),
    ("xp <trainer> <n>", "add XP"),
    ("level <trainer> <n>", "set the level"),
    ("stardust <trainer> <n>", "add stardust"),
    ("coins <trainer> <n>", "add PokeCoins (negative takes them)"),
    ("candy <trainer> <pokemon> [n]", "add candy for that Pokemon's family"),
    ("egg <trainer> <2|5|10> [n]", "put eggs in the egg bag"),
    ("walk <trainer> <km>", "count km as walked (hatches eggs)"),
    ("password <trainer> <new>", "reset a password"),
    ("events", "the event running now and what's coming"),
    ("save", "write every save to disk now"),
    ("tail [n]", "the last n lines of the full log (default 20)"),
]


def _commands_on(ui_stream):
    """Only in a real terminal: not the server window, not systemd on the VPS."""
    try:
        return ui_stream is None and sys.stdin is not None and sys.stdin.isatty()
    except Exception:
        return False


def _port_up(port):
    try:
        with socket.create_connection(("127.0.0.1", int(port)), timeout=0.4):
            return True
    except (OSError, ValueError):
        return False


def _open(target):
    import subprocess
    if target.startswith("http"):
        import webbrowser
        webbrowser.open(target)
    elif sys.platform.startswith("win"):
        os.startfile(target)                    # noqa: S606
    else:
        subprocess.Popen(["open" if sys.platform == "darwin" else "xdg-open", target])


def run_command(line, ip, others, admin_port):
    """One command -> the lines to show."""
    cmd, *args = line.split()
    cmd = cmd.lower().lstrip("/")
    import datadir
    if cmd in ("help", "?", "commands"):
        return ([f"  {n:<10} {w}" for n, w in COMMANDS] + ["", "  Trainers (\"me\" = whoever played last):"]
                + [f"  {n:<30} {w}" for n, w in TRAINER_COMMANDS])
    out = _trainer_command(cmd, args, admin_port)
    if out is not None:
        return out
    if cmd == "status":
        dns = int(os.environ.get("DNS_PORT", "0") or 0)
        bridge = int(os.environ.get("SSO_BRIDGE_PORT", "80") or 0)
        rows = [("Game server", "game" in READY),
                ("Login bridge", "bridge" in READY if bridge else None),
                ("DNS redirect", any(t.is_alive() for t in threading.enumerate()
                                     if t.name == "dns") if dns else None),
                ("World Manager", _port_up(admin_port))]
        return [f"  {n:<14} {'off' if ok is None else 'up' if ok else 'down'}"
                for n, ok in rows]
    if cmd == "ip":
        return [f"  Phone DNS: {ip}"] + ([f"  Also reachable at: {', '.join(others)}"]
                                         if others else [])
    if cmd == "uptime":
        up = int(time.time() - STARTED)
        h, m = divmod(up // 60, 60)
        return [f"  Up {h}h {m:02d}m {up % 60:02d}s"]
    if cmd in ("players", "online", "who"):
        seen = sorted(SEEN)
        return [f"  {len(seen)} trainer(s) seen this session"
                + (": " + ", ".join(seen) if seen else "")]
    if cmd == "accounts":
        import world
        names = sorted(world.account_names())
        return [f"  {len(names)} account(s)" + (": " + ", ".join(names) if names else "")]
    if cmd in ("clear", "cls"):
        return ["\033[2J\033[H"]
    if cmd in ("manager", "wm"):
        _open(f"http://127.0.0.1:{admin_port}")
        return ["  Opening the World Manager"]
    if cmd == "data":
        _open(datadir.ensure())
        return ["  Opening the data folder"]
    if cmd == "log":
        _open(os.path.join(datadir.ensure(), "server-log.txt"))
        return ["  Opening the log file"]
    if cmd in ("stop", "quit", "exit"):
        import _thread
        _thread.interrupt_main()                # same path as Ctrl-C: saves flush
        return ["  Stopping..."]
    return [f"  Unknown command '{cmd}'. Type help for the list."]


def _admin_post(admin_port, path, body):
    """The World Manager's own API, so every check it makes still applies."""
    import json
    import urllib.request
    req = urllib.request.Request(f"http://127.0.0.1:{admin_port}{path}",
                                 data=json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=10) as r:
        d = json.loads(r.read() or b"{}")
    return [("  " if d.get("ok", True) else "  !! ") + str(d.get("message", d))]


def _who(name):
    return "" if name.lower() in ("me", "-") else name


def _num(v, cast=int):
    try:
        return cast(v)
    except (TypeError, ValueError):
        raise _Usage


class _Usage(Exception):
    pass


def _find_item(words):
    import admin
    want = "".join(words).lower().replace("\u00e9", "e").replace("-", "")
    want = want[:-1] if want.endswith("s") and len(want) > 4 else want
    for iid, name in admin.GIVEABLE:
        key = name.lower().replace(" ", "")
        if want in (key, str(iid)) or (len(want) >= 4 and key.startswith(want)):
            return iid, name
    return None, None


def _find_mon(word):
    import admin
    if word.isdigit():
        return int(word)
    w = word.lower().replace("\u00e9", "e")
    for i, n in enumerate(admin.DEX):
        if n and n.lower() == w:
            return i
    for i, n in enumerate(admin.DEX):
        if n and len(w) >= 3 and n.lower().startswith(w):
            return i
    return 0


def _trainer_command(cmd, args, admin_port):
    """Lines for a trainer command, or None if cmd isn't one."""
    usage = {n.split()[0]: n for n, _ in TRAINER_COMMANDS}
    if cmd not in usage:
        return None
    try:
        if cmd == "items":
            import admin
            return ["  " + ", ".join(n for _, n in admin.GIVEABLE)]
        if cmd == "events":
            import events
            sm = events.summary()
            cur = sm.get("current")
            out = [f"  Now: {cur['name']}" + (f" ({', '.join(cur['bonuses'])})"
                                              if cur.get("bonuses") else "")
                   if cur else "  Now: no event"]
            for u in sm.get("upcoming", [])[:6]:
                when = u.get("from") or u.get("start") or ("weekly" if u.get("weekly") else "")
                out.append(f"  Next: {u['name']}" + (f" -- {when}" if when else "")
                           + (f" ({', '.join(u['bonuses'])})" if u.get("bonuses") else ""))
            return out
        if cmd == "save":
            import world
            world.flush_saves()
            return ["  Saved"]
        if cmd == "tail":
            import datadir
            n = max(1, min(500, _num(args[0]) if args else 20))
            with open(os.path.join(datadir.ensure(), "server-log.txt"),
                      encoding="utf-8", errors="replace") as f:
                return ["  " + ln.rstrip("\n") for ln in f.readlines()[-n:]]
        if not args:
            raise _Usage
        who = _who(args[0])
        rest = args[1:]
        if cmd == "trainer":
            import world
            import contextlib
            ctx = world.acting_as(who) if who else contextlib.nullcontext()
            with ctx:
                p = world.current()
                return [f"  {p.username}: level {p.LEVEL}, {p.XP} XP, {p.STARDUST} stardust,"
                        f" {p.COINS} coins",
                        f"  {len(p.CAUGHT)} Pokemon, {len(world.eggs())} eggs,"
                        f" {world.bag_count()} items, {world.km_walked():.1f} km walked"]
        if cmd == "password":
            if len(rest) != 1:
                raise _Usage
            return _admin_post(admin_port, "/api/setpw", {"player": who, "password": rest[0]})
        if cmd == "coins":
            import world
            import contextlib
            if len(rest) != 1:
                raise _Usage
            ctx = world.acting_as(who) if who else contextlib.nullcontext()
            with ctx:
                total = world.add_coins(_num(rest[0]))
                return [f"  {world.current().username} has {total} coins now"]
        body = {"player": who}
        if cmd == "give":
            if not rest:
                raise _Usage
            count = 1
            if len(rest) > 1 and rest[-1].isdigit():
                count = int(rest.pop())
            iid, _ = _find_item(rest)
            if not iid:
                return [f"  !! Unknown item '{' '.join(rest)}'. Type items for the list."]
            body.update(kind="item", item_id=iid, count=count)
        elif cmd in ("xp", "stardust"):
            if len(rest) != 1:
                raise _Usage
            body.update(kind=cmd, count=_num(rest[0]))
        elif cmd == "level":
            if len(rest) != 1:
                raise _Usage
            body.update(kind="level", level=_num(rest[0]))
        elif cmd == "candy":
            if not rest:
                raise _Usage
            pid = _find_mon(rest[0])
            if not pid:
                return [f"  !! Unknown Pokemon '{rest[0]}'"]
            body.update(kind="candy", pokemon_id=pid,
                        count=_num(rest[1]) if len(rest) > 1 else 1)
        elif cmd == "egg":
            if not rest:
                raise _Usage
            body.update(kind="egg", km=_num(rest[0], float),
                        count=_num(rest[1]) if len(rest) > 1 else 1)
        elif cmd == "walk":
            if len(rest) != 1:
                raise _Usage
            body.update(kind="walk", km=_num(rest[0], float))
        return _admin_post(admin_port, "/api/give", body)
    except _Usage:
        return [f"  Usage: {usage[cmd]}"]
    except KeyError as e:
        return [f"  !! No trainer called {e.args[0]!r}. Type accounts for the list."]


def _command_loop(ip, others, admin_port):
    screen = sys.__stdout__
    while True:
        try:
            line = sys.stdin.readline()
        except Exception:
            return
        if not line:                            # stdin closed
            return
        if not line.strip():
            continue
        try:
            out = run_command(line.strip(), ip, others, admin_port)
        except Exception as e:
            out = [f"  {line.split()[0]} failed: {type(e).__name__}: {e}"]
        screen.write("\n".join(out) + "\n")
        screen.flush()


if __name__ == "__main__":
    main()
