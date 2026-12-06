# Operations

Step-by-step guides for running the servers. Everything runs by hand on the server, from the repo root (`/fns/infra`). The only CI deploy is ephemeral-web's (see [Deploy ephemeral-web](#deploy-ephemeral-web)). Every `make` target and script reads `.env` and picks `compose.$SERVER_HOSTNAME.yml`.

## Bootstrap a new server

### Before bootstrap

The bootstrap below assumes:

- Ubuntu 24.04 (OCI's image). Debian also works with `bin/setup-host.sh`, which stops on any other distro.
- An `ops` user in the groups `ops sudo users docker`. `bin/setup-host.sh` runs as `ops` (not root) and uses `sudo` where needed. The `docker` group only exists once Docker is installed: on a fresh host, run `bin/setup-host.sh`, then `sudo usermod -aG docker ops` and log in again. The script warns while `ops` isn't in the group.
- This repo cloned to `$INFRA_DIR` (currently `/fns/infra`), owned by `ops`.

TODO: document the first-time host setup that comes before this (creating `ops`, SSH access, cloning `afonsodemori/infra`).

### Steps

1. In the repo, `cp .env.<env>.example .env` and fill it in (`SERVER_HOSTNAME`, `INFRA_DIR`, `DATA_DIR`, image tags, `DATABASE_*`, `CERTBOT_*`, `PG_BACKUP_*`, `NODE_VERSION`).
2. `bin/setup-host.sh`: host packages, Docker, the journald retention drop-in (`LOG_RETENTION_DAYS`), `/etc/docker/daemon.json` (container logs to the journal), `~/.vimrc`, `config/profile` (sourced from `~/.bashrc`), node (`NODE_VERSION`, via nvm) with `wrangler@latest` and `cf`, data directories (`$DATA_DIR/nginx/dist`, owned by `ops`, and the apps' own), and the crontab (through `bin/install-crontab.sh`, `config/crontab.$SERVER_HOSTNAME`: cert renewal + backups). Safe to rerun; rerun it to update wrangler and cf. Until steps 4 and 5 are done, the scheduled jobs fail and log to the journal (`journalctl -t certbot`, `journalctl -t postgres-backup`).
3. Symlink this server's vhosts from `docker/nginx/sites-available/` into `docker/nginx/sites-enabled/`.
4. Issue certificates (see below), then `make up`.
5. `wrangler login` (once per host; the backups upload to R2 with it).

After editing `config/crontab.$SERVER_HOSTNAME`, run `bin/install-crontab.sh` on its own (or rerun `bin/setup-host.sh`).

## Add a service

1. Create `docker/compose/<service>/compose.yml` (production) or `compose.<env>.yml`. Follow the conventions in [CLAUDE.md](../CLAUDE.md): `<app>-<component>[-<env>]` naming, a pinned tag from a required env var (`${X:?}`), `security_opt: [no-new-privileges:true]`, and `depends_on: database: condition: service_healthy` if it uses PostgreSQL.
2. Add an `include:` entry to the relevant `compose.<env>.yml` files, and add the new env vars to the matching `.env.<env>.example`.
3. If it needs a public hostname, add a vhost (below).
4. `make up`.

## Add a vhost

1. Create `docker/nginx/sites-available/<name>.conf`. Proxy through a variable: `set $upstream http://<service>:<port>; proxy_pass $upstream;` (see [decisions.md](decisions.md)). Include `snippets/ssl-common.conf` and `snippets/proxy.conf` (a vhost that serves an R2 bucket uses `snippets/proxy-r2.conf` instead, as `static.afonso.dev` in `afonsodev.conf` does). Add a second `server` on port 80 (`listen 80; listen [::]:80;`) with the same names that does `return 301 https://<name>$request_uri;` (`$host` when it lists several names). For an apex domain, add a separate `www.<name>` `server` on ports 80 and 443 (same certificate) that 301s to `https://<name>`. Unknown hosts on port 80 get nothing (see [decisions.md](decisions.md)). Indent with 4 spaces.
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

1. Cloudflare: `ephemeral.staging.afonso.dev`, `staging.fns.fyi` and `ephemeralusercontent.staging.demori.xyz` point to the server (proxied, behind Zero Trust). `CERTBOT_CLOUDFLARE_API_TOKEN` needs DNS edit on the `fns.fyi` and `demori.xyz` zones too.
2. `git pull`, then add the `# ephemeral-web-staging` block from `.env.oci-staging.example` to `.env`: `EPHEMERAL_WEB_STAGING_TAG=<tag>` (any tag from ephemeral-web's **Build image** run), and the public base URLs `EPHEMERAL_WEB_STAGING_APP_URL=https://ephemeral.staging.afonso.dev`, `EPHEMERAL_WEB_STAGING_SHORT_URL=https://staging.fns.fyi`, `EPHEMERAL_WEB_STAGING_CONTENT_URL=https://ephemeralusercontent.staging.demori.xyz`. Then the app settings: `EPHEMERAL_WEB_STAGING_APP_SECRET` (`openssl rand -base64 32`, its own value per environment; it seals the session cookie, so changing it signs everyone out), `EPHEMERAL_WEB_STAGING_OAUTH_GOOGLE_CLIENT_ID` and `EPHEMERAL_WEB_STAGING_OAUTH_GOOGLE_CLIENT_SECRET` (the staging Google OAuth client). Optionally `EPHEMERAL_WEB_STAGING_ADMIN_USERS` (comma-separated `provider:id` entries such as `google:<sub>`): you can fill it after your first sign-in, as ephemeral-web's `docs/operations.md` (Admins) explains, then `make up`. Optionally the abuse report email settings `EPHEMERAL_WEB_STAGING_EMAIL_API_KEY`, `EPHEMERAL_WEB_STAGING_EMAIL_FROM` and `EPHEMERAL_WEB_STAGING_ABUSE_NOTIFY_TO`: without the key, reports are stored and the email is only logged.
3. `bin/setup-host.sh`: creates `$DATA_DIR/ephemeral-web-staging`, owned by uid 1000 (the image's `node` user), and gives back to uid 1000 any file in it owned by someone else. Rerun it if the app logs `SQLITE_READONLY`.
4. `bin/certbot.sh new -d ephemeral.staging.afonso.dev -d staging.fns.fyi -d ephemeralusercontent.staging.demori.xyz` (one certificate, named after the first domain).
5. `ln -s ../sites-available/ephemeral-staging.conf docker/nginx/sites-enabled/`, then `make up`.
6. Deploy key, one per environment and used for nothing else. On your machine: `ssh-keygen -t ed25519 -N '' -C github-deploy-ephemeral-staging -f ephemeral-staging`. Append the public key to `~ops/.ssh/authorized_keys`, locked to the script:

   ```text
   command="/fns/infra/bin/deploy-ephemeral-web.sh",restrict ssh-ed25519 AAAA... github-deploy-ephemeral-staging
   ```

   Then fill ephemeral-web's `staging` GitHub Environment secrets (`DEPLOY_HOST`, `DEPLOY_PORT`, `DEPLOY_USER=ops`, `DEPLOY_SSH_KEY`, `DEPLOY_KNOWN_HOSTS`, see its `docs/deployment.md`) and delete the local private key. The SSH port must be reachable from GitHub-hosted runners.
7. Test without GitHub: `ssh -i ephemeral-staging ops@<host> <tag>` runs the script, and `ssh -i ephemeral-staging ops@<host>` (no tag) must fail with "Invalid tag".

### One-time setup (oci-prod)

Same as staging, with the production names. Production isn't behind Zero Trust, and the Deploy workflow only accepts `main-*` tags there.

1. Cloudflare: `ephemeral.afonso.dev`, `fns.fyi` and `ephemeralusercontent.demori.xyz` point to the server, DNS only (not proxied): production doesn't go through Cloudflare's proxy. Certificates still use Cloudflare DNS-01. The OCI security list must allow TCP 80 and 443 from 0.0.0.0/0 (and `::/0`), not only Cloudflare's ranges.
2. `git pull`, then add the `# ephemeral-web` block from `.env.oci-prod.example` to `.env`: `EPHEMERAL_WEB_TAG=<main-tag>`, `EPHEMERAL_WEB_APP_URL=https://ephemeral.afonso.dev`, `EPHEMERAL_WEB_SHORT_URL=https://fns.fyi`, `EPHEMERAL_WEB_CONTENT_URL=https://ephemeralusercontent.demori.xyz`, then `EPHEMERAL_WEB_APP_SECRET` (a new value, not staging's), the production Google OAuth client's `EPHEMERAL_WEB_OAUTH_GOOGLE_CLIENT_ID` and `EPHEMERAL_WEB_OAUTH_GOOGLE_CLIENT_SECRET`, and optionally `EPHEMERAL_WEB_ADMIN_USERS` (the same entry as staging: it comes from Google). Then the abuse report emails (required): `EPHEMERAL_WEB_EMAIL_API_KEY` (a Resend API key with sending access only), `EPHEMERAL_WEB_EMAIL_FROM` (an address on a domain verified in Resend) and `EPHEMERAL_WEB_ABUSE_NOTIFY_TO` (the operator's inbox).
3. `bin/setup-host.sh`: creates `$DATA_DIR/ephemeral-web`, owned by uid 1000, and gives back to uid 1000 any file in it owned by someone else (as on staging).
4. `bin/certbot.sh new -d ephemeral.afonso.dev -d fns.fyi -d www.fns.fyi -d ephemeralusercontent.demori.xyz`.
5. `ln -s ../sites-available/ephemeral.conf docker/nginx/sites-enabled/`, then `make up`.
6. Deploy key as in staging, named `github-deploy-ephemeral-prod`, and ephemeral-web's `production` GitHub Environment secrets.
7. Test as in staging: `ssh -i ephemeral-prod ops@<host> <main-tag>`. A tag that isn't `main-*` must fail.

To act on an abuse report (disable an item, ban a user), open the DB with the host's `sqlite3` as the container's user: `sudo -u '#1000' sqlite3 "$DATA_DIR/ephemeral-web/db.sqlite"` (`ephemeral-web-staging` on staging). Never as root or `ops`: SQLite would create `-wal`/`-shm` files the app can't open. The SQL lives in ephemeral-web's `docs/operations.md`.

TODO: `$DATA_DIR/ephemeral-web-staging` and `$DATA_DIR/ephemeral-web` (SQLite DB + uploads) aren't backed up yet. The app uses SQLite and, since ephemeral-web#67, stores uploaded files in `/data/uploads` (bytes still arriving in `/data/uploads/.partial`, no need to back those up), so the uploads will be much larger than the DB. Add a cron job (SQLite `.backup`, then the uploads, to R2). Run it through Docker (`docker compose exec`, or a throwaway container with `--user 1000`), not by reading the files as `ops`: the folder belongs to the container's uid 1000, `ops` is uid 1002 on every OCI server, and a SQLite DB in WAL mode can't be copied safely from the host anyway.

## Certificates

Handled by `bin/certbot.sh <cmd>` (Cloudflare DNS-01). Commands: `register`, `new -d <domain> [-d ...]`, `renew`, `revoke -d <domain>`, `delete`, `certificates`. After `new`/`renew` it chowns the certs to the nginx UID (65532). After `new`/`renew`/`revoke`/`delete` it runs `make nginx-reload`. Renewal runs daily from the crontab, an hour apart per server (labs, then staging, then prod; see docs/decisions.md, 2026-12-05), and logs go to the journal (`journalctl -t certbot`). Certbot's own debug log isn't kept (it lives in the throwaway container), so `new` and `renew` run with `-v` and the journal shows why a run failed.

## Backups and restore

- Backups: `bin/postgres-backup.sh` runs every 6 hours from cron. It writes `$PG_BACKUP_BACKUP_DIR/<timestamp>.tgz`, uploads it to R2 as `postgres/<timestamp>_<server>.tgz` in the `backup` bucket, and deletes local copies before they reach `PG_BACKUP_RETENTION_DAYS` (2–30) days old.
- R2 retention: `bin/r2-lifecycle.sh` sets a lifecycle rule (`postgres-retention`, prefix `postgres/`) that expires those objects at `PG_BACKUP_RETENTION_DAYS - 1` days. The rule is per bucket, so run it from one server, and again whenever the value changes. Keep `PG_BACKUP_RETENTION_DAYS` the same on all servers. Other objects in the bucket aren't touched.
- Restore: `bin/postgres-restore.sh <timestamp>`. This takes `<timestamp>.tgz` or an extracted `<timestamp>/` dir in the backup dir. If you restore from R2, download `postgres/<timestamp>_<server>.tgz` from the `backup` bucket into the backup dir as `<timestamp>.tgz` first.

## Day to day

```bash
make logs                  # follow all logs
make down / make up        # stop / start everything
make docker/force-recreate # recreate all containers
```

Logs live in the systemd journal and are deleted after `LOG_RETENTION_DAYS` (2–30). `make logs` and `docker logs` read them back. Directly: `journalctl CONTAINER_NAME=<container> --since -1h`. Cron jobs pipe their output to `systemd-cat -t <job>`, so read them with `journalctl -t <job>`. After changing `LOG_RETENTION_DAYS`, rerun `bin/setup-host.sh`.

## Local databases (devcontainer)

The devcontainer can run PostgreSQL and MySQL next to the `app` container, at the servers' versions, for testing scripts like `bin/postgres-backup.sh` and `bin/postgres-restore.sh`. They're off unless you ask for them.

- **Setup:** copy `.devcontainer/.env.example` to `.devcontainer/.env`. The file is required (it's gitignored), and its `DATABASE_POSTGRES_VERSION` and `SNIPPETBOX_MYSQL_VERSION` must be set even when the databases are off.
- **On/off:** set `COMPOSE_PROFILES` in `.devcontainer/.env` to `postgres`, `mysql`, `postgres,mysql` or nothing, then rebuild the container. If a database you removed keeps running, stop it from the host: `docker compose -f .devcontainer/compose.yml --profile <name> stop <name>`.
- **Connecting:** `psql`, `pg_dump` and `pg_restore` reach the `postgres` service with no flags (`PGHOST`/`PGUSER`/`PGPASSWORD` are set). `mysql` and `mysqldump` reach the `mysql` service as root (`~/.my.cnf`). The credentials are dev-only (`postgres`/`postgres`, root `mysql`, `snippetbox`/`snippetbox`). No ports are published to the host.
- **Clients:** `.devcontainer/install.sh` (the `postCreateCommand`) installs `postgresql-client-<major>` from PGDG (Debian's is older, and `pg_dump` refuses a newer server) and `mariadb-client`.
- **docker shim:** there's no docker in the devcontainer. `install.sh` links `.devcontainer/bin/docker` as `docker`. It runs `docker compose … exec [-T] <service> <cmd>` locally against that service and refuses everything else, so the backup and restore scripts run unchanged. Nothing else in `bin/` or the Makefile works here.
- **R2 uploads are real:** if wrangler is logged in here, `bin/postgres-backup.sh` uploads to the shared `backup` bucket, as `postgres/<timestamp>_$SERVER_HOSTNAME.tgz`. To test without uploading, take wrangler off `PATH`: `PATH="$(tr ':' '\n' <<<"$PATH" | grep -v nvm | paste -sd:)" NVM_DIR=/nonexistent bin/postgres-backup.sh`. The script then keeps the local `.tgz` and exits 1 at the upload step.
- **Script `.env`:** the repo-root `.env` needs `SERVER_HOSTNAME` and `PG_BACKUP_RETENTION_DAYS`. Backups go to `./backups/` (gitignored) unless `PG_BACKUP_BACKUP_DIR` says otherwise.
- **Reset data:** from the host, `docker compose -f .devcontainer/compose.yml --profile postgres --profile mysql down -v` removes the `postgres-data` and `mysql-data` volumes. It also removes the shell history, Claude config and Cloudflare (`cf`) config volumes, so to reset only one database, remove its volume by name (`docker volume ls | grep -- -data`).

## Devcontainer images

Built in GitHub Actions (`.github/workflows/devcontainers.yml`, manual trigger), or locally with `make devcontainers/<image>/build` (push) or `build-local`. See [docker/images/devcontainers/README.md](../docker/images/devcontainers/README.md).
