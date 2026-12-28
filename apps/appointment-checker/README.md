# appointment-checker

Watches AlohaQ, Honolulu's appointment site, for earlier permit openings at the five Oahu driver licensing centers. A person always does the booking.

**Not deployed yet.** It has been tested with sample data only.

| | |
| --- | --- |
| Runs on | `air-1` |
| Schedule (Hawaii time) | 7:17 a.m., 12:17 p.m. and 4:17 p.m. |
| Reads from | https://alohaq.honolulu.gov/ |
| Saves to | `/srv/data/appointment-checker` |
| Results page | Port 8010 |
| Secrets in Komodo | `SLACK_WEBHOOK` |

## Set up

1. Add the secret in Komodo and deploy.
2. Add the schedule in Komodo.
3. On its Air, share the results page once the network rules are active:

   ```bash
   tailscale serve --bg --tcp=8010 tcp://127.0.0.1:8010
   ```

## Remove

1. Stop it in Komodo and remove its schedule.
2. Remove its entry from `machines/apps.toml` and delete this folder.
3. On its Air, run `tailscale serve --tcp=8010 off`.
4. Delete its saved data only after a person confirms nobody needs it.
