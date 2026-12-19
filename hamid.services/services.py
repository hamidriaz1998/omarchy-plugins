import json
import os
from pathlib import Path
import subprocess as sp
import sys

home = Path.home()
clip = str(home / ".local/bin/clipcatch")
oc = str(home / ".local/share/mise/installs/aqua-anomalyco-opencode/latest/opencode")
system = ["docker", "sshd", "tailscaled", "bluetooth"]
user = ["fluxd", "omarchy-tailscale-receive", "owed", "omarchy-browser-prewarm", "hex"]
names = system + ["clipcatch", "opencode"] + user
env = dict(os.environ, LC_ALL="C", SYSTEMD_COLORS="0")

def run(args, timeout=5):
    return sp.run(args, capture_output=True, text=True, errors="replace", env=env, timeout=timeout)

def status(name):
    if name == "clipcatch":
        return "active" if json.loads(run([clip,"daemon","status","--json"]).stdout)["running"] else "inactive"
    if name == "opencode":
        p = run([oc,"service","status"])
        if p.stdout.strip().startswith(("http://","https://")):
            return "active"
        return "inactive" if "not running" in (p.stdout+p.stderr).lower() or p.returncode == 1 else "unknown"
    p = run(["systemctl"] + (["--user"] if name in user else []) + ["is-active",name])
    return p.stdout.strip() or "unknown"

def snapshot():
    result = {}
    for name in names + ["docker.socket"]:
        try:
            result[name] = status(name)
        except (ValueError, KeyError, OSError, sp.TimeoutExpired):
            result[name] = "unknown"
    return result

def logs(name):
    if name == "opencode":
        path = Path(os.getenv("XDG_DATA_HOME", home/".local/share"))/"opencode/log/opencode.log"
        with path.open("rb") as f:
            f.seek(max(0, path.stat().st_size-32768))
            return "\n".join(f.read().decode(errors="replace").splitlines()[-60:])
    if name == "clipcatch":
        args = [clip,"daemon","logs","-n","60"]
    else:
        args = ["journalctl","--no-pager","-o","short-iso","-n","60"]
        args += (["--user"] if name in user else []) + ["-u",name+".service"]
        if name == "docker":
            args += ["-u","docker.socket"]
    p = run(args)
    return (p.stderr + p.stdout)[-32768:]

def change(name, action):
    if name == "clipcatch":
        if action == "stop":
            p = run(["omarchy","bar","set","clipcatch","keepDaemon","false","--json"])
            if p.returncode:
                raise RuntimeError("Could not disable Clipcatch keep-alive.")
        args = [clip,"daemon",action]
    elif name == "opencode":
        args = [oc,"service",action]
    elif name in user:
        args = ["systemctl", "--user", action, name+".service"]
    elif name in system and action in ("start", "stop"):
        cmd = ["/usr/bin/systemctl", action, name+".service"]
        if name == "docker" and action == "stop":
            cmd.append("docker.socket")
        label = {"docker": "Docker", "sshd": "OpenSSH", "tailscaled": "Tailscale", "bluetooth": "Bluetooth"}[name]
        reason = f"Services needs permission to {action} {label}"
        if len(cmd) == 4:
            reason += " and its activation socket"
        run(["omarchy-shell", "-q", "omarchy.polkit", "expect", " ".join(cmd), reason])
        args = ["/usr/bin/pkexec", "--disable-internal-agent", *cmd]
    else:
        raise ValueError("Invalid service or action")
    p = run(args, 120)
    if name in system and p.returncode == 126:
        raise RuntimeError("Authentication cancelled.")
    if name in system and p.returncode == 127:
        raise RuntimeError("Authorization failed. Check the desktop authentication agent.")
    if p.returncode:
        raise RuntimeError(p.stderr.strip()[:400] if name in system+user else "Command failed. Check logs.")

def main(action, name):
    if action == "status":
        return {"states":snapshot()}
    if name not in names or action not in ("logs","start","stop"):
        raise ValueError("Invalid service or action")
    if action == "logs":
        return {"logs":logs(name)}
    change(name, action)
    return {"states":snapshot()}

if __name__ == "__main__":
    try:
        print(json.dumps(main(*sys.argv[1:])))
    except Exception as e:
        print(json.dumps({"error":str(e)[:400]}))
        sys.exit(1)
