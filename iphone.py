"""The iPhone tells the guard when a chosen app opens or closes (an iPhone Shortcuts automation sends one
web request over your Wi-Fi). Only "open" or "closed" arrives; nothing else.

  open:   http://nailguard.local:8765/phone?state=open
  closed: http://nailguard.local:8765/phone?state=closed

The two shortcuts are the same for everyone (no Mac name, no key), so one iCloud link per shortcut serves every
user: scan the QR code, tap Add Shortcut. The guard makes this Mac answer to nailguard.local on the home network.
Only requests from the home network count; the worst a stranger on your Wi-Fi can do is fake "app open", and the
phone sound still needs your hands off the Mac.

Set up the iPhone: .venv/bin/python iphone.py setup     Make the shortcut files: .venv/bin/python iphone.py export
"""
import ipaddress
import json
import os
import plistlib
import re
import secrets
import socket
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

HERE = Path(__file__).resolve().parent
LINKS_FILE = HERE / "shortcut_links.json"  # the two iCloud links; public, the same for everyone
# Your settings, counts and keys: here, or where the packed app says (~/Library/Application Support/Mitto).
DATA = Path(os.environ.get("NAILGUARD_HOME") or HERE)
HOME_FILE = DATA / "home_networks.json"    # routers you connected your iPhone behind, hashed
KEY_FILE = DATA / "ble_key"                # the Bluetooth key, private to this Mac (see ble_key)
NAME = "nailguard"
PORT = 8765
STALE = 20 * 60  # an "open" with no "closed" counts for 20 min at most (a missed close never beeps forever)


def home_network(client):
    """True for an address on this Mac or a home network (private, link-local); False for the internet."""
    try:
        a = ipaddress.ip_address(client)
    except ValueError:
        return False
    return a.is_private or a.is_loopback or a.is_link_local


def ble_key(path=None):
    """The key the Mitto iPhone app adds to every Bluetooth message; the receiver drops any message without
    it (audit 12-13: any device in range could write "open" or "closed"). Made once. The app learns it from the
    answer to a message it sent over the home Wi-Fi, so a device that was never on your home network has no key."""
    path = path or KEY_FILE
    try:
        key = path.read_text().strip()
        if len(key) >= 32:
            return key
        path.unlink()  # emptied or cut short (a full disk, a hand edit): an empty key would sign for anyone
    except FileNotFoundError:
        pass
    key = secrets.token_hex(16)
    with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as f:  # private from its first byte
        f.write(key + "\n")
    return key


def from_a_web_page(headers):
    """True for a request a web page made, not the iPhone app, the shortcut or this Mac's Bluetooth helper
    (audit 12-23). Any page open in a browser on this Mac can reach 127.0.0.1:8765, which the link trusts most:
    it could fake "locked" (the phone sound stops) or "open" (it starts). A site whose name is re-pointed at this
    Mac could also read the key in the answer. Browsers mark such requests (Origin, Referer, Sec-Fetch-*), and a
    re-pointed site sends its own name as Host; ours send a number, localhost or a .local name.
    shortcut: Safari before 16.4 (2023) sends no Sec-Fetch-*, so a page there that also hides its Referer still gets
    through to "open"/"locked" (never to the key: Host stops that). Upgrade: a key on every request."""
    if any(headers.get(h) for h in ("Origin", "Referer", "Sec-Fetch-Site", "Sec-Fetch-Mode", "Sec-Fetch-Dest")):
        return True
    host = (headers.get("Host") or "").strip().lower()
    if not host:
        return False  # browsers always send Host
    name = host[1:host.index("]")] if host.startswith("[") and "]" in host else host.rsplit(":", 1)[0]
    try:
        ipaddress.ip_address(name)
        return False
    except ValueError:
        return not (name == "localhost" or name.endswith(".local"))


def answer(code, client, key, sounded=False):
    """The reply body. A home-network sender that was let in gets the Bluetooth key (the iPhone app keeps it;
    a plain shortcut ignores it), and "sounded" when the phone sound played since the last "closed": the iPhone
    app then redraws its widget itself (Tell.swift), as iCloud's push to it is held back. This Mac's own helpers need none."""
    if code != 200:
        return b"no\n"
    return b"ok\n" if client == "127.0.0.1" else f"ok {key}{' sounded' if sounded else ''}\n".encode()


FRONT_FOR = 2 * 3600  # an app in front with no app message for 2 h is not trusted at unlock (a lost "closed")
LOCK_FRESH = 60  # seconds a Bluetooth "locked" counts without a repeat (the receiver repeats every 20 s)


class PhoneLink:
    """What the iPhone said. `open_now` is True while more apps were opened than closed.

    A count, not the last message: on a switch (Instagram to TikTok) iOS may send "TikTok open" before
    "Instagram closed", and the last message would then say closed with TikTok open. The count never goes
    below 0 and never above 2 (one app in front, plus one during a switch), so a repeated "open" cannot keep
    it open for long. The app name is ignored and never logged: a line per app would be a diary.
    """

    def __init__(self, clock=time.time):
        self.clock = clock
        self.count, self.since, self.refused = 0, 0.0, 0.0
        self.first_open = "?"
        self.front = 0  # the same count, but only iOS ends it ("closed"): Mac use and resets end the sound, not the app
        self.unlocked_at = None  # last time Bluetooth said the iPhone is unlocked and in use
        self.locked_at = None  # last time Bluetooth said the iPhone screen is off; None = unlocked or never heard
        self.away = False  # True on a network where you never connected your iPhone: take nothing
        self.allowed, self.allowed_since = 0, 0.0  # "Strict with allowed apps": an allowed app in front (same count rules)
        self.lock = threading.Lock()
        self.sounded = False  # the phone sound played since the last "closed" (set by the guard, told in the answer)

    def handle(self, query, client="127.0.0.1"):
        """Applies one request's query string. Returns the HTTP status to answer with.
        A `key` from shortcuts made before 2026-12-10 is ignored."""
        q = {k: v[0] for k, v in parse_qs(query).items()}
        if self.away and client != "127.0.0.1":  # away, only this Mac's own Bluetooth helper counts
            return 403
        if not home_network(client):
            if self.clock() - self.refused >= 60:  # one line a minute at most
                self.refused = self.clock()
                print(f"iPhone link: refused a request from outside the home network {time.strftime('%H:%M:%S')}.",
                      flush=True)
            return 403
        state = q.get("state", "")
        if state in ("locked", "unlocked"):
            if client != "127.0.0.1":  # only this Mac's Bluetooth receiver: nobody on the Wi-Fi can silence the sound
                return 403
            with self.lock:
                was = self._locked()
                # iOS sends no new "open" when you unlock back into the app that was in front
                if (state == "unlocked" and self.locked_at is not None and self.front
                        and self.clock() - self.since < FRONT_FOR):
                    self.count, self.since, self.first_open = 1, self.clock(), time.strftime('%H:%M:%S')
                self.locked_at = self.clock() if state == "locked" else None
                self.unlocked_at = self.clock() if state == "unlocked" else None
                if state == "locked":
                    self.count = 0
            if state == "locked" and not was:
                print(f"iPhone: locked {time.strftime('%H:%M:%S')}. Via ble.", flush=True)
            return 200
        if state in ("allowed_open", "allowed_closed"):  # the allowed-apps automation (Maps, Calendar...)
            with self.lock:
                self.allowed = min(2, self.allowed + 1) if state == "allowed_open" else max(0, self.allowed - 1)
                self.allowed_since = self.clock()
            print(f"iPhone: allowed app {state.removeprefix('allowed_')} {time.strftime('%H:%M:%S')}.", flush=True)
            return 200
        if state not in ("open", "closed"):
            return 400
        with self.lock:
            if state == "open" and self._locked():
                return 200  # a late "open" (a slow automation) while the screen is off
            if state == "open" and not self.count:
                self.first_open = time.strftime('%H:%M:%S')
            self.count = min(2, self.count + 1) if state == "open" else max(0, self.count - 1)
            self.front = min(2, self.front + 1) if state == "open" else max(0, self.front - 1)
            self.since = self.clock()
        via = q.get("source") if q.get("source") in ("ble",) else "wifi"  # which path, never which app
        print(f"iPhone: app {state} {time.strftime('%H:%M:%S')}. Via {via}.", flush=True)
        return 200

    def open_now(self):
        with self.lock:
            if self.count and self.clock() - self.since >= STALE:
                self.count = 0
            return self.count > 0

    def using(self, mode="apps"):
        """Is the phone in use, by the chosen rule: "apps" = a chosen app open (the shortcut); "unlocked" = any
        unlocked screen (Bluetooth only; heard in the last minute, the receiver repeats every 20 s);
        "strict" = any unlocked screen unless an allowed app is in front."""
        if mode in ("unlocked", "strict"):
            with self.lock:
                if self.allowed and self.clock() - self.allowed_since >= STALE:
                    self.allowed = 0
                unlocked = self.unlocked_at is not None and self.clock() - self.unlocked_at < LOCK_FRESH
                return unlocked and not (mode == "strict" and self.allowed)
        return self.open_now()

    def _locked(self):
        return self.locked_at is not None and self.clock() - self.locked_at < LOCK_FRESH

    def opened_at(self):
        """The time the current open began (for the log line of a phone sound)."""
        return self.first_open

    def reset(self, older_than=0):
        """Forget what the iPhone said. The camera coming back passes older_than=300: an open from before a sleep
        is a leftover (its "closed" was lost), but one sent in the last 5 min is you on the phone right now."""
        with self.lock:
            if self.clock() - self.since >= older_than:
                self.count = 0

    def serve(self, port=PORT):
        """Starts listening in the background. Returns the server (shutdown() stops it)."""
        link, key = self, ble_key()

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                url = urlparse(self.path)
                if from_a_web_page(self.headers):
                    code = 403
                else:
                    code = link.handle(url.query, self.client_address[0]) if url.path == "/phone" else 404
                sounded = code == 200 and parse_qs(url.query).get("state") == ["closed"] and link.sounded
                if sounded:
                    link.sounded = False
                body = answer(code, self.client_address[0], key, sounded)
                self.send_response(code)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)  # answer at once: a slow answer stalls the iPhone automation

            def log_message(self, *args):
                pass

        Handler.timeout = 5  # a connection that sends nothing is dropped, never held
        server = ThreadingHTTPServer(("0.0.0.0", port), Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        return server


def router_id(mac):
    """A router's hardware address, hashed: enough to know "home" again, useless to anyone reading the file."""
    import hashlib
    return hashlib.sha256(("nailguard:" + mac.lower()).encode()).hexdigest()[:16]


def _out(cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=5).stdout.strip()
    except (OSError, subprocess.TimeoutExpired) as e:
        print(f"iPhone link: could not run {cmd[0]}: {e}", flush=True)  # the link then reads as "off", with this reason
        return ""


def network_id(summary, packet):
    """Which network this is, without location permission (macOS hides the Wi-Fi name and the router's
    hardware address without it; measured 2026-12-10: `arp` reads nothing, SSID and BSSID are <redacted>).
    First choice: the router's IPv6 address, which most home routers derive from their hardware address.
    Else: the router's DHCP answer (its address, mask, domain, lease, DNS). Limit: two routers of one model
    with factory settings give the same answer here. None when there is no router."""
    m = re.search(r"RouterAdvertisement : from (fe80::[0-9a-f:]+)", summary)
    if m:
        return router_id("ra:" + m.group(1))
    keys = ("server_identifier", "router", "subnet_mask", "domain_name", "lease_time", "domain_name_server")
    got = [re.search(rf"^{k} \([^)]*\): (.+)$", packet, re.M) for k in keys]
    if not got[0]:
        return None
    return router_id("dhcp:" + "|".join(g.group(1).strip() if g else "" for g in got))


def networks():
    """(this Mac's address, its network's id) for each Wi-Fi or cable connection; a VPN is skipped."""
    found = []
    for iface in _out(["ifconfig", "-l"]).split():
        if not iface.startswith("en"):
            continue
        ip = _out(["ipconfig", "getifaddr", iface])
        if ip:
            found.append((ip, network_id(_out(["ipconfig", "getsummary", iface]),
                                         _out(["ipconfig", "getpacket", iface]))))
    return found


def home_ip(nets, homes):
    """This Mac's address on a home network, or None (café, office, no network)."""
    return next((ip for ip, rid in nets if rid and rid in homes), None)


def load_homes(path=None):
    try:
        return set(json.loads((path or HOME_FILE).read_text()))
    except (OSError, ValueError):
        return set()


def remember_home():
    """Marks the network this Mac is on now as home (setup does this). Returns False with no router found."""
    ids = {rid for _, rid in networks() if rid}
    if not ids:
        return False
    HOME_FILE.write_text(json.dumps(sorted(load_homes() | ids)))
    HOME_FILE.chmod(0o600)
    return True


def announce_command(ip):
    return ["dns-sd", "-P", "Mitto", "_nailguard._tcp", "local", str(PORT), f"{NAME}.local", ip]


def stale_announcers(ps_text):
    """Process ids of our announcer left by a guard that was killed (ps -axo pid,command)."""
    head = " ".join(announce_command("")[:7])
    pids = []
    for line in ps_text.splitlines():
        pid, _, cmd = line.strip().partition(" ")
        if pid.isdigit() and cmd.startswith(head):
            pids.append(int(pid))
    return pids


class Announce:
    """On a home network: makes this Mac answer to nailguard.local (macOS's own dns-sd) and lets the link take
    requests. Anywhere else: no announcement, and the link refuses everything. Checked every 30 s, so a move
    from home to a café (or a new address) is followed. Stopped with the guard."""

    def __init__(self, link):
        self.link, self.proc, self.ip, self.first = link, None, None, True
        self.stopped = threading.Event()

    def check(self):
        ip = home_ip(networks(), load_homes())
        alive = self.proc is not None and self.proc.poll() is None
        if ip == self.ip and (ip is None or alive) and not self.first:
            return
        self.stop_proc()
        self.link.away = ip is None
        if ip:
            self.proc = subprocess.Popen(announce_command(ip), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if ip != self.ip or self.first:
            print(f"iPhone link: on, this Mac answers to {NAME}.local." if ip else
                  "iPhone link: off, this is not a network where you connected your iPhone.", flush=True)
        self.ip, self.first = ip, False

    def stop_proc(self):
        if self.proc and self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=5)
            except subprocess.TimeoutExpired:  # an error here would end the 30 s loop for good
                self.proc.kill()
                self.proc.wait()
        self.proc = None

    def start(self):
        import os
        import signal
        for pid in stale_announcers(_out(["ps", "-axo", "pid,command"])):
            try:
                os.kill(pid, signal.SIGTERM)  # two announcers of one name make macOS rename the second
            except OSError as e:
                print(f"iPhone link: could not stop the leftover announcer {pid}: {e}", flush=True)

        def loop():
            while not self.stopped.is_set():
                self.check()
                self.stopped.wait(30)
            self.stop_proc()
        threading.Thread(target=loop, daemon=True).start()
        import atexit
        atexit.register(self.stop)
        return self

    def stop(self):
        self.stopped.set()
        self.stop_proc()


NAMES = {"open": "Mitto phone on", "closed": "Mitto phone off",
         "allowed_open": "Mitto allowed on", "allowed_closed": "Mitto allowed off"}
NEEDED = ("open", "closed")  # the allowed pair only matters for Strict, so setup works without its links
SETUP_MINUTES = 15
# No app is ticked for you (Or, 12-15): the shared shortcuts come empty and you choose apps on the iPhone, or the
# Mac app makes a pair with the apps you ticked there (`iphone.py make`).
# The App trigger as Shortcuts stores it (WorkflowKit: WFAppInFocusTrigger, WFSelectedApps, WFAppState; trigger
# dicts as in ~/Library/Shortcuts/Shortcuts.sqlite ZUNIFIEDTRIGGER). A fixed id per shortcut, so a second import
# replaces the automation instead of adding one.
TRIGGER_IDS = {"open": "6E61696C-4775-6172-642D-4F50454E0001", "closed": "6E61696C-4775-6172-642D-434C4F530002",
               "allowed_open": "6E61696C-4775-6172-642D-414C4F500003",
               "allowed_closed": "6E61696C-4775-6172-642D-414C434C0004"}
HEARD = re.compile(r"^iPhone: (?:app (open|closed)|allowed app (open|closed)) (\d\d:\d\d:\d\d)\.( Via \w+\.)?$")


def shortcut(state, apps=()):
    """The unsigned shortcut file: identical on every Mac. apps = (bundle id, name) pairs to tick."""
    url = f"http://{NAME}.local:{PORT}/phone?state={state}"
    action = {"WFWorkflowActionIdentifier": "is.workflow.actions.downloadurl",
              "WFWorkflowActionParameters": {"WFURL": url, "WFHTTPMethod": "GET", "ShowHeaders": False}}
    return plistlib.dumps({
        "WFWorkflowActions": [action], "WFWorkflowClientVersion": "2607.0.2",
        "WFWorkflowIcon": {"WFWorkflowIconGlyphNumber": 59511, "WFWorkflowIconStartColor": 4282601983},
        "WFWorkflowImportQuestions": [], "WFWorkflowInputContentItemClasses": [],
        "WFWorkflowMinimumClientVersion": 900, "WFWorkflowMinimumClientVersionString": "900",
        "WFWorkflowOutputContentItemClasses": [], "WFWorkflowTypes": [], "WFQuickActionSurfaces": [],
        "WFWorkflowHasOutputFallback": False, "WFWorkflowHasShortcutInputVariables": False,
        "WFWorkflowTriggers": [{
            "WFTriggerIdentifier": "WFAppInFocusTrigger", "WFTriggerUUID": TRIGGER_IDS[state],
            "WFTriggerMinimumClientVersion": "5114",
            "WFTriggerSerializedParameters": {
                "WFAppState": "opened" if state.endswith("open") else "closed",
                "WFSelectedApps": [{"BundleIdentifier": b, "Name": n} for b, n in apps]}}],
    }, fmt=plistlib.FMT_BINARY)


def sign(raw):
    """Signs a shortcut with macOS's own tool, so Shortcuts accepts it (about 5 s)."""
    with tempfile.TemporaryDirectory(dir=DATA) as d:  # the shortcuts tool cannot always see the system temp folder
        src, out = Path(d, "in.shortcut"), Path(d, "out.shortcut")
        src.write_bytes(raw)
        for attempt in range(3):  # Apple's signing service fails now and then when asked several times in a row
            r = subprocess.run(["shortcuts", "sign", "--mode", "anyone", "-i", str(src), "-o", str(out)],
                               capture_output=True, text=True, timeout=60)
            if r.returncode == 0:
                return out.read_bytes()
            time.sleep(5)
        raise SystemExit(f"Signing failed 3 times: {r.stderr.strip() or r.stdout.strip()}")


def export(folder=HERE / "shortcuts"):
    """Once per release, by the maker: writes the four signed files. Add each in Shortcuts, then
    Share > Copy iCloud Link, and put the links in shortcut_links.json."""
    folder.mkdir(exist_ok=True)
    for state, name in NAMES.items():
        (folder / f"{name}.shortcut").write_bytes(sign(shortcut(state)))
    print(f"Wrote the {len(NAMES)} shortcuts to {folder}.")


def load_links(path=LINKS_FILE):
    try:
        links = json.loads(path.read_text())
        assert all(str(links[s]).startswith("https://www.icloud.com/shortcuts/") for s in NEEDED)
        return {s: links[s] for s in NAMES if str(links.get(s, "")).startswith("https://www.icloud.com/shortcuts/")}
    except (OSError, ValueError, KeyError, AssertionError):
        raise SystemExit(f"No iCloud links for the shortcuts in {path.name} yet: run `iphone.py export`, add each "
                         "file in Shortcuts, Share > Copy iCloud Link, and save both links there.")


def qr_png(text):
    return subprocess.run(["swift", str(HERE / "hotkey" / "qr.swift"), text],
                          capture_output=True, check=True, timeout=120).stdout


class Setup:
    """The Mac page: one QR code per shortcut (its iCloud link, so the iPhone opens Shortcuts straight to
    Add Shortcut), the steps, and what the Mac has heard since setup started. Only this Mac sees the page."""

    def __init__(self, links, log, qr=lambda text: b""):
        self.links, self.log = links, log
        self.token = secrets.token_urlsafe(16)
        self.start = log.stat().st_size if log and log.exists() else 0
        self.qr = {state: qr(link) for state, link in links.items()}

    def heard(self):
        """Last "open" and "closed" times in the guard's log since setup started."""
        got = {"open": None, "closed": None, "allowed_open": None, "allowed_closed": None}
        if self.log and self.log.exists():
            with self.log.open("rb") as f:
                f.seek(self.start)
                for line in f.read().decode("utf-8", "replace").splitlines():
                    m = HEARD.match(line)
                    if m:
                        got[m.group(1) or "allowed_" + m.group(2)] = m.group(3)
        return got

    def page(self):
        t = self.token
        return f"""<!DOCTYPE html><html><head><title>Mitto: connect your iPhone</title>
<style>
body {{ font: 15px/1.45 -apple-system, sans-serif; max-width: 44em; margin: 3em auto; padding: 0 1.5em; color: #1d1d1f; }}
h1 {{ font-size: 1.6em; margin-bottom: .2em; }} .sub {{ color: #6e6e73; margin-top: 0; }}
.codes {{ display: flex; gap: 2em; margin: 2em 0; }} .code {{ text-align: center; }}
.code img {{ width: 200px; height: 200px; background: #fff; padding: 16px; border-radius: 14px; border: 1px solid #ddd; }}
.code b {{ display: block; margin-top: .6em; }}
ol li {{ margin: .4em 0; }}
.s {{ margin: 1.5em 0; padding: 1em; border-radius: 12px; background: #f2f2f7; }} .ok {{ background: #d8f5dd; }}
@media (prefers-color-scheme: dark) {{ body {{ background: #1c1c1e; color: #f5f5f7; }} .s {{ background: #2c2c2e; }}
  .ok {{ background: #1f3d25; }} .sub {{ color: #98989d; }} }}
</style></head><body>
<h1>Connect your iPhone</h1>
<p class="sub">Your iPhone must be on the same Wi-Fi as this Mac.</p>
<div class="codes">
<div class="code"><img src="/{t}/qr-open.png" alt="QR code 1"><b>1</b></div>
<div class="code"><img src="/{t}/qr-closed.png" alt="QR code 2"><b>2</b></div>
</div>
<ol>
<li>Point your iPhone camera at code 1 and tap the yellow link. Shortcuts opens.</li>
<li>Turn on the automation switch, then tap <b>Add Shortcut</b>.</li>
<li>Do the same with code 2.</li>
<li>Choose the apps that should beep, in both: Shortcuts › Automation, the "phone on" one, then "phone off".</li>
<li>Open an app like Instagram. If your iPhone asks to connect, tap <b>Allow</b>.</li>
</ol>{self.allowed_codes()}
<div id="s" class="s">Waiting for your iPhone…</div>
<script>
setInterval(async () => {{
  const h = await (await fetch("/{t}/status")).json();
  if (!h.open && !h.closed) return;
  document.getElementById("s").textContent = "Connected. Your Mac heard your iPhone: app opened " + (h.open || "–")
    + ", app closed " + (h.closed || "–") + ".";
  document.getElementById("s").className = "s ok";
}}, 2000);
</script></body></html>"""

    def allowed_codes(self):
        """Codes 3 and 4, for Strict mode, once their links exist."""
        if "allowed_open" not in self.qr:
            return ""
        t = self.token
        return f"""<h2>For Strict mode</h2>
<p class="sub">Strict beeps on any unlocked screen, except apps you allow, like Maps.</p>
<div class="codes">
<div class="code"><img src="/{t}/qr-allowed_open.png" alt="QR code 3"><b>3</b></div>
<div class="code"><img src="/{t}/qr-allowed_closed.png" alt="QR code 4"><b>4</b></div>
</div>
<p>Add codes 3 and 4 the same way, then choose your allowed apps in both: Shortcuts › Automation, the "allowed on" one, then "allowed off".</p>"""

    def route(self, path):
        """(status, content type, body) for a GET path."""
        token, _, what = path.strip("/").partition("/")
        if not secrets.compare_digest(token, self.token) or "/" in what:
            return 404, "text/plain", b"no\n"
        if what == "":
            return 200, "text/html; charset=utf-8", self.page().encode()
        if what == "status":
            return 200, "application/json", json.dumps(self.heard()).encode()
        state = what.removeprefix("qr-").removesuffix(".png") if what.startswith("qr-") else None
        if state in self.qr:
            return 200, "image/png", self.qr[state]
        return 404, "text/plain", b"no\n"


def guard_listening():
    try:
        with socket.create_connection(("127.0.0.1", PORT), timeout=1):
            return True
    except OSError:
        return False


def setup():
    """Shows the two QR codes on this Mac for 15 minutes and says when the iPhone is heard."""
    links = load_links()
    if not remember_home():
        raise SystemExit("This Mac is not on a Wi-Fi or cable network with a router. Join your home Wi-Fi, "
                         "then run this again.")
    if not guard_listening():
        raise SystemExit("The guard is not running, so nothing would hear your iPhone. Start it first "
                         "(README, 'Starts at login'), then run this again.")
    if (DATA / "paused").exists():
        print("The guard is paused: it hears your iPhone but stays quiet until you resume it (Control-Option-Command-N).")
    st = Setup(links, Path.home() / "Library/Logs/nail-guard.log", qr=qr_png)

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            code, kind, body = st.route(urlparse(self.path).path)
            self.send_response(code)
            self.send_header("Content-Type", kind)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)  # this Mac only: the iPhone never loads a page of ours
    port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    subprocess.run(["open", f"http://localhost:{port}/{st.token}/"], check=True)
    ends = time.time() + SETUP_MINUTES * 60
    print(f"The page is open in your browser. Scan its codes with your iPhone. "
          f"It stops at {time.strftime('%H:%M', time.localtime(ends))}; Ctrl+C stops it now.", flush=True)
    seen = dict.fromkeys(NAMES)
    try:
        while time.time() < ends:
            now = st.heard()
            for state, at in now.items():
                if at and at != seen[state]:
                    print(f"Your Mac heard your iPhone: {state.replace('allowed_', 'allowed app ') if 'allowed' in state else 'app ' + state} at {at}.", flush=True)
            seen = now
            time.sleep(1)
    except KeyboardInterrupt:
        print("\nStopped by Ctrl+C.", flush=True)  # the normal early stop; the summary line follows
    finally:
        server.shutdown()
    print("Setup page closed." + ("" if seen["open"] else " Nothing was heard from your iPhone yet."))


if __name__ == "__main__":
    import sys
    if sys.argv[1:] == ["setup"]:
        setup()
    elif sys.argv[1:] == ["home"]:
        print("This network is now home." if remember_home() else "No router found on this network.")
    elif sys.argv[1:] == ["is-home"]:  # the Mac app's Phone card: exit 0 when the network this Mac is on is home
        sys.exit(0 if home_ip(networks(), load_homes()) else 1)
    elif sys.argv[1:] == ["export"]:
        export()
    elif sys.argv[1:2] == ["make"] and len(sys.argv) >= 4 and sys.argv[2] in NAMES:
        # The Mac app: `make <state> <out file> bundle=Name ...` writes one signed shortcut with your apps.
        apps = [tuple(a.split("=", 1)) for a in sys.argv[4:] if "=" in a]
        Path(sys.argv[3]).write_bytes(sign(shortcut(sys.argv[2], apps)))
    else:
        print("Set up your iPhone: .venv/bin/python iphone.py setup")
