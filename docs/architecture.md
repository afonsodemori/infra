# Architecture

What's in this repo and how it fits together. Procedures are in [operations.md](operations.md), the reasons behind non-obvious choices in [decisions.md](decisions.md), and the rules for changing things in [CLAUDE.md](../CLAUDE.md).

## Hosts and environments

The servers are Ubuntu 24.04 hosts on Oracle Cloud (OCI). Each runs one environment, picked by `SERVER_HOSTNAME` in its `.env`:

| Compose file              | Environment             | Included services                                         |
| ------------------------- | ----------------------- | --------------------------------------------------------- |
| `compose.oci-prod.yml`    | Oracle Cloud Production | afonsodev, ephemeral, jrbaena, meteosaucana, psono        |
| `compose.oci-staging.yml` | Oracle Cloud Staging    | afonsodev-staging, ephemeral-staging, pgadmin, snippetbox |
| `compose.oci-labs.yml`    | Oracle Cloud Labs       | uptime-kuma, vpn                                          |

Every environment also includes `nginx`, `database` and `certbot`. The top-level files contain only `include:` entries that pull in service definitions from `docker/compose/`. nginx doesn't `depends_on` its upstreams: it resolves them at request time. In labs the vpn service also joins the `default` network, so nginx reaches it there.

## Services

Each service lives in its own folder under `docker/compose/<service>/`, together with its runtime config files (e.g. `pgadmin/health.json` and `certbot/entrypoint.sh`). Relative paths in a service's compose file resolve against that folder.

| File                               | Description                                                                                                                        |
| ---------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| `nginx/compose.yml`                | Nginx reverse proxy, shared by all environments (config in `docker/nginx/`)                                                        |
| `database/compose.yml`             | PostgreSQL, service `postgres`, bound to 127.0.0.1:5432 only, `pg_isready` healthcheck                                             |
| `afonsodev/compose{,.staging}.yml` | afonso.dev API, with its [events](operations.md#afonsodev-api-events) registry and DB, and the website (afonsodev-web)               |
| `ephemeral/compose{,.staging}.yml` | ephemeral-web: short links, pastes, files                                                                                          |
| `jrbaena/compose.yml`              | jrbaena.com web app                                                                                                                |
| `meteosaucana/compose.yml`         | meteosaucana.es web app                                                                                                            |
| `snippetbox/compose.yml`           | Snippetbox app plus a temporary MySQL (127.0.0.1:3306), pending migration to PostgreSQL                                            |
| `psono/compose.yml`                | Psono password manager                                                                                                             |
| `pgadmin/compose.yml`              | pgAdmin database UI                                                                                                                |
| `uptime-kuma/compose.yml`          | Uptime Kuma monitoring                                                                                                             |
| `vpn/compose.yml`                  | WireGuard Easy VPN                                                                                                                 |
| `certbot/compose.yml`              | Certbot, in the `ondemand` profile: `make up` doesn't start it, `bin/certbot.sh` runs it                                           |

## nginx

`docker/nginx/` contains:

- `nginx.conf`: main config
- `sites-available/`: one `.conf` per vhost/application
- `sites-enabled/`: symlinks to the enabled vhosts, mounted as `conf.d`. Git ignores its contents, so each server keeps its own symlinks
- `snippets/`: reusable includes:
  - `ssl-common.conf` (includes `security.conf`), `security.conf` and `proxy.conf`
  - `real-ip-cloudflare.conf`: restores the visitor's IP on hosts proxied by Cloudflare
  - `proxy-r2.conf`: for the `static.*` hosts. Proxies an R2 bucket's public URL and caches it (tmpfs at `/var/cache/nginx/static`)
- `html/404.html`: 404 template (`{HOSTNAME}` placeholder)

`X-Frame-Options` and `Referrer-Policy` (sent by `security.conf`) come from the `$x_frame_options` and `$referrer_policy` maps in `nginx.conf`: `DENY` and `strict-origin-when-cross-origin` unless the host is listed. An empty value sends no header (ephemeral-web's user-content hosts send their own).

`sites-available/default.conf` answers what no vhost claims: unknown hosts on port 80 get 444 (the connection is closed without a response), and TLS handshakes with an unknown or missing SNI are refused. The servers' own names (`oci-{prod,staging,labs}.afonso.dev`) serve the server-level `/health.json` and the 404 page.

`make update-nginx-assets` renders `404.html` and generates `health.json` into `$DATA_DIR/nginx/dist/` on the host (no container, no sudo: `bin/setup-host.sh` gives that directory to the ops user). nginx mounts the whole directory as its html root. `make up`, `nginx-reload`, `docker/update-images` and `docker/force-recreate` run it first.

## Certificates, backups and logs

Described in operations.md, where they're run: [Certificates](operations.md#certificates), [Backups and restore](operations.md#backups-and-restore), and logs in [Day to day](operations.md#day-to-day).

## Observability

- **Uptime Kuma** (labs): service uptime monitoring and the public status page
- **Health checks**: each server's `/health.json`, served on its own name (see [nginx](#nginx)). pgadmin, psono and uptime-kuma also have their own `health.json`. ephemeral-web's hosts proxy `/health.json` to the app, which serves its own (also its container healthcheck)

## Commands

The Makefile reads `SERVER_HOSTNAME` from `.env` and uses `compose.$(SERVER_HOSTNAME).yml`. Every target but `lint` and the devcontainer builds needs it.

```bash
make up                        # Generate nginx assets, start all services, then test and reload nginx
make down                      # Stop all services
make logs                      # Follow the logs of all services
make nginx-reload              # Generate nginx assets, test the config and reload
make docker/update-images      # Pull the tags .env pins (incl. the ondemand profile), preflight nginx, restart, reload nginx
make docker/force-recreate     # Force recreate all containers
make update-nginx-assets       # Generate health.json and 404.html into $DATA_DIR/nginx/dist
make lint                      # shellcheck + shfmt -d on every shell file (no .env needed)
```

The devcontainer image targets are under [Devcontainer images](#devcontainer-images).

## Scripts

```bash
bin/postgres-backup.sh                # Back up PostgreSQL into $PG_BACKUP_BACKUP_DIR/<timestamp>.tgz and upload it to R2
bin/postgres-restore.sh <timestamp>   # Restore a PostgreSQL backup
bin/r2-lifecycle.sh                   # Make R2 expire backups (postgres/) before PG_BACKUP_RETENTION_DAYS; run by hand from one server
bin/certbot.sh <cmd>                  # Run certbot (new/renew/revoke/delete reload nginx)
bin/update-nginx-assets.sh            # Generate nginx assets (used by make update-nginx-assets)
bin/install-crontab.sh                # Install crontab from config/crontab.$SERVER_HOSTNAME
bin/setup-host.sh                     # Set up the host: packages, Docker, config, node + wrangler + cf, data dirs, crontab
bin/deploy-ephemeral-web.sh <tag>     # Deploy an ephemeral-web image tag (SSH forced command of its Deploy workflow)
```

## Environment variables

A server's `.env` starts as a copy of its `.env.<environment>.example` (see [Bootstrap a new server](operations.md#bootstrap-a-new-server)). The main variables:

- `SERVER_HOSTNAME`: `oci-prod`, `oci-staging` or `oci-labs`. Picks the top-level compose file and the crontab
- `INFRA_DIR`, `DATA_DIR`: host paths of the repo and of the data
- `NODE_VERSION`: Node major that `bin/setup-host.sh` installs via nvm for wrangler (R2 backup uploads), e.g. `24`
- `LOG_RETENTION_DAYS`: days (2–30) the journal keeps container, cron and host logs. Applied by `bin/setup-host.sh`
- `NGINX_VERSION`: nginx image tag
- `CERTBOT_*`: image tag (`CERTBOT_VERSION`), Cloudflare API token, email and propagation delay for DNS-01 renewal
- `DATABASE_POSTGRES_PASSWORD`, `DATABASE_POSTGRES_VERSION`: the shared database
- `PG_BACKUP_*`: backup directory, retention days (required, 2–30) and compose service for `bin/postgres-backup.sh`
- `PSONO_TAG`, `KUMA_TAG`, `VPN_TAG`: image tags for psono, uptime-kuma and wg-easy
- `AFONSODEV_[STAGING_]ENV`: afonsodev-api's environment, passed as `APP_ENV`: `production` on oci-prod, `staging` on oci-staging. The API refuses to start with any value but those and `development`
- `AFONSODEV_API_[STAGING_]TAG`: afonsodev-api's image tag (`STAGING_` on oci-staging only, same for the variables below)
- `AFONSODEV_API_[STAGING_]{CORS_ALLOWED_ORIGINS,TURNSTILE_SECRET_KEY,RESEND_API_KEY,CONTACT_FROM,CONTACT_TO}`: afonsodev-api's settings, passed under the same name without the prefix. `CORS_ALLOWED_ORIGINS` is comma-separated
- `AFONSODEV_WEB_[STAGING_]TAG`: afonsodev-web's image tag (`STAGING_` on oci-staging only)
- `EPHEMERAL_WEB_[STAGING_]TAG`: ephemeral-web's image tag (`STAGING_` on oci-staging only, same for the variables below). `bin/deploy-ephemeral-web.sh` rewrites it on each deploy
- `EPHEMERAL_WEB_[STAGING_]{APP,SHORT,CONTENT}_URL`: ephemeral-web's public base URLs, passed to the app as `NUXT_PUBLIC_*`
- `EPHEMERAL_WEB_[STAGING_]{APP_SECRET,OAUTH_GOOGLE_CLIENT_ID,OAUTH_GOOGLE_CLIENT_SECRET,ADMIN_USERS}`: ephemeral-web's session secret, Google OAuth client and admins, passed as `NUXT_*`
- `EPHEMERAL_WEB_[STAGING_]{EMAIL_API_KEY,EMAIL_FROM,ABUSE_NOTIFY_TO}`: ephemeral-web's abuse report emails (Resend), passed as `NUXT_*`

Which ephemeral-web variables are required, and what goes in each: [Deploy ephemeral-web](operations.md#deploy-ephemeral-web).

## Devcontainer images

Base images for devcontainers, defined in `docker/images/devcontainers/` and pushed to `ghcr.io/afonsodemori/devcontainers/`:

| Image       | Base      | Folder              |
| ----------- | --------- | ------------------- |
| `debian-13` | Debian 13 | `debian/debian-13/` |
| `go-1-27`   | debian-13 | `golang/go-1-27/`   |
| `node-24`   | debian-13 | `node/node-24/`     |

The Build Devcontainers Images workflow (`.github/workflows/devcontainers.yml`) builds and pushes them. It's started by hand, for one image or for debian-13 and the images built on it. From a machine with docker:

```bash
make devcontainers/debian-13/build        # Build and push the Debian 13 image
make devcontainers/go-1-27/build          # Build and push the Go 1.27 image
make devcontainers/node-24/build          # Build and push the Node.js 24 image
make devcontainers/debian-13/build-local  # Build locally without pushing
make devcontainers/go-1-27/build-local    # Build locally without pushing
make devcontainers/node-24/build-local    # Build locally without pushing
```

Using them, including the optional volumes for shell history and Claude Code config: [docker/images/devcontainers/README.md](../docker/images/devcontainers/README.md).
