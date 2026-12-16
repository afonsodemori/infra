# Operations

Step-by-step guides for running the servers. Everything runs by hand on the server, from the repo root (`/fns/infra`). The only CI deploy is ephemeral-web's (see [Deploy ephemeral-web](#deploy-ephemeral-web)).

## Bootstrap a new server

### Before bootstrap

The bootstrap below assumes:

- A host as described in [Hosts and environments](architecture.md#hosts-and-environments). `bin/setup-host.sh` also works on Debian, and stops on any other distro.
- An `ops` user in the groups `ops sudo users docker`. `bin/setup-host.sh` runs as `ops` (not root) and uses `sudo` where needed. The `docker` group only exists once Docker is installed: on a fresh host, run `bin/setup-host.sh`, then `sudo usermod -aG docker ops` and log in again. The script warns while `ops` isn't in the group.
- This repo cloned to `$INFRA_DIR` (currently `/fns/infra`), owned by `ops`.

TODO: document the first-time host setup that comes before this (creating `ops`, SSH access, cloning `afonsodemori/infra`).

### Steps

1. In the repo, `cp .env.<env>.example .env` and fill it in (see [Environment variables](architecture.md#environment-variables)).
2. `bin/setup-host.sh`: host packages, Docker, the journald retention drop-in (`LOG_RETENTION_DAYS`), `/etc/docker/daemon.json` (container logs to the journal), `~/.vimrc`, `config/profile` (sourced from `~/.bashrc`), node (`NODE_VERSION`, via nvm) with `wrangler@latest` and `cf`, data directories (`$DATA_DIR/nginx/dist`, owned by `ops`, and the apps' own), and the crontab (through `bin/install-crontab.sh`, `config/crontab.$SERVER_HOSTNAME`: cert renewal and backups; on oci-prod also `afonsodev-resume-sync`, which runs from `/fns/crontab/afonsodev-resume-sync/` and is set up outside this repo). Safe to rerun; rerun it to update wrangler and cf. Until steps 4 and 5 are done, the scheduled jobs fail and log to the journal (`journalctl -t certbot`, `journalctl -t postgres-backup`).
3. Symlink this server's vhosts from `docker/nginx/sites-available/` into `docker/nginx/sites-enabled/`.
4. Issue certificates (see below), then `make up`.
5. `wrangler login` (once per host; the backups upload to R2 with it).

After editing `config/crontab.$SERVER_HOSTNAME`, run `bin/install-crontab.sh` on its own (or rerun `bin/setup-host.sh`).

## Add a service

1. Create `docker/compose/<service>/compose.yml` (production) or `compose.<env>.yml`, following the [compose conventions](../CLAUDE.md#compose-services) in CLAUDE.md.
2. Add an `include:` entry to the relevant `compose.<env>.yml` files, and add the new env vars to the matching `.env.<env>.example`.
3. If it needs a public hostname, add a vhost (below).
4. `make up`.

## Add a vhost

1. Create `docker/nginx/sites-available/<name>.conf`, following the [nginx conventions](../CLAUDE.md#nginx) in CLAUDE.md. Include `snippets/ssl-common.conf` and `snippets/proxy.conf` (a vhost that serves an R2 bucket uses `snippets/proxy-r2.conf` instead, as `static.afonso.dev` in `afonsodev-static.conf` does). Add a second `server` on port 80 (`listen 80; listen [::]:80;`) with the same names that does `return 301 https://<name>$request_uri;` (`$host` when it lists several names): without it, plain HTTP to the name gets 444 from `default.conf`. For an apex domain, add a separate `www.<name>` `server` on ports 80 and 443 (same certificate) that 301s to `https://<name>`.
2. Issue the certificate: `bin/certbot.sh new -d <domain>`. For an apex domain, list `www.` too: `bin/certbot.sh new -d <domain> -d www.<domain>`.
3. On the server: `ln -s ../sites-available/<name>.conf docker/nginx/sites-enabled/`.
4. `make nginx-reload` (runs `nginx -t` before reloading).

## Update images

1. Bump the tag in `.env` (and in the `.env.<env>.example` if it's the new baseline).
2. `make docker/update-images`. This pulls (including the `ondemand` profile), runs the nginx preflight, runs `up -d`, then tests and reloads nginx. If the preflight fails, it aborts and the live nginx stays untouched.

## Deploy ephemeral-web

ephemeral-web's **Deploy** workflow (GitHub Actions) connects over SSH and runs `bin/deploy-ephemeral-web.sh <tag>`. The script validates the tag (production: `main-*` only), pulls `ghcr.io/afonsodemori/ephemeral-web:<tag>`, saves it as `EPHEMERAL_WEB_STAGING_TAG` (`EPHEMERAL_WEB_TAG` in production) in `.env`, recreates only that service and waits for its healthcheck (the app's `/health.json`, so images built before ephemeral-web#52 can't be deployed). If the new container doesn't get healthy within 120s, it writes the previous tag back and recreates it. A failed pull changes nothing.

- By hand, on the server: `bin/deploy-ephemeral-web.sh <tag>`.
- Rollback: deploy the previous tag (the workflow, or the script by hand).
- Don't bump `EPHEMERAL_WEB_*_TAG` by hand for a deploy: the script is what checks the tag and waits for health.

### One-time setup (oci-staging)

1. Cloudflare: `ephemeral.staging.afonso.dev`, `staging.fns.fyi` and `ephemeral.staging.fnsusercontent.fyi` point to the server (proxied, behind Zero Trust). `CERTBOT_CLOUDFLARE_API_TOKEN` needs DNS edit on the `fns.fyi` and `fnsusercontent.fyi` zones too.
2. `git pull`, then add the `# ephemeral-web-staging` block from `.env.oci-staging.example` to `.env`: `EPHEMERAL_WEB_STAGING_TAG=<tag>` (any tag from ephemeral-web's **Build image** run), and the public base URLs `EPHEMERAL_WEB_STAGING_APP_URL=https://ephemeral.staging.afonso.dev`, `EPHEMERAL_WEB_STAGING_SHORT_URL=https://staging.fns.fyi`, `EPHEMERAL_WEB_STAGING_CONTENT_URL=https://ephemeral.staging.fnsusercontent.fyi`. Then the app settings: `EPHEMERAL_WEB_STAGING_APP_SECRET` (`openssl rand -base64 32`, its own value per environment; it seals the session cookie, so changing it signs everyone out), `EPHEMERAL_WEB_STAGING_OAUTH_GOOGLE_CLIENT_ID` and `EPHEMERAL_WEB_STAGING_OAUTH_GOOGLE_CLIENT_SECRET` (the staging Google OAuth client). Optionally `EPHEMERAL_WEB_STAGING_ADMIN_USERS` (comma-separated `provider:id` entries such as `google:<sub>`): you can fill it after your first sign-in, as ephemeral-web's `docs/operations.md` (Admins) explains, then `make up`. Optionally the abuse report email settings `EPHEMERAL_WEB_STAGING_EMAIL_API_KEY`, `EPHEMERAL_WEB_STAGING_EMAIL_FROM` and `EPHEMERAL_WEB_STAGING_ABUSE_NOTIFY_TO`: without the key, reports are stored and the email is only logged.
3. `bin/setup-host.sh`: creates `$DATA_DIR/ephemeral-web-staging`, owned by uid 1000 (the image's `node` user), and gives back to uid 1000 any file in it owned by someone else. Rerun it if the app logs `SQLITE_READONLY`.
4. `bin/certbot.sh new -d ephemeral.staging.afonso.dev -d staging.fns.fyi -d ephemeral.staging.fnsusercontent.fyi` (one certificate, named after the first domain).
5. `ln -s ../sites-available/ephemeral-staging.conf docker/nginx/sites-enabled/`, then `make up`.
6. Deploy key, one per environment and used for nothing else. On your machine: `ssh-keygen -t ed25519 -N '' -C github-deploy-ephemeral-staging -f ephemeral-staging`. Append the public key to `~ops/.ssh/authorized_keys`, locked to the script:

   ```text
   command="/fns/infra/bin/deploy-ephemeral-web.sh",restrict ssh-ed25519 AAAA... github-deploy-ephemeral-staging
   ```

   Then fill ephemeral-web's `staging` GitHub Environment secrets (`DEPLOY_HOST`, `DEPLOY_PORT`, `DEPLOY_USER=ops`, `DEPLOY_SSH_KEY`, `DEPLOY_KNOWN_HOSTS`, see its `docs/deployment.md`) and delete the local private key. The SSH port must be reachable from GitHub-hosted runners.
7. Test without GitHub: `ssh -i ephemeral-staging ops@<host> <tag>` runs the script, and `ssh -i ephemeral-staging ops@<host>` (no tag) must fail with "Invalid tag".

### One-time setup (oci-prod)

Same as staging, with the production names. Production isn't behind Zero Trust, and the Deploy workflow only accepts `main-*` tags there.

1. Cloudflare: `ephemeral.afonso.dev`, `fns.fyi` and `ephemeral.fnsusercontent.fyi` point to the server, DNS only (not proxied): production doesn't go through Cloudflare's proxy. Certificates still use Cloudflare DNS-01. The OCI security list must allow TCP 80 and 443 from 0.0.0.0/0 (and `::/0`), not only Cloudflare's ranges.
2. `git pull`, then add the `# ephemeral-web` block from `.env.oci-prod.example` to `.env`: `EPHEMERAL_WEB_TAG=<main-tag>`, `EPHEMERAL_WEB_APP_URL=https://ephemeral.afonso.dev`, `EPHEMERAL_WEB_SHORT_URL=https://fns.fyi`, `EPHEMERAL_WEB_CONTENT_URL=https://ephemeral.fnsusercontent.fyi`, then `EPHEMERAL_WEB_APP_SECRET` (a new value, not staging's), the production Google OAuth client's `EPHEMERAL_WEB_OAUTH_GOOGLE_CLIENT_ID` and `EPHEMERAL_WEB_OAUTH_GOOGLE_CLIENT_SECRET`, and optionally `EPHEMERAL_WEB_ADMIN_USERS` (the same entry as staging: it comes from Google). Then the abuse report emails (required): `EPHEMERAL_WEB_EMAIL_API_KEY` (a Resend API key with sending access only), `EPHEMERAL_WEB_EMAIL_FROM` (an address on a domain verified in Resend) and `EPHEMERAL_WEB_ABUSE_NOTIFY_TO` (the operator's inbox).
3. `bin/setup-host.sh`: creates `$DATA_DIR/ephemeral-web`, owned by uid 1000, and gives back to uid 1000 any file in it owned by someone else (as on staging).
4. `bin/certbot.sh new -d ephemeral.afonso.dev -d fns.fyi -d www.fns.fyi -d ephemeral.fnsusercontent.fyi`.
5. `ln -s ../sites-available/ephemeral.conf docker/nginx/sites-enabled/`, then `make up`.
6. Deploy key as in staging, named `github-deploy-ephemeral-prod`, and ephemeral-web's `production` GitHub Environment secrets.
7. Test as in staging: `ssh -i ephemeral-prod ops@<host> <main-tag>`. A tag that isn't `main-*` must fail.

To act on an abuse report (disable an item, ban a user), open the DB with the host's `sqlite3` as the container's user: `sudo -u '#1000' sqlite3 "$DATA_DIR/ephemeral-web/db.sqlite"` (`ephemeral-web-staging` on staging). Never as root or `ops`: SQLite would create `-wal`/`-shm` files the app can't open. The SQL lives in ephemeral-web's `docs/operations.md`.

TODO: `$DATA_DIR/ephemeral-web-staging` and `$DATA_DIR/ephemeral-web` (SQLite DB + uploads) aren't backed up yet. The app uses SQLite and stores uploaded files in `/data/uploads` (bytes still arriving in `/data/uploads/.partial`, no need to back those up), so the uploads will be much larger than the DB. Add a cron job (SQLite `.backup`, then the uploads, to R2). Run it through Docker (`docker compose exec`, or a throwaway container with `--user 1000`), not by reading the files as `ops`: the folder belongs to the container's uid 1000, `ops` is uid 1002 on every OCI server, and a SQLite DB in WAL mode can't be copied safely from the host anyway.

## afonsodev-api events

afonsodev-api accepts events only from the apps in its registry, versioned per environment in `docker/compose/afonsodev/`: `events-apps.json` on oci-prod, `events-apps.staging.json` on oci-staging. Each is mounted read-only at `/etc/afonsodev-api/events-apps.json` (`EVENTS_APPS_FILE`). The format is afonsodev-api's: see its `docs/specs/events.md` (App registry). The API reads the file only at startup and refuses to start when it's missing or invalid, so a bad edit takes the API down at the next restart: check it against that spec before merging. To add or change an app, edit the file, merge, pull on the server, then restart the API: `docker compose -f compose.oci-prod.yml restart afonsodev-api` (`compose.oci-staging.yml` and `afonsodev-api-staging` on oci-staging). `make up` isn't enough: it only recreates containers whose compose config changed, and a registry edit doesn't change it, so the API would keep the old registry. The restart also shows at once whether the new file is valid.

Events go to a SQLite DB at `$DATA_DIR/afonsodev-api/events.db` (`afonsodev-api-staging` on oci-staging), mounted at `/data`. `bin/setup-host.sh` creates the directory, owned by uid 65534 (the user the image runs as), and gives back to 65534 any file in it owned by someone else. Rerun it before the first deploy with events, and whenever the app can't write the DB. Open the DB as that uid, never as root or `ops`, for the same reason as ephemeral-web's: `sudo -u '#65534' sqlite3 "$DATA_DIR/afonsodev-api/events.db"`.

TODO: the events DBs aren't backed up yet. Back them up the way the ephemeral-web TODO above describes, through a throwaway container with `--user 65534`, not from the host as `ops`.

## Certificates

Handled by `bin/certbot.sh <cmd>` (Cloudflare DNS-01). Certificates live in `$DATA_DIR/letsencrypt/data`, mounted read-only into nginx. Commands: `register`, `new -d <domain> [-d ...]`, `renew`, `revoke -d <domain>`, `delete`, `certificates`. After `new`/`renew` it chowns the certs to the nginx UID (65532). After `new`/`renew`/`revoke`/`delete` it runs `make nginx-reload`. Renewal runs daily from the crontab, an hour apart per server (labs, then staging, then prod; see docs/decisions.md, 2026-12-05), and logs go to the journal (`journalctl -t certbot`). Certbot's own debug log isn't kept (it lives in the throwaway container), so `new` and `renew` run with `-v` and the journal shows why a run failed.

## Backups and restore

- Backups: `bin/postgres-backup.sh` runs from each server's crontab: every 6 hours on oci-prod, daily on oci-staging and oci-labs. It writes `$PG_BACKUP_BACKUP_DIR/<timestamp>.tgz`, uploads it to R2 as `postgres/<timestamp>_<server>.tgz` in the `backup` bucket, and deletes local copies before they reach `PG_BACKUP_RETENTION_DAYS` (2–30) days old.
- R2 retention: `bin/r2-lifecycle.sh` sets a lifecycle rule (`postgres-retention`, prefix `postgres/`) that expires those objects at `PG_BACKUP_RETENTION_DAYS - 1` days. The rule is per bucket, so run it from one server, and again whenever the value changes. Keep `PG_BACKUP_RETENTION_DAYS` the same on all servers. Other objects in the bucket aren't touched.
- Restore: `bin/postgres-restore.sh <timestamp>`. This takes `<timestamp>.tgz` or an extracted `<timestamp>/` dir in the backup dir. If you restore from R2, download `postgres/<timestamp>_<server>.tgz` from the `backup` bucket into the backup dir as `<timestamp>.tgz` first.

## Day to day

The make targets are listed in [Commands](architecture.md#commands).

Logs live in the systemd journal and are deleted after `LOG_RETENTION_DAYS` (2–30). `make logs` and `docker logs` read them back. Directly: `journalctl CONTAINER_NAME=<container> --since -1h`. Cron jobs pipe their output to `systemd-cat -t <job>`, so read them with `journalctl -t <job>`. After changing `LOG_RETENTION_DAYS`, rerun `bin/setup-host.sh`.

## Local databases (devcontainer)

The devcontainer can run PostgreSQL and MySQL next to the `app` container, at the servers' versions, for testing scripts like `bin/postgres-backup.sh` and `bin/postgres-restore.sh`. They're off unless you ask for them.

- **Setup:** copy `.devcontainer/.env.example` to `.devcontainer/.env`. The file is required (it's gitignored), and its `DATABASE_POSTGRES_VERSION` and `SNIPPETBOX_MYSQL_VERSION` must be set even when the databases are off.
- **On/off:** set `COMPOSE_PROFILES` in `.devcontainer/.env` to `postgres`, `mysql`, `postgres,mysql` or nothing, then rebuild the container. If a database you removed keeps running, stop it from the host: `docker compose -f .devcontainer/compose.yml --profile <name> stop <name>`.
- **Connecting:** `psql`, `pg_dump` and `pg_restore` reach the `postgres` service with no flags (`PGHOST`/`PGUSER`/`PGPASSWORD` are set). `mysql` and `mysqldump` reach the `mysql` service as root (`~/.my.cnf`). The credentials are dev-only (`postgres`/`postgres`, root `mysql`, `snippetbox`/`snippetbox`). No ports are published to the host.
- **Clients:** `.devcontainer/install.sh` (the `postCreateCommand`) installs `postgresql-client-<major>` from PGDG (Debian's is older, and `pg_dump` refuses a newer server) and `mariadb-client`.
- **docker shim:** there's no docker in the devcontainer. `install.sh` links `.devcontainer/bin/docker` as `docker`. It runs `docker compose … exec [-T] <service> <cmd>` locally against that service and refuses everything else, so the backup and restore scripts run unchanged. Nothing else in `bin/` works here, and of the Makefile only `make lint` does.
- **R2 uploads are real:** if wrangler is logged in here, `bin/postgres-backup.sh` uploads to the shared `backup` bucket, as `postgres/<timestamp>_$SERVER_HOSTNAME.tgz`. To test without uploading, take wrangler off `PATH`: `PATH="$(tr ':' '\n' <<<"$PATH" | grep -v nvm | paste -sd:)" NVM_DIR=/nonexistent bin/postgres-backup.sh`. The script then keeps the local `.tgz` and exits 1 at the upload step.
- **Script `.env`:** the repo-root `.env` needs `SERVER_HOSTNAME` and `PG_BACKUP_RETENTION_DAYS`. Backups go to `./backups/` (gitignored) unless `PG_BACKUP_BACKUP_DIR` says otherwise.
- **Reset data:** from the host, `docker compose -f .devcontainer/compose.yml --profile postgres --profile mysql down -v` removes the `postgres-data` and `mysql-data` volumes. It also removes the shell history, Claude config and Cloudflare (`cf`) config volumes, so to reset only one database, remove its volume by name (`docker volume ls | grep -- -data`).

## Devcontainer images

See [Devcontainer images](architecture.md#devcontainer-images).
