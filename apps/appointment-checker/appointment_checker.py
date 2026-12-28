#!/usr/bin/env python3
"""Watch AlohaQ (Oahu) for permit openings and post them to Slack.

Reads the public list of open dates. It never books, never sends personal
details, and stops if the site refuses it. Prints instead if no webhook is set.
"""
import html, json, os, sys, time, urllib.parse, urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

SITE = "https://alohaq.honolulu.gov/"
SERVICES = {
    "Instruction Permit Initial (In-person Written Test)": "Permit written test",
    "Instruction Permit Renewal": "Permit renewal",
}
CENTERS = {"KAPA": "Kapalama", "KAPO": "Kapolei", "KOOL": "Koolau",
           "WADL": "Wahiawa", "WAIA": "Waianae"}
WEBHOOK = os.environ.get("SLACK_WEBHOOK")
STATE = Path(os.environ.get("DATA_DIR", "data")) / "earliest.json"
PUBLIC = STATE.parent / "public"  # the only folder the results page can see
PAUSE = float(os.environ.get("PAUSE_SECONDS", "2"))
NOW = datetime.now(timezone(timedelta(hours=-10)))  # Hawaii has no daylight saving


def fetch(url, data=None, headers=None):
    req = urllib.request.Request(url, data, headers or {})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def say(text):
    if WEBHOOK:
        fetch(WEBHOOK, json.dumps({"text": html.escape(text, quote=False)}).encode(),
              {"Content-Type": "application/json"})
    else:
        print(text)


def check():
    """Earliest open date for each service and center, or None if it has none."""
    places = json.loads(fetch(SITE + "wrk_est_time_1.php", urllib.parse.urlencode(
        {"locations": "", "category": "1", "kiosk": "0"}).encode()))
    found = {}
    for code, center in CENTERS.items():
        ids = {s["service_name"].strip(): s["service_id"]
               for s in places[code]["services"].values()}
        for service, label in SERVICES.items():
            time.sleep(PAUSE)
            reply = json.loads(fetch(SITE + "wrk_availability.php?" + urllib.parse.urlencode({
                "l": code, "s": ids[service], "d": NOW.strftime("%Y-%m-%d"),
                "m": places[code]["max_appt_date"], "t": "all"})))
            if reply["msg"] not in ("success", "none"):
                raise ValueError("unexpected reply")
            days = [datetime.strptime(d, "%m/%d/%Y").strftime("%Y-%m-%d")
                    for d in reply["data"] if d]
            found[f"{label}, {center}"] = min(days, default=None)
    return found


def show(day):
    return datetime.strptime(day, "%Y-%m-%d").strftime("%a, %b %d, %Y") if day else "none open"


def save(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(text)
    tmp.replace(path)


def publish(**new):
    """Update the results page. After a failure, the last good dates stay."""
    path = PUBLIC / "results.json"
    page = json.loads(path.read_text()) if path.exists() else {
        "last_success": None, "openings": {}}
    page.update(new, last_attempt=NOW.isoformat(timespec="minutes"), book_at=SITE)
    save(path, json.dumps(page, indent=1))
    rows = "".join(f"<tr><td>{html.escape(k)}<td>{show(day)}"
                   for k, day in page["openings"].items())
    save(PUBLIC / "index.html", f"""<!doctype html><meta charset="utf-8">
<title>Appointment checker</title><h1>Earliest openings</h1>
<p>Last check: {html.escape(page["status"])}, {page["last_attempt"]}
<p>Dates are from: {page["last_success"] or "no successful check yet"}
<table>{rows}</table><p><a href="{SITE}">Book on AlohaQ</a>
""")


def main():
    first = not STATE.exists()
    before = {} if first else json.loads(STATE.read_text())
    now = check()
    publish(status="ok", openings=now, last_success=NOW.isoformat(timespec="minutes"))
    better = [k for k, day in now.items()
              if day and not first and (not before.get(k) or day < before[k])]
    if better:
        say("New earlier openings\n" + "\n".join(f"• {k}: {show(now[k])}" for k in better)
            + f"\nBook: {SITE}")
    if first or NOW.hour >= 16:
        say(("Appointment checker started\n" if first else "Today's earliest openings\n")
            + "\n".join(f"• {k}: {show(day)}" for k, day in now.items())
            + "\nLicense renewal: next-day openings are added at 4:15 p.m. "
            + f"Check them yourself: {SITE}")
    save(STATE, json.dumps(now, indent=1))


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        reason = f"{type(e).__name__} {getattr(e, 'code', '')}".strip()
        try:
            publish(status=f"failed: {reason}")
        except Exception:
            pass
        try:
            say(f"Appointment checker failed: {reason}. Check by hand: {SITE}")
        except Exception:
            pass
        sys.exit(f"Appointment checker failed: {reason}")
