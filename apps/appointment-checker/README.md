# Appointment checker

Watches AlohaQ, Honolulu's appointment site, for permit openings at the five Oahu driver licensing centers. A person always does the booking.

**Not deployed yet.** It has been tested with sample data only.

| | |
| --- | --- |
| Runs on | `air-1` |
| Schedule (Hawaii time) | 7:17 a.m., 12:17 p.m. and 4:17 p.m. |
| Reads from | https://alohaq.honolulu.gov/ (about 11 requests each time) |
| Saves to | `/srv/data/appointment-checker` |
| Results page | Port 8010 on `air-1`, for OpenClaw to read from the mini |
| Secrets in Komodo | `SLACK_WEBHOOK` |

## Set up

1. In Komodo, add `SLACK_WEBHOOK` as a secret variable.
2. Deploy it on `air-1`. The first run posts "Appointment checker started" to Slack.
3. Compare one date with the AlohaQ page.
4. Add the schedule in Komodo. If Slack has no 4:17 p.m. post, the check failed: Komodo only alerts when it cannot start it.
5. Once the network rules are active, share the results page. On `air-1`:

   ```bash
   tailscale serve --bg --tcp=8010 tcp://127.0.0.1:8010
   ```

6. In OpenClaw's installed copy of `skill/SKILL.md`, replace `AIR_ADDRESS` with the Air's private address. Update it if the app moves. Don't put the address in this public repo.

If AlohaQ refuses the checker, stop using it. Don't work around a block or a CAPTCHA.

## Remove

1. Stop it in Komodo and remove its schedule.
2. Remove its entry from `machines/apps.toml` and delete this folder.
3. On its Air, run `tailscale serve --tcp=8010 off`.
4. Delete its saved data only after a person confirms nobody needs it.
