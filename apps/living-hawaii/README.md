# Living Hawaii

A live 3D map of Oahu, for the lab's owners to open in a browser. The code is in [living-hawaii](https://github.com/Island-Web-LLC/living-hawaii). This folder only says how the lab runs it.

**Not deployed yet.**

| | |
| --- | --- |
| Runs on | `air-1` |
| Schedule | None; it stays on |
| Reads from | Public feeds for aircraft, ships, weather and more, listed in the app's source panel |
| Saves to | `/srv/data/living-hawaii`: `city` holds the map, the rest is history |
| Web page | Port 8030 on `air-1` |
| Secrets in Komodo | None |

Private use only: the default aircraft feed is for personal, non-commercial use.

## Set up

1. In `living-hawaii` on GitHub, run the **image** workflow. Put the tag it prints in `compose.yaml`.
2. The first time, make the package `living-hawaii` public in the organization's **Packages** page, so the Airs can download it without a login.
3. On `air-1`, from the administrator account, make its data folder:

   ```bash
   sudo -iu lab /opt/homebrew/bin/limactl shell --workdir / lab \
     sudo install -d -o 1000 -g 1000 -m 755 /srv/data/living-hawaii
   ```

4. The map isn't in Git or the image. On the computer that has it, in the `living-hawaii` folder, pack it and copy it to `air-1`:

   ```bash
   COPYFILE_DISABLE=1 tar -cf living-hawaii-map.tar -C web/public city
   ```

   Then on `air-1`, from the administrator account, in the folder holding that file:

   ```bash
   sudo -iu lab /opt/homebrew/bin/limactl shell --workdir / lab \
     sudo tar -xf - --no-same-owner -C /srv/data/living-hawaii < living-hawaii-map.tar
   ```

5. Merge the change to `machines/apps.toml`, or deploy it in Komodo.
6. Share the page with laptops. On `air-1`:

   ```bash
   tailscale serve --bg --https=443 http://127.0.0.1:8030
   ```

   The shared folder is also planned for port 443. Only one app can use it until Caddy is added.

## Update

Run the **image** workflow again, then change the tag in `compose.yaml`. A new map means repeating step 4.

## Remove

1. Stop it in Komodo.
2. Remove its entry from `machines/apps.toml` and delete this folder.
3. On its Air, run `tailscale serve --https=443 off`.
4. Delete its saved data only after a person confirms nobody needs it.
