"""Build a per-IP-type city index with the signed-in user's CLI."""
import json
import re
import sys
from concurrent.futures import ThreadPoolExecutor
from tempfile import NamedTemporaryFile

from pathlib import Path
from vpn import NORD, CODES, STORE, MYST, Failure, locations, run

IDENT = re.compile(r"[\w][\w.'’/-]{0,95}")


def parse(text):
    header, _, body = text.partition("\n")
    count = re.search(r"cities/states \((\d+)\)", header)
    items = body.split()
    if not count or len(items) != int(count[1]) or len(items) > 4000:
        raise Failure("failed")
    if not all(IDENT.fullmatch(x) for x in items):
        raise Failure("failed")
    return sorted(set(items))


def cached(mode):
    if mode not in ("n", "residential", "hosting"):
        return {}
    try:
        path = STORE / (mode + ".json")
        if path.stat().st_size > 1048576:
            return {}
        rows = json.loads(path.read_text())
        return {k: v for k, v in rows.items() if k in CODES and
                (v is None or isinstance(v, list) and len(v) <= 4000 and
                 all(isinstance(x, str) and IDENT.fullmatch(x) for x in v))}
    except (OSError, ValueError, AttributeError):
        return {}


def refresh(mode):
    def fetch(*args):
        argv = [NORD, *args] if mode == "n" else [MYST, *args, "--ip-type", mode]
        code, text = run(argv, 12)
        if code:
            raise Failure("cityLogin" if "authentication required" in text.lower() else "failed")
        return text

    def cities(country):
        try:
            if mode == "n":
                items = fetch("cities", country).split()
                if not items or len(items) > 4000 or not all(IDENT.fullmatch(i) for i in items):
                    raise Failure("failed")
                return country, sorted(set(items))
            return country, parse(fetch("cities", "--country", country))
        except Failure:
            return country, None

    codes = locations("n" if mode == "n" else "m", fetch("countries"))
    with ThreadPoolExecutor(max_workers=3) as pool:
        rows = dict(pool.map(cities, codes))
    if not any(rows.values()):
        raise Failure("failed")
    STORE.mkdir(mode=0o700, parents=True, exist_ok=True)
    with NamedTemporaryFile("w", dir=STORE, delete=False) as out:
        json.dump(rows, out)
    Path(out.name).replace(STORE / (mode + ".json"))
    return {"partial": None in rows.values(), "rows": rows}


if __name__ == "__main__":
    mode = sys.argv[1]
    if mode in ("n", "hosting", "residential"):
        try:
            print(json.dumps(refresh(mode)))
        except Failure as e:
            print(json.dumps({"error": str(e)}))
