# App builder

A skill that lets OpenClaw write apps for the home lab. The master copy is `skills/app-builder/` in `home-lab`. It was installed for OpenClaw on Dec 28, but until the setup below is done it can only plan apps.

| File | Purpose |
| --- | --- |
| `SKILL.md` | The steps OpenClaw follows |
| `template/` | A starter app: a scheduled checker with a results page |
| `check_app.py` | Blocks risky or unfinished apps before a person reviews them |

## Set up once

1. In the `openclaw` account, download the repo to `~/home-lab` and name the main repo `upstream`.
2. Give OpenClaw its own GitHub account. Don't add it to this repo: it proposes changes from its own copy (fork).
3. On GitHub, protect the `main` branch so every change needs a person's approval.
4. In the `openclaw` account, install the check's one requirement:

   ```bash
   /opt/homebrew/bin/python3 -m venv ~/.venvs/app-check && ~/.venvs/app-check/bin/pip install PyYAML==6.0.3
   ```

5. Install the skill from the approved repo, not from OpenClaw's working copy.

## Before you approve an app

1. Run `check_app.py` yourself, using the version in the main repo. OpenClaw could have changed its own copy.
2. Look at which files changed. An app should touch only its own folder and `machines/apps.toml`.
3. Read `app.py`. The check covers settings, not what the code does.
4. Add any secrets in Komodo, then deploy.

Passing the check doesn't prove an app is safe.
