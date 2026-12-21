"""Local bridge for the Omarchy VPN widget. Never print raw CLI output."""
import fcntl
import grp
import json
import os
import pwd
import re
import subprocess as sp
import sys
from pathlib import Path

NORD = "/usr/bin/nordvpn"
MYST = "/usr/local/bin/mystvpn"
STORE = Path.home() / ".local/state/hamid.vpn"
CODES = {r["alpha_2"]: r.get("common_name", r["name"]) for r in
         json.loads(Path("/usr/share/iso-codes/json/iso_3166-1.json").read_text())["3166-1"]}
CODES.update(GB="United Kingdom", US="United States", KR="South Korea", TW="Taiwan",
             RU="Russia", VN="Vietnam", XK="Kosovo", TR="Turkey", HK="Hong Kong",
             MD="Moldova", BO="Bolivia", VE="Venezuela", IR="Iran", TZ="Tanzania",
             SY="Syria", LA="Laos", CZ="Czechia", KP="North Korea")


class Failure(Exception):
    pass


def run(argv, timeout=6):
    try:
        p = sp.run(argv, stdin=sp.DEVNULL, stdout=sp.PIPE, stderr=sp.STDOUT,
                   env=dict(os.environ, LC_ALL="C", NO_COLOR="1"), timeout=timeout)
    except sp.TimeoutExpired:
        raise Failure("timeout")
    except OSError:
        raise Failure("missing")
    if len(p.stdout) > 131072:
        raise Failure("failed")
    return p.returncode, re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", p.stdout.decode(errors="replace"))


def privileged(args, reason):
    run(["/usr/bin/omarchy-shell", "-q", "omarchy.polkit", "expect", " ".join(args), reason])
    return checked(["/usr/bin/pkexec", "--disable-internal-agent", *args])


def checked(args):
    code, text = run(args, 100)
    if code:
        if code in (126, 127):
            raise Failure("denied")
        if re.search("authenticat|log.?in|logged out|sign in|unauthorized", text, re.I):
            raise Failure("login")
        if re.search("no servers|no nodes|not available|no providers|unsupported country", text, re.I):
            raise Failure("unavailable")
        raise Failure("failed")
    return text


def field(text, key):
    match = re.search(r"^" + key + r":[ \t]*([^\r\n]{1,64})$", text, re.M | re.I)
    value = match[1].strip() if match else ""
    return value if re.fullmatch(r"[\w .,'():+-]{1,64}", value) else ""


def nord_status(code, text):
    status = field(text, "Status").lower()
    if status in ("connected", "disconnected", "connecting", "disconnecting"):
        return status
    if "Permission denied" in text:
        return "access"
    if "nordvpnd.sock" in text or "service isn't running" in text:
        return "stopped"
    if re.search("log.?in|logged out|sign in", text, re.I):
        return "login"
    return "unknown"


def snapshot():
    text = ""
    try:
        code, text = run([NORD, "status"])
        n = nord_status(code, text)
    except Failure as e:
        n = "missing" if str(e) == "missing" else "unknown"
    links = {i.name for i in Path("/sys/class/net").iterdir()}
    if links & {"nordlynx", "nordtun", "nordwhisper"} and n != "connected":
        n = "interface"
    if n == "access":
        try:
            if pwd.getpwuid(os.getuid()).pw_name in grp.getgrnam("nordvpn").gr_mem:
                n = "relogin"
        except KeyError:
            n = "missing"
    m = "interface" if any(re.fullmatch(r"mvpn-[\w-]+", i) for i in links) else "disconnected"
    if not os.access(MYST, os.X_OK):
        m = "missing"
    nord_idle = n in ("access", "relogin") and run(["/usr/bin/systemctl", "is-active", "nordvpnd"])[1].strip() == "inactive"
    return {"n": n, "m": m, "nordIdle": nord_idle, "place": field(text, "Country"), "city": field(text, "City"),
            "uptime": field(text, "Uptime"), "tech": field(text, "Current technology")}


def locations(p, text):
    names = {v.lower(): k for k, v in CODES.items()}
    names.update({"cape verde": "CV", "czech republic": "CZ", "lao peoples democratic republic": "LA",
                  "libyan arab jamahiriya": "LY", "united states of america": "US", "south korea": "KR", "turkiye": "TR"})
    if p == "m":
        codes = {word for word in text.split() if word in CODES}
    else:
        codes = {names.get(w.replace("_", " ").lower()) for w in text.split()}
        codes.discard(None)
    if not codes:
        raise Failure("empty")
    return sorted(codes)


def load():
    try:
        saved = json.loads((STORE / "choices.json").read_text())
        if isinstance(saved, dict):
            return {k: [c for c in v if isinstance(c, str) and c in CODES][:260]
                    for k, v in saved.items() if k in ("n", "residential", "hosting", "stars") and isinstance(v, list)}
    except (ValueError, OSError):
        pass
    return {}


def save(data):
    tmp = STORE / "choices.new"
    tmp.write_text(json.dumps(data))
    tmp.replace(STORE / "choices.json")


def action(op, p, country, mode, s, data, city=''):
    if p not in ("n", "m") or mode not in ("residential", "hosting"):
        raise Failure("failed")
    if city:
        from catalog import cached
        if op != "connect" or city not in (cached("n" if p == "n" else mode).get(country) or []):
            raise Failure("unavailable")
    if op == "star" and country in CODES:
        old = data.get("stars", [])
        data["stars"] = [x for x in old if x != country] if country in old else [country, *old]
        save(data)
    elif op == "list":
        text = checked([NORD, "countries"]) if p == "n" else privileged(
            [MYST, "countries", "--ip-type", mode], "Load available Mysterium VPN countries")
        data["n" if p == "n" else mode] = locations(p, text)
        save(data)
    elif op == "start" and p == "n" and s["n"] == "stopped":
        privileged(["/usr/bin/systemctl", "start", "nordvpnd.service"], "Start the NordVPN service")
    elif op == "access" and p == "n" and s["n"] == "access":
        user = pwd.getpwuid(os.getuid()).pw_name
        privileged(["/usr/bin/usermod", "-aG", "nordvpn", user], "Allow this account to control NordVPN")
    elif op == "login":
        # Let the provider handle browser authentication; never read credentials.
        argv = [NORD, "login"] if p == "n" else [sys.executable, str(Path(__file__).resolve()), "signin"]
        sp.Popen(["omarchy-launch-tui", "--title=VPN", *argv], start_new_session=True,
                 stdin=sp.DEVNULL, stdout=sp.DEVNULL, stderr=sp.DEVNULL)
    elif op == "details" and p == "m":
        text = privileged([MYST, "status"], "Read the saved Mysterium session details")
        return {"location": field(text, "Country"), "town": field(text, "City"),
                "kind": field(text, "IP type"), "time": field(text, "Duration")}
    elif op == "connect":
        other = s["m" if p == "n" else "n"]
        idle = other in ("disconnected", "missing", "stopped", "login") or (p == "m" and s.get("nordIdle"))
        if s[p] != "disconnected" or not idle:
            raise Failure("conflict")
        if country not in CODES and country != "":
            raise Failure("failed")
        if p == "n":
            checked([NORD, "connect"] + ([country] if country else []) + ([city] if city else []))
        else:
            args = [MYST, "connect", "--ip-type", mode]
            if country:
                args += ["--country", country, "--city=" + city]
            privileged(args, "Connect Mysterium VPN using " + mode + " IP")
    elif op == "disconnect" and s[p] in ("connected", "interface"):
        if p == "n":
            checked([NORD, "disconnect"])
        else:
            privileged([MYST, "disconnect"], "Disconnect Mysterium VPN")
    else:
        raise Failure("failed")
    return {}


def signed_in():
    marker = STORE / "session"
    try:
        if marker.exists():
            return marker.read_text() == "yes"
        credentials = Path.home() / ".config/mystvpn/credentials"
        return any(p.is_file() and p.stat().st_size for p in credentials.iterdir())
    except OSError:
        return False


def remember(ok):
    (STORE / "session").write_text("yes" if ok else "no")


def login():
    run(["/usr/bin/omarchy-shell", "-q", "omarchy.polkit", "expect",
         MYST + " auth", "Sign in to Mysterium for VPN connections"])
    if sp.call(["/usr/bin/pkexec", "--disable-internal-agent", MYST, "auth"]) == 0:
        remember(True)


def main(op, p, country, mode, city=""):
    STORE.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (STORE / "lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return {"error": "busy"}
        data = load()
        s = snapshot()
        result = {}
        if op != "status":
            try:
                result = action(op, p, country, mode, s, data, city)
            except Failure as e:
                result = {"error": str(e)}
            if op in ("connect", "disconnect", "start", "access"):
                s = snapshot()
                if not result and ((op == "connect" and s[p] not in ("connected", "interface"))
                                   or (op == "disconnect" and s[p] != "disconnected")):
                    result["error"] = "verify"
        if p == "m" and op == "connect":
            if result.get("error") == "login":
                remember(False)
            elif not result:
                remember(True)
        result["signedIn"] = signed_in()
        if op == "status":
            from catalog import cached
            result["indexes"] = {key: cached(key) for key in ("n", "hosting", "residential")}
        return dict(result, **s, choices=data, countries=CODES)


if __name__ == "__main__":
    if sys.argv[1:] == ["account"]:
        try:
            sys.exit(run([NORD, "account"], 5)[0])
        except Failure:
            sys.exit(1)
    elif sys.argv[1:] == ["signin"]:
        login()
    else:
        print(json.dumps(main(*sys.argv[1:])))
