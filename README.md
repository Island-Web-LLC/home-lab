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

Apple silicon only. This example adds `air-2`.

1. On the Air, install Tailscale and sign in. In Tailscale's admin page, rename the Air `air-2`. Once the network rules are active, also give it the tag `tag:air`.
2. Copy `scripts/` to the Air. From its administrator account, run `./setup-air.sh --dry-run`, then `./setup-air.sh`.
3. Run `./connect-komodo.sh air-2`. It asks for a one-time key from **Settings → Onboarding** in Komodo. Delete the key afterwards.
4. Add the Air to `machines/apps.toml`.

Both scripts worked on `air-1` in December 2026.

## Get alerts when the mini is unreachable

On one Air only, run `./check-mini.sh --install` from the administrator account. It asks for the Slack webhook. **Tested with a stand-in for Slack, not installed on an Air yet.**

## Rebuild Komodo on the mini

**Not tested yet (task 3.8).** From the mini's administrator account, in this folder:

1. If the virtual machine was deleted, stop its startup job, then create it again with 2 GB:

   ```bash
   sudo launchctl bootout system/io.lima-vm.daemon.lab
   sudo -iu lab /opt/homebrew/bin/limactl create --tty=false --name=lab --cpus=2 --memory=2 --disk=30 --mount-none template:docker-rootful
   sudo launchctl bootstrap system /Library/LaunchDaemons/io.lima-vm.daemon.lab.plist
   ```

2. Copy the setup files in, and name the two settings files:

   ```bash
   tar -C scripts -cf - komodo | sudo -iu lab /opt/homebrew/bin/limactl shell --workdir / lab tar -C /home/lab.guest -xf -
   sudo -iu lab /opt/homebrew/bin/limactl shell --workdir /home/lab.guest/komodo lab cp core.env.template core.env
   sudo -iu lab /opt/homebrew/bin/limactl shell --workdir /home/lab.guest/komodo lab cp periphery.env.template periphery.env
   ```

3. Start Komodo. It asks for the two passwords in the password manager:

   ```bash
   sudo -iu lab /opt/homebrew/bin/limactl shell --workdir /home/lab.guest/komodo lab ./start-komodo.sh
   ```

4. Share it: `tailscale serve --bg --https=8443 http://127.0.0.1:9120`
5. Komodo now has a new public key. Put it in `scripts/komodo-periphery/periphery.env.template`, copy `scripts/` to each Air, and connect each one again.
6. In Komodo, add what Git doesn't hold: people's logins, secrets such as `SLACK_WEBHOOK`, the Resource Sync for `machines/apps.toml`, and the schedules.
