# 0012: Telegram notifications for errors

- Status: Accepted
- Date: 2026-12-27

## Context

M6 records a lightweight health status in Homepage, but opening the dashboard
is pull-based. The operator wants push alerts for real errors, sent to a
Telegram private chat with the bot, with WARP active on the phone so the
dashboard link is usable. Warning-level noise (available updates, transient
indexer availability) must not trigger repeated messages. A failed Restic
backup should alert immediately rather than waiting for the freshness
threshold.

## Decision

- Store the Telegram bot token and private chat ID in a dedicated sops
  manifest, `secrets/telegram.json`, encrypted for the Pi age recipient.
- Keep the notification layer optional and gated on that manifest. When it is
  absent, the health timer and dashboard behave exactly as before.
- Extend `homelab-health-check` to compare the current **error** set only with
  the last successfully notified set stored in
  `/var/lib/homelab-notify/state.json`. Send a Telegram message when a new
  error appears, when the error set changes, or when all errors clear. Do not
  notify for warning-only changes or repeated identical errors.
- Use a small `homelab-telegram-send` helper that reads the token and chat ID
  from a root-only rendered environment file, sends via HTTPS to
  `api.telegram.org`, disables link previews, uses plain text and redacts the
  token from any error output. Failed sends leave the state untouched so the
  next health run retries.
- Add a `OnFailure=` hook on `restic-backups-homelab-state.service` that sends
  an immediate backup-failure message through the same sender.
- Provide a manual `homelab-telegram-test.service` unit for verification and a
  `scripts/create-telegram-secrets.sh` helper that encrypts the manifest and
  can query `getUpdates` to help identify the chat ID.
- Include the WARP-only dashboard link `http://10.201.0.2:3000` in messages.
  Do not include media titles, credentials or secrets.

## Consequences

- Alerts depend on outbound HTTPS access to Telegram and on the Pi being
  alive; a complete Pi or Internet outage cannot be self-reported. An external
  heartbeat would be a separate addition.
- Telegram is an external third party; message contents are limited to
  technical diagnostics and the dashboard URL.
- Updating the bot token or chat ID requires re-encrypting the manifest and
  redeploying. The helper avoids putting the token in the Nix store or logs.
- Warnings remain visible on Homepage and in `/run/homelab-health/status.json`
  but do not page the operator.
