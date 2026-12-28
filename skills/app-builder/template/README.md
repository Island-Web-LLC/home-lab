# app-name

REPLACE_ME: what it does and who uses it.

| | |
| --- | --- |
| Runs on | REPLACE_ME |
| Schedule (Hawaii time) | REPLACE_ME |
| Reads from | REPLACE_ME |
| Saves to | `/srv/data/app-name` |
| Secrets in Komodo | `SLACK_WEBHOOK` |

## Set up

1. Add the secret in Komodo and deploy.
2. Add the schedule in Komodo.
3. On its Air, share the results page once the network rules are active:

   ```bash
   tailscale serve --bg --tcp=REPLACE_ME tcp://127.0.0.1:REPLACE_ME
   ```

## Remove

1. Stop it in Komodo and remove its schedule.
2. Remove its entry from `machines/apps.toml` and delete this folder.
3. On its Air, run `tailscale serve --tcp=REPLACE_ME off`.
4. Delete its saved data only after a person confirms nobody needs it.
