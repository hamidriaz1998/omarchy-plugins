#!/usr/bin/python3
"""Print Claude and Codex plan usage as JSON.

Credentials are only ever read. Refreshing an OAuth token here would rotate it
under Claude Code or OpenCode and could sign them out, so an expired token
just leaves the last known numbers in place.
"""
import argparse
import json
import math
import os
import re
import sqlite3
import subprocess
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path

LIMIT = 262144


class Expired(Exception):
    pass


class SignedOut(Exception):
    pass


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None  # never carry a bearer token to another address


def xdg(name, fallback):
    return Path(os.environ.get(name) or Path.home() / fallback)


def fetch(url, headers):
    request = urllib.request.Request(url, headers={"User-Agent": "ai-usage-widget", **headers})
    try:
        with urllib.request.build_opener(NoRedirect).open(request, timeout=15) as response:
            return json.loads(response.read(LIMIT))
    except urllib.error.HTTPError as error:
        if error.code in (401, 403):
            raise Expired from None
        raise


def number(value):
    value = float(value)
    if not math.isfinite(value):
        raise ValueError("not a number")
    return value


def window(kind, percent, resets, scope=""):
    return {
        "kind": kind,
        "scope": re.sub(r"[^A-Za-z0-9 ._-]", "", str(scope))[:30],
        "percent": round(min(max(number(percent), 0), 100)),
        "resets": int(resets),
    }


def epoch(text):
    return datetime.fromisoformat(text).timestamp() if text else 0


def plan_name(text):
    return re.sub(r"[^A-Za-z0-9 _-]", "", str(text or ""))[:20].title()


def claude_user_agent():
    """Name the installed Claude Code, as ai-usagebar does to be offered resets."""
    try:
        found = subprocess.run(["claude", "--version"], capture_output=True, text=True, timeout=10).stdout
        version = re.match(r"\d+\.\d+\.\d+", found).group()
    except (OSError, subprocess.SubprocessError, AttributeError):
        version = "2.1.358"
    return f"claude-cli/{version} (external, cli)"


def clears(session, weekly):
    if session and weekly:
        return "both"
    return "session" if session else "weekly" if weekly else "other"


def claude_resets(block):
    if not isinstance(block, dict) or not block.get("eligible"):
        return []
    resets = []
    for grant in (block.get("grants") or [])[:8]:
        left = int(grant.get("resets_left") or 0)
        if left <= 0 or grant.get("paused") or not grant.get("usable_now"):
            continue
        covered = grant.get("clears") or []
        resets.append({"count": min(left, 99), "expires": int(epoch(grant.get("ends_at"))),
                       "clears": clears("five_hour" in covered, "seven_day" in covered)})
    return resets


def codex_resets(usage, headers):
    count = int((usage.get("rate_limit_reset_credits") or {}).get("available_count") or 0)
    if count <= 0:
        return []
    fallback = [{"count": min(count, 99), "expires": 0, "clears": "other"}]
    try:  # the detail call only adds which limits and until when
        credits = fetch("https://chatgpt.com/backend-api/wham/rate-limit-reset-credits", headers)["credits"]
        grouped = {}
        for credit in credits[:32]:
            if credit.get("status") != "available":
                continue
            title = str(credit.get("title") or "").lower()
            full = "full reset" in title and "(" not in title
            covered = clears(full or bool(re.search(r"5\s*-?\s*h", title)), full or "week" in title)
            key = (covered, int(epoch(credit.get("expires_at"))))
            grouped[key] = grouped.get(key, 0) + 1
        return [{"clears": k[0], "expires": k[1], "count": n}
                for k, n in sorted(grouped.items(), key=lambda item: item[0][1])][:8] or fallback
    except Exception:
        return fallback


def claude():
    path = xdg("CLAUDE_CONFIG_DIR", ".claude") / ".credentials.json"
    try:
        login = json.loads(path.read_text())["claudeAiOauth"]
        token = login["accessToken"]
    except (OSError, KeyError, ValueError):
        raise SignedOut from None
    plan = plan_name(login.get("subscriptionType"))
    if login.get("expiresAt", 0) / 1000 <= time.time():
        raise Expired
    # cedar_ember is the banked-reset block, which the server only fills in for Claude Code.
    data = fetch("https://api.anthropic.com/api/oauth/usage?cedar_ember=1",
                 {"Authorization": "Bearer " + token, "anthropic-beta": "oauth-2025-04-20",
                  "User-Agent": claude_user_agent()})
    kinds = {"session": "session", "weekly_all": "weekly"}
    windows = []
    for item in (data.get("limits") or [])[:8]:
        scope = item.get("scope") or {}
        model = (scope.get("model") or {}).get("display_name", "") if isinstance(scope, dict) else ""
        windows.append(window(kinds.get(item.get("kind"), "scoped"), item["percent"],
                              epoch(item.get("resets_at")), model))
    if not windows:
        for key, kind in (("five_hour", "session"), ("seven_day", "weekly")):
            if data.get(key):
                windows.append(window(kind, data[key]["utilization"], epoch(data[key].get("resets_at"))))
    return plan, windows, claude_resets(data.get("cedar_ember"))


def openai_login():
    path = xdg("XDG_DATA_HOME", ".local/share") / "opencode" / "opencode.db"
    if not path.exists():
        raise SignedOut
    database = sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True, timeout=3)
    try:
        row = database.execute(
            "select value from credential where integration_id = 'openai' "
            "order by active desc, time_updated desc limit 1").fetchone()
    finally:
        database.close()
    value = json.loads(row[0]) if row else {}
    if value.get("type") != "oauth":
        raise SignedOut
    return value


def codex():
    login = openai_login()
    if login.get("expires", 0) / 1000 <= time.time():
        raise Expired
    headers = {"Authorization": "Bearer " + login["access"]}
    account = (login.get("metadata") or {}).get("accountID")
    if account:
        headers["ChatGPT-Account-Id"] = account
    data = fetch("https://chatgpt.com/backend-api/wham/usage", headers)
    windows = []
    for key in ("primary_window", "secondary_window"):
        item = (data.get("rate_limit") or {}).get(key)
        if item:
            kind = "session" if item.get("limit_window_seconds", 0) <= 86400 else "weekly"
            windows.append(window(kind, item["used_percent"], item.get("reset_at") or 0))
    return plan_name(data.get("plan_type")), windows, codex_resets(data, headers)


PROVIDERS = (("claude", "Claude", claude), ("codex", "Codex", codex))


def read_provider(provider, previous):
    key, name, reader = provider
    result = {"id": key, "name": name, "plan": previous.get("plan", ""),
              "windows": previous.get("windows", []),
              "resets": previous.get("resets", []), "updated": previous.get("updated", 0)}
    try:
        plan, windows, resets = reader()
        if not windows:
            raise ValueError("no usage windows in the reply")
        result.update(plan=plan, windows=windows, resets=resets, updated=int(time.time()), status="ok")
    except Expired:
        result["status"] = "expired"
    except SignedOut:
        result.update(status="signed_out", windows=[], resets=[], plan="")
    except (urllib.error.HTTPError, ValueError):
        result["status"] = "error"
    except (urllib.error.URLError, TimeoutError, ConnectionError):
        result["status"] = "offline"
    except Exception:  # an unexpected reply must not take the other provider down
        result["status"] = "error"
    return result


def collect(max_age):
    cache = xdg("XDG_STATE_HOME", ".local/state") / "ai-usage" / "last.json"
    try:
        saved = json.loads(cache.read_text())
        if 0 <= time.time() - saved["checked"] < max_age:
            return saved
        previous = {item["id"]: item for item in saved["providers"]}
    except (OSError, KeyError, ValueError, TypeError):
        previous = {}
    with ThreadPoolExecutor() as pool:
        providers = list(pool.map(lambda p: read_provider(p, previous.get(p[0], {})), PROVIDERS))
    output = {"checked": int(time.time()), "providers": providers}
    cache.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    scratch = cache.with_suffix(f".{os.getpid()}")
    scratch.write_text(json.dumps(output))
    scratch.replace(cache)
    return output


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--max-age", type=int, default=60)
    print(json.dumps(collect(parser.parse_args().max_age)))
