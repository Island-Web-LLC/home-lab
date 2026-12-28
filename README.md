# Home lab

Setup for a small home server: a Mac mini that manages everything, and MacBook Airs that run the apps. Komodo runs the containers, and an AI agent (OpenClaw) can propose new apps for a person to approve.

| Folder | What it holds |
| --- | --- |
| `apps/` | One folder for each app |
| `skills/` | Skills for OpenClaw. `app-builder` is how it writes apps. |
| `machines/apps.toml` | The app map: which app runs on which server |
| `machines/mac-jobs.md` | Jobs that run directly on an Air |
| `network/policy.json` | Tailscale's network rules. Not applied yet. |
| `scripts/` | Setup for the Macs, Komodo and its helper for the Airs |

**This repo is public.** Passwords, keys and personal details never go here. Secrets belong in the password manager and Komodo. The planning documents are kept separately.

## Add an Air

Apple silicon only. Copy `scripts/` to the Air, then run these there from its administrator account:

1. `./setup-air.sh --dry-run`, then `./setup-air.sh`
2. `./connect-komodo.sh air-2`, using the Air's name in the app map. It asks for a one-time key from **Settings → Onboarding** in Komodo. Delete the key afterwards.

Both scripts worked on `air-1` in December 2026.

## Rebuild Komodo on the mini

**Not tested yet (task 3.8).** Inside the `lab` virtual machine:

1. Copy `scripts/komodo/` to `/home/lab.guest/komodo`.
2. Copy `core.env.template` to `core.env`, and `periphery.env.template` to `periphery.env`.
3. Run `./start-komodo.sh`. It asks for the two passwords in the password manager.
4. On the mini, run `tailscale serve --bg --https=8443 http://127.0.0.1:9120`.
5. Komodo gets a new public key. Put it in `scripts/komodo-periphery/periphery.env.template`, then connect each Air again.
