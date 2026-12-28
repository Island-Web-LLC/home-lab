# Shared folder

A folder that each person opens in a web browser with their own login. It uses [SFTPGo](https://github.com/drakkan/sftpgo).

**Not deployed yet.** The settings were checked against SFTPGo 2.8.0's code, but the container hasn't been run.

**Test files only.** The lab has no backups, so never keep the only copy of something here.

| | |
| --- | --- |
| Runs on | `air-1` |
| Schedule | None; it stays on |
| Saves to | `/srv/data/shared-folder`: `files` holds the files, `state` holds the logins |
| Web page | Port 8020 on `air-1` |
| Secrets in Komodo | `SHARED_FOLDER_ADMIN_PASSWORD` |

## Set up

1. On `air-1`, from the administrator account, make its data folders. SFTPGo doesn't run as root, so it can't make them itself.

   ```bash
   sudo -iu lab /opt/homebrew/bin/limactl shell --workdir / lab \
     sudo install -d -o 1000 -g 1000 -m 700 /srv/data/shared-folder/state /srv/data/shared-folder/files
   ```

2. Make a long password of letters and numbers only. Save it in the password manager, and in Komodo as the secret variable `SHARED_FOLDER_ADMIN_PASSWORD`.
3. Add it to `machines/apps.toml` and deploy it on `air-1`.
4. Once the network rules are active, share it with laptops. On `air-1`:

   ```bash
   tailscale serve --bg --https=443 http://127.0.0.1:8020
   ```

5. Open `https://` followed by `air-1`'s full Tailscale name and `/web/admin`. Sign in as `admin`.
6. Under **Users**, add one user for each person. Give every user the same root directory, `/srv/sftpgo/data/shared`, so they all see the same files.
7. Each person signs in at the same address with `/web/client` at the end, and changes their password.
8. **Check:** one person uploads a test file, and the other two open it.

Changing the password in Komodo later doesn't change the login. Change it on the admin page too.

## Let OpenClaw read it

1. Add a user named `openclaw` with the same root directory. Allow only **list** and **download**.
2. The mini can't use port 443 on the Airs, so share port 8020 as well. On `air-1`:

   ```bash
   tailscale serve --bg --tcp=8020 tcp://127.0.0.1:8020
   ```

3. In OpenClaw's account on the mini, a person makes the file `~/.config/shared-folder.curl` with mode 600. It holds one line: `user = "openclaw:THE_PASSWORD"`.
4. In OpenClaw's installed copy of `skill/SKILL.md`, replace `AIR_ADDRESS` with the Air's private address. Don't put the address in this public repo.

## When Caddy is added

Send Caddy to port 8020 on the Air, then turn off the laptops' own route with `tailscale serve --https=443 off`.

## Remove

1. Stop it in Komodo.
2. Remove its entry from `machines/apps.toml` and delete this folder.
3. On its Air, run `tailscale serve --https=443 off` and `tailscale serve --tcp=8020 off`.
4. Delete its saved data only after a person confirms nobody needs it.
