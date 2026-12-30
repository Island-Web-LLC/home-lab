# Living Hawaii

A live 3D map of Oahu, for the lab's owners to open in a browser. The code is in [living-hawaii](https://github.com/Island-Web-LLC/living-hawaii). This folder only says how the lab runs it.

**Not deployed yet.**

| | |
| --- | --- |
| Runs on | `air-1` |
| Schedule | None; it stays on |
| Reads from | Public feeds for aircraft, ships, weather and more, listed in the app's source panel |
| Saves to | `/srv/data/living-hawaii`: recent history. The map is in the image. |
| Web page | Port 8030 on `air-1` |
| Secrets in Komodo | None |

Private use only: the default aircraft feed is for personal, non-commercial use.

## Set up

Everything deploys through Komodo. Nothing is copied to the Air by hand.

1. Once, on the computer that has the map, in the `living-hawaii` folder, pack it:

   ```bash
   COPYFILE_DISABLE=1 tar -cf living-hawaii-map.tar -C web/public city
   ```

   On GitHub, make a release in `living-hawaii` with the tag `oahu-map` and attach that file.
2. In `living-hawaii`, run the **image** workflow. Put the tag from its summary in `compose.yaml`.
3. The first time, make the package `living-hawaii` public in the organization's **Packages** page, so the Airs can download it without a login.
4. Merge. Komodo downloads the image and starts it.
5. Share the page with laptops. On `air-1`:

   ```bash
   tailscale serve --bg --https=443 http://127.0.0.1:8030
   ```

   The shared folder is also planned for port 443. Only one app can use it until Caddy is added.

## Update

Run the **image** workflow again, then change the tag in `compose.yaml`. For a new map, replace the file in the `oahu-map` release first.

## Remove

1. Stop it in Komodo.
2. Remove its entry from `machines/apps.toml` and delete this folder.
3. On its Air, run `tailscale serve --https=443 off`.
4. Delete its saved data only after a person confirms nobody needs it.
