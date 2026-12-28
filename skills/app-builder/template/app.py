#!/usr/bin/env python3
"""REPLACE_ME: say in one sentence what this app checks.

It reads public information, saves a results page, and posts to Slack when
something changes. It prints instead if no webhook is set.
"""
import html, json, os, sys, urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

TITLE = "REPLACE_ME"
SOURCE = "https://REPLACE_ME/"
WEBHOOK = os.environ.get("SLACK_WEBHOOK")
PUBLIC = Path(os.environ.get("DATA_DIR", "data")) / "public"  # all the results page can see
HAWAII = timezone(timedelta(hours=-10))  # no daylight saving


def fetch(url, data=None, headers=None):
    req = urllib.request.Request(url, data, headers or {})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def parse(raw):
    """Turn the site's reply into {"name": "value"}. Raise ValueError if it looks wrong."""
    raise NotImplementedError("REPLACE_ME")


def check():
    return parse(fetch(SOURCE))


def say(text):
    if WEBHOOK:
        fetch(WEBHOOK, json.dumps({"text": html.escape(text, quote=False)}).encode(),
              {"Content-Type": "application/json"})
    else:
        print(text)


def save(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(text, encoding="utf-8")
    tmp.replace(path)


def load():
    path = PUBLIC / "results.json"
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else {
        "last_success": None, "results": {}}


def publish(**new):
    """Update the results page. After a failure, the last good results stay."""
    page = {**load(), **new, "source": SOURCE,
            "last_attempt": datetime.now(HAWAII).isoformat(timespec="minutes")}
    if page["status"] == "ok":
        page["last_success"] = page["last_attempt"]
    save(PUBLIC / "results.json", json.dumps(page, indent=1))
    esc = lambda value: html.escape(str(value))
    rows = "".join(f"<tr><td>{esc(k)}<td>{esc(v)}" for k, v in page["results"].items())
    save(PUBLIC / "index.html", f"""<!doctype html><meta charset="utf-8">
<title>{esc(TITLE)}</title><h1>{esc(TITLE)}</h1>
<p>Last check: {esc(page["status"])}, {page["last_attempt"]}
<p>Results are from: {page["last_success"] or "no successful check yet"}
<table>{rows}</table><p><a href="{esc(SOURCE)}">Source</a>
""")


def main():
    before = load()
    now = check()
    changed = [k for k in now if before["results"].get(k) != now[k]]
    gone = [k for k in before["results"] if k not in now]
    if not before["last_success"]:
        say(f"{TITLE} started: {len(now)} results")
    elif changed or gone:
        say("\n".join([f"{TITLE}: something changed"]
                      + [f"• {k}: {now[k]}" for k in changed]
                      + [f"• {k}: no longer listed" for k in gone]))
    publish(status="ok", results=now)  # after Slack, so a failed post is tried again


def run():
    try:
        main()
    except Exception as e:
        # The type and code only: a full error could contain the webhook address.
        reason = f"{type(e).__name__} {getattr(e, 'code', '')}".strip()
        for report in (lambda: publish(status=f"failed: {reason}"),
                       lambda: say(f"{TITLE} failed: {reason}")):
            try:
                report()
            except Exception:
                pass
        sys.exit(f"{TITLE} failed: {reason}")


if __name__ == "__main__":
    run()
