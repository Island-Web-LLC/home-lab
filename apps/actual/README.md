# Actual

The household budget, using [Actual](https://actualbudget.org). Bank files are imported by hand.

**Not deployed yet.** Tested on the mini, not on `air-1`. **The lab has no backups.**

| | |
| --- | --- |
| Runs on | `air-1`, port 8006, always on |
| Saves to | `/srv/data/actual` |
| Secrets in Komodo | None. Passwords are set in the app. |

## Set up

1. **Before merging**, on `air-1`, from the administrator account, make the data folder:

   ```bash
   sudo -iu lab /opt/homebrew/bin/limactl shell --workdir / lab \
     sudo install -d -o 1001 -g 1001 -m 700 /srv/data/actual
   ```

2. Merge. Komodo starts it by itself within about 5 minutes. Check that it shows as running.
3. On `air-1`: `tailscale serve --bg --https=8446 http://127.0.0.1:8006`
4. Right away, open `https://` + `air-1`'s full Tailscale name + `:8446` and set the server password.
5. Create the budget. Before entering real data, turn on **Settings → Encryption** with a second password.

## Keep it private

- Save both passwords in the password manager. A lost encryption password can't be recovered.
- Don't set up bank sync. Don't type account numbers. Delete bank files after importing.
- **Settings → Export data** is your only backup, and the export is **not** encrypted.

## Remove

1. Stop it in Komodo, then remove its entry from `machines/apps.toml` and delete this folder.
2. On `air-1`: `tailscale serve --https=8446 off`
3. Delete `/srv/data/actual` only after a person confirms nobody needs it.
