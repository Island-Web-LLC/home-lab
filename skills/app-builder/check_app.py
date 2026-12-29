#!/usr/bin/env python3
"""Check a proposed app before a person reviews it.

    check_app.py NAME [REPO_FOLDER]

Anything not on the allowed lists is blocked, so new or unusual settings need a
person's decision. Needs Python 3.11 or newer and PyYAML. This checks settings,
not what the code does.
"""
import re, sys, tomllib
from pathlib import Path

import yaml

FILES = ("compose.yaml", "README.md", "skill/SKILL.md")
SERVICE_KEYS = {"image", "command", "restart", "init", "mem_limit", "read_only", "cap_drop",
                "security_opt", "user", "environment", "ports", "volumes", "tmpfs", "depends_on", "profiles"}
STACK_KEYS = {"server", "repo", "run_directory", "file_paths", "ignore_services", "environment"}
SECRET_NAME = re.compile(r"KEY|TOKEN|SECRET|PASS|WEBHOOK|CREDENTIAL|AUTH", re.I)
SECRET_VALUE = re.compile(
    r"hooks\.slack\.com/services/\w|xox[abprs]-\w|xapp-\w|gh[opsu]_\w{20}|github_pat_\w|sk-[\w-]{20}"
    r"|AKIA[A-Z0-9]{16}|-----BEGIN [A-Z ]*PRIVATE KEY")
MAX_MEMORY_MB = 512
REPO = "Island-Web-LLC/home-lab"


class NoDuplicates(yaml.SafeLoader):
    """Refuse a setting written twice, which could hide the real one."""
    def construct_mapping(self, node, deep=False):
        keys = [self.construct_object(k, deep=True) for k, _ in node.value]
        if len(keys) != len(set(keys)):
            raise yaml.YAMLError("the same setting appears twice")
        return super().construct_mapping(node, deep)


def megabytes(value):
    m = re.fullmatch(r"(\d+)([mg])b?", str(value).lower())
    return int(m[1]) * (1024 if m[2] == "g" else 1) if m else None


def ports_of(folder):
    """Every port on the Air that an app uses, whatever style it is written in."""
    try:
        data = yaml.load((folder / "compose.yaml").read_text(), NoDuplicates)
        return {str(p).split(":")[-2] for s in data["services"].values()
                for p in s.get("ports", []) if str(p).count(":")}
    except Exception:
        return set()


def check_service(app, name, s, bad):
    where = f"compose.yaml, {name}"
    if not isinstance(s, dict):
        return bad(f"{where}: isn't a list of settings")
    for key in sorted(map(str, set(s) - SERVICE_KEYS)):
        bad(f"{where}: `{key}` isn't on the allowed list")
    image = str(s.get("image", ""))
    if not re.fullmatch(r"[\w./-]+:[\w.-]+(@sha256:[0-9a-f]{64})?", image) or ":latest" in image:
        bad(f"{where}: the image needs a specific version, not `{image}`")
    memory = megabytes(s.get("mem_limit"))
    if not memory or memory > MAX_MEMORY_MB:
        bad(f"{where}: mem_limit must be set, up to {MAX_MEMORY_MB}m")
    if s.get("restart") not in ("no", "unless-stopped"):
        bad(f'{where}: restart must be "no" (in quotes) or unless-stopped')
    if s.get("cap_drop") != ["ALL"]:
        bad(f"{where}: needs cap_drop: [ALL]")
    if s.get("security_opt") != ["no-new-privileges:true"]:
        bad(f'{where}: needs security_opt: ["no-new-privileges:true"] and nothing else')
    if s.get("read_only") is not True:
        bad(f"{where}: needs read_only: true")

    for port in s.get("ports") or []:
        m = re.fullmatch(r"127\.0\.0\.1:(8\d{3}):\d+", str(port))
        if not m or m[1] == "8443":
            bad(f"{where}: port `{port}` must look like 127.0.0.1:8XXX:PORT, and not use 8443")

    for volume in s.get("volumes") or []:
        source, _, rest = str(volume).partition(":")
        own_file = source.startswith("./") and rest.endswith(":ro")
        own_data = source == f"/srv/data/{app}" or source.startswith(f"/srv/data/{app}/")
        if ".." in source or "$" in source or not (own_file or own_data):
            bad(f"{where}: folder `{volume}` must be the app's own files (read-only) or /srv/data/{app}")

    env = s.get("environment") or {}
    if not isinstance(env, dict):
        return bad(f"{where}: write environment as NAME: value")
    for key, value in env.items():
        if SECRET_NAME.search(str(key)) and not re.fullmatch(r"\$\{\w+:\?[^}]*\}", str(value)):
            bad(f"{where}: `{key}` looks like a secret, so use ${{{key}:?set this in Komodo}}")


def check_map(app, path, bad):
    try:
        data = tomllib.loads(path.read_text())
    except (OSError, ValueError) as e:
        return bad(f"machines/apps.toml: can't be read ({type(e).__name__})")
    found = [s for s in data.get("stack", []) if s.get("name") == app]
    if len(found) != 1:
        return bad(f"machines/apps.toml: needs exactly one entry for {app}, found {len(found)}")
    for key in sorted(set(found[0]) - {"name", "config"}):
        bad(f"app map: `{key}` isn't on the allowed list")
    config = found[0].get("config", {})
    for key in sorted(set(config) - STACK_KEYS):
        bad(f"app map: `{key}` isn't on the allowed list")
    servers = {s.get("name") for s in data.get("server", [])} - {"mini"}
    if config.get("server") not in servers:
        bad(f"app map: server must be one of {', '.join(sorted(map(str, servers))) or 'the Airs'}")
    if config.get("run_directory") != f"apps/{app}" or config.get("file_paths") != ["compose.yaml"]:
        bad(f"app map: must run only compose.yaml from apps/{app}")
    if config.get("repo") != REPO:
        bad(f"app map: repo must be {REPO}")
    for line in str(config.get("environment", "")).splitlines():
        key, _, value = line.partition("=")
        if SECRET_NAME.search(key) and not re.fullmatch(r"\s*\[\[\w+\]\]\s*", value):
            bad(f"app map: `{key.strip()}` looks like a secret, so use [[NAME]]")


def check(app, repo):
    problems = []
    bad = problems.append
    if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", app):
        return ["the name can use only lowercase letters, numbers and hyphens"]
    folder = repo / "apps" / app
    if folder.is_symlink() or not folder.is_dir():
        return [f"apps/{app} isn't a folder"]
    for name in FILES:
        if not (folder / name).is_file():
            bad(f"{name} is missing")
    if (folder / "app.py").exists() and not (folder / "test_app.py").exists():
        bad("test_app.py is missing")

    for path in sorted(folder.rglob("*")):
        name = path.relative_to(folder)
        if path.is_symlink():
            bad(f"{name}: links to other files aren't allowed")
        elif path.is_file() and "__pycache__" not in name.parts:
            if path.name.startswith(".env") or path.name == "app-map-entry.toml":
                bad(f"{name}: shouldn't be in the app's folder")
            text = path.read_text(errors="replace")
            if "REPLACE_ME" in text or re.search(r"\bapp-name\b", text):
                bad(f"{name}: still has template text to replace")
            if SECRET_VALUE.search(text):
                bad(f"{name}: seems to contain a real secret")

    try:
        data = yaml.load((folder / "compose.yaml").read_text(), NoDuplicates)
        services = data["services"]
        for key in sorted(map(str, set(data) - {"services"})):
            bad(f"compose.yaml: `{key}` isn't on the allowed list")
        for name, service in services.items():
            check_service(app, name, service, bad)
    except (OSError, yaml.YAMLError, KeyError, TypeError, AttributeError) as e:
        bad(f"compose.yaml: can't be read ({type(e).__name__}: {e})")

    mine = ports_of(folder)
    for other in sorted((repo / "apps").iterdir()):
        if other.is_dir() and other.name != app and (shared := mine & ports_of(other)):
            bad(f"port {', '.join(sorted(shared))} is already used by {other.name}")
    check_map(app, repo / "machines" / "apps.toml", bad)
    return problems


if __name__ == "__main__":
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    found = check(sys.argv[1], Path(sys.argv[2] if len(sys.argv) == 3 else ".").resolve())
    for problem in found:
        print(f"BLOCKED  {problem}")
    if found:
        sys.exit(f"{len(found)} to fix, or ask a person about.")
    print("CHECK PASSED. A person still needs to read the code.")
