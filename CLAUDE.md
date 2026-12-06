# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

Infrastructure-as-code repository for managing a multi-service production environment using Docker Compose and Nginx as a reverse proxy. Supports multiple deployment targets (Oracle Cloud) with shared service definitions.

Hosts run Ubuntu 24.04 on OCI. The devcontainer images are Debian 13.

The devcontainer has no docker. Optional PostgreSQL and MySQL services run next to it (`COMPOSE_PROFILES` in `.devcontainer/.env`, enabled by the user with a rebuild), and a `docker` shim (`.devcontainer/bin/docker`) runs `docker compose exec` against them, so `bin/postgres-backup.sh` and `bin/postgres-restore.sh` can be tested locally. See "Local databases" in [docs/operations.md](docs/operations.md).

## Docs

- [docs/operations.md](docs/operations.md): runbooks (bootstrap a server, add a service or vhost, update images, deploy ephemeral-web, certificates, backup/restore)
- [docs/decisions.md](docs/decisions.md): decision log, i.e. why things are the way they are. Read it before changing something that looks odd
- [CLAUDE.md](CLAUDE.md): project rules and conventions

When you make a non-obvious choice someone could undo by mistake, add an entry to `docs/decisions.md` in the same commit.

## Workflow

- Work that comes from a GitHub issue goes on its own branch, named `<issue-number>-<slug>` (e.g. `1-bin-common-lib`). It reaches `main` through a pull request that says `Closes #<n>`. Don't commit it to `main` directly.
- For any other work, decide each time whether it goes straight to `main` or on a branch. When unsure, ask.
- Servers deploy from `main`. If a branch touches running services, test it on oci-staging before merging.

## Common Commands

All commands require `SERVER_HOSTNAME` to be set in `.env` (e.g., `oci-prod`, `oci-staging`, `oci-labs`). The Makefile selects `compose.$(SERVER_HOSTNAME).yml` automatically.

```bash
make up                        # Generate nginx assets, start all services, then test and reload nginx
make down                      # Stop all services
make logs                      # Tail logs for all services
make nginx-reload              # Generate nginx assets, test config, and reload
make docker/update-images      # Pull latest images (incl. ondemand profile), restart and reload nginx
make docker/force-recreate     # Force recreate all containers
make update-nginx-assets       # Generate health.json and 404.html into $DATA_DIR/nginx/dist
make lint                      # shellcheck + shfmt -d on every shell file (no .env needed)
```

### Devcontainer Image Builds

```bash
make devcontainers/debian-13/build        # Build and push Debian 13 image
make devcontainers/go-1-27/build          # Build and push Go 1.27 image
make devcontainers/node-24/build          # Build and push Node.js 24 image
make devcontainers/debian-13/build-local  # Build locally without pushing
make devcontainers/go-1-27/build-local    # Build locally without pushing
make devcontainers/node-24/build-local    # Build locally without pushing
```

### Utility Scripts

```bash
bin/postgres-backup.sh                # Back up PostgreSQL into $PG_BACKUP_BACKUP_DIR/<timestamp>.tgz
bin/postgres-restore.sh <timestamp>   # Restore a PostgreSQL backup
bin/r2-lifecycle.sh                   # Expire R2 backups (postgres/) after PG_BACKUP_RETENTION_DAYS; run by hand from one server
bin/certbot.sh <cmd>                  # Run certbot (new/renew/revoke/delete reload nginx)
bin/update-nginx-assets.sh     # Generate nginx assets (used by make update-nginx-assets)
bin/install-crontab.sh                # Install crontab from config/crontab.$SERVER_HOSTNAME
bin/setup-host.sh                     # Set up the host: packages, Docker, config, node + wrangler + cf, data dirs, crontab
bin/deploy-ephemeral-web.sh <tag>     # Deploy an ephemeral-web image tag (SSH forced command of its Deploy workflow)
```

Every script starts by sourcing `bin/lib/common.sh`, which sets strict mode (`set -Eeuo pipefail`), `cd`s to the repo root, sources `.env` and defines `log`/`warn`/`die`, `compose` (`docker compose -f compose.$SERVER_HOSTNAME.yml`), `require_days` (the 2–30 retention check) and `load_wrangler` (finds wrangler through nvm). So the scripts run from any directory. New scripts should use it too, not copy its parts.

Every shell file must pass `make lint`: shellcheck, plus shfmt with the style from `.editorconfig` (2 spaces, indented `case` branches). It checks every file `shfmt -f .` finds, by extension or shebang. The Lint workflow (`.github/workflows/lint.yml`) runs it on every push and PR. The tool versions are pinned in `.github/install-lint-tools.sh`, which CI and the devcontainer both use, so local results match CI. A line starting with `# shellcheck` is read as a directive, so don't start ordinary comments with that word.

## Architecture

### Deployment Environments

Each environment has a top-level compose file that wires everything together:

| File                      | Environment             | Included services                                         |
| ------------------------- | ----------------------- | --------------------------------------------------------- |
| `compose.oci-prod.yml`    | Oracle Cloud Production | afonsodev, ephemeral, jrbaena, meteosaucana, psono        |
| `compose.oci-staging.yml` | Oracle Cloud Staging    | afonsodev-staging, ephemeral-staging, pgadmin, snippetbox |
| `compose.oci-labs.yml`    | Oracle Cloud Labs       | uptime-kuma, vpn                                          |

Every environment also includes `nginx`, `database` and `certbot`.

These files contain only Docker Compose `include:` entries that pull in service definitions from `docker/compose/`. nginx doesn't `depends_on` its upstreams (it resolves them at request time, see below). In labs the vpn service also joins the `default` network, so nginx reaches it there.

### Service Definitions

Each service lives in its own folder under `docker/compose/<service>/`, together with its runtime config files (e.g. `pgadmin/health.json` and `certbot/entrypoint.sh`). Relative paths in a service's compose file resolve against that folder.

- `nginx/compose.yml` — Nginx reverse proxy, shared by all environments (its config lives in `docker/nginx/`)
- `database/compose.yml` — PostgreSQL (host-bound to localhost:5432 only), with a `pg_isready` healthcheck. Its clients use `depends_on` with `condition: service_healthy`
- `{service}/compose.yml` (production) and `{service}/compose.{env}.yml` (other environments) — Application services (afonsodev, ephemeral, jrbaena, meteosaucana). Service names follow `<app>-<component>[-<env>]`, with no suffix for production (e.g. `afonsodev-api`, `afonsodev-api-staging`)
- `snippetbox/compose.yml` — Snippetbox app plus a temporary MySQL container (localhost:3306), pending migration to PostgreSQL
- `{tool}/compose.yml` — Tools (psono, certbot, pgadmin, vpn, uptime-kuma)

Certbot uses the `ondemand` profile, so `make up` does not start it. It runs through `bin/certbot.sh`.

Every long-running service sets `security_opt: [no-new-privileges:true]`, except pgadmin (its entrypoint needs sudo). Image tags come from required env vars (`${X:?}`), never `latest`. Container logs go to the systemd journal (`/etc/docker/daemon.json`, `log-driver: journald`), set host-wide by `bin/setup-host.sh`, not per service. The journal keeps entries for at most `LOG_RETENTION_DAYS` (drop-in rendered from `config/journald-retention.conf`).

Adding a new service means creating `docker/compose/<service>/compose.yml` (or `compose.<env>.yml`) and adding an `include:` entry to the relevant top-level compose file(s). Full steps are in [docs/operations.md](docs/operations.md).

### Nginx Reverse Proxy

`docker/nginx/` contains:

- `nginx.conf` — Main config
- `sites-available/` — One `.conf` per vhost/application
- `sites-enabled/` — Symlinks to enabled sites (mounted as `conf.d`). Git ignores its contents, so each server keeps its own symlinks.
- `snippets/security.conf`, `proxy.conf`, `ssl-common.conf`, `real-ip-cloudflare.conf` — Reusable includes
- `X-Frame-Options` and `Referrer-Policy` (sent by `security.conf`) come from the `$x_frame_options` and `$referrer_policy` maps in `nginx.conf`: `DENY` and `strict-origin-when-cross-origin` unless the host is listed. An empty value sends no header (ephemeral-web's user-content hosts send their own). Change it there, not with an `add_header` in the vhost (both would be sent)
- `snippets/proxy-r2.conf` — For the `static.*` hosts: proxies an R2 bucket's public URL and caches it (tmpfs at `/var/cache/nginx/static`). Use it instead of `proxy.conf`, which turns caching off
- `html/404.html` — 404 template (`{HOSTNAME}` placeholder)

`make update-nginx-assets` renders `404.html` and generates `health.json` into `$DATA_DIR/nginx/dist/` on the host (no container, no sudo: `bin/setup-host.sh` gives that directory to the ops user). nginx mounts the whole directory as its html root.

To add a new vhost: create in `sites-available/` (with its own port-80 `server` that 301s its names to HTTPS: `default.conf` closes unknown hosts on port 80 with 444), symlink in `sites-enabled/` on the server, run `make nginx-reload`. nginx configs use 4-space indentation.

Proxy to containers via a variable (`set $upstream http://<service>:<port>; proxy_pass $upstream;`), not a literal `proxy_pass http://<service>:<port>;`, and keep upstreams as bare `http://host:port` (no URI path). Why: see the 2026-11-28 entry in [docs/decisions.md](docs/decisions.md).

### SSL Certificates

Managed by Certbot via Cloudflare DNS-01 challenge. Cert data is stored in `$DATA_DIR/letsencrypt/data`, which is mounted read-only into nginx. Renewal runs via cron from the per-server `config/crontab.$SERVER_HOSTNAME`. It runs daily, an hour apart per server (labs, staging, prod), and the same crontab also runs a PostgreSQL backup.

### Observability

- **Uptime Kuma** — Service uptime monitoring
- **Health checks** — `/health.json` served by nginx per server. pgadmin, psono and uptime-kuma also have their own `health.json`. ephemeral-web's hosts proxy `/health.json` to the app, which serves its own (also its container healthcheck).

### Devcontainer Images

Custom base images defined in `docker/images/devcontainers/`:

- `debian/debian-13/` — Base Debian 13 image
- `golang/go-1-27/` — Go development image (extends debian-13)
- `node/node-24/` — Node.js development image (extends debian-13)

Built and pushed to `ghcr.io/afonsodemori/devcontainers/` via GitHub Actions (`.github/workflows/devcontainers.yml`). The workflow is manually triggered and supports building individual images or all at once.

### Environment Variables

Copy the relevant `.env.{environment}.example` (e.g. `.env.oci-prod.example`) to `.env` and fill in values. Key variables:

- `SERVER_HOSTNAME` — Controls which top-level compose file and crontab are used
- `INFRA_DIR`, `DATA_DIR` — Host path configuration
- `NGINX_VERSION` — Nginx container image tag
- `CERTBOT_*` — Image version, Cloudflare API token, email and propagation delay for DNS-01 renewal
- `PSONO_TAG`, `KUMA_TAG`, `VPN_TAG` — Required image tags for psono, uptime-kuma and wg-easy
- `EPHEMERAL_WEB_[STAGING_]TAG` — ephemeral-web image tag (`STAGING_` on oci-staging only, same for the variables below). `bin/deploy-ephemeral-web.sh` rewrites it on each deploy, so don't bump it by hand
- `EPHEMERAL_WEB_[STAGING_]{APP,SHORT,CONTENT}_URL` — ephemeral-web's public base URLs, passed to the app as `NUXT_PUBLIC_*`
- `EPHEMERAL_WEB_[STAGING_]{APP_SECRET,OAUTH_GOOGLE_CLIENT_ID,OAUTH_GOOGLE_CLIENT_SECRET,ADMIN_USERS}` — ephemeral-web's session secret, Google OAuth client and admins (`provider:id` entries, optional), passed as `NUXT_*`. Own values per environment
- `EPHEMERAL_WEB_[STAGING_]{EMAIL_API_KEY,EMAIL_FROM,ABUSE_NOTIFY_TO}` — ephemeral-web's abuse report emails (Resend), passed as `NUXT_*`. Required in production, optional on staging (without the key the app only logs them)
- `DATABASE_POSTGRES_PASSWORD`, `DATABASE_POSTGRES_VERSION` — Shared database
- `NODE_VERSION` — Node major that `bin/setup-host.sh` installs via nvm for wrangler (R2 backup uploads)
- `LOG_RETENTION_DAYS` — Days (2–30) the journal keeps container, cron and host logs. Applied by `bin/setup-host.sh`
- `PG_BACKUP_*` — Backup directory, retention days (required, 2–30) and compose service for `bin/postgres-backup.sh`
