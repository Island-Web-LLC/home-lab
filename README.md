# Home lab

Setup for a small home server: a Mac mini that manages everything, and MacBook Airs that run the apps. Komodo runs the containers, and an AI agent (OpenClaw) can propose new apps for a person to approve.

| Folder | What it holds |
| --- | --- |
| `apps/` | One folder for each app |
| `skills/` | Skills for OpenClaw. `app-builder` is how it writes apps. |
| `machines/` | Which app or Mac job runs on which Air |
| `network/` | Private network rules |
| `scripts/` | Setup for the Macs, and Komodo's helper for the Airs |

**This repo is public.** Passwords, keys and personal details never go here. Secrets belong in the password manager and Komodo. The planning documents are kept separately.
