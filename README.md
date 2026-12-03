# infra

Infrastructure-as-code for managing a multi-service production environment using Docker Compose and Nginx as a reverse proxy. Supports multiple deployment targets with shared service definitions.

Service status at: <https://status.afonso.dev>

Runbooks are in [docs/operations.md](docs/operations.md), and the reasons behind non-obvious choices are in [docs/decisions.md](docs/decisions.md).

## Environments

| Compose file              | Target                  | Services                                                  |
| ------------------------- | ----------------------- | --------------------------------------------------------- |
| `compose.oci-prod.yml`    | Oracle Cloud Production | afonsodev, ephemeral, jrbaena, meteosaucana, psono        |
| `compose.oci-staging.yml` | Oracle Cloud Staging    | afonsodev-staging, ephemeral-staging, pgadmin, snippetbox |
| `compose.oci-labs.yml`    | Oracle Cloud Labs       | uptime-kuma, vpn                                          |

Every environment also runs nginx, PostgreSQL and (on demand) Certbot. The top-level files only list `include:` entries; every service, nginx included, is defined under `docker/compose/`.

## Setup

1. Copy the example env file for your target environment:

   ```bash
   cp .env.oci-prod.example .env       # or .env.oci-staging.example, etc.
   ```

2. Fill in the required values in `.env`. At minimum:
   - `SERVER_HOSTNAME` — must match one of the environment names above (e.g. `oci-prod`)
   - `INFRA_DIR`, `DATA_DIR` — host paths for config and data
   - `NODE_VERSION` — Node major for wrangler (e.g. `24`), installed by `bin/setup-host.sh`
   - `LOG_RETENTION_DAYS` — days (2–30) logs are kept, applied by `bin/setup-host.sh`
   - `NGINX_VERSION` — nginx image tag
   - `CERTBOT_VERSION` — certbot/dns-cloudflare image tag
   - Image tags for the environment's services (e.g. `PSONO_TAG`, `KUMA_TAG`, `VPN_TAG`). None default to `latest`.
   - `DATABASE_POSTGRES_PASSWORD`, `DATABASE_POSTGRES_VERSION`

3. Set up the host (packages, Docker, config files, node + wrangler, data directories, and the crontab from `config/crontab.$SERVER_HOSTNAME`). Safe to rerun:

   ```bash
   bin/setup-host.sh
   ```

4. Symlink the vhosts this server should serve from `docker/nginx/sites-available/` into `docker/nginx/sites-enabled/`.

## Common Commands

All commands require `SERVER_HOSTNAME` to be set in `.env`.

```bash
make up                       # Generate nginx assets, then start all services
make down                     # Stop all services
make logs                     # Tail logs for all services
make nginx-reload             # Generate nginx assets, test config, and reload
make docker/update-images     # Pull latest images and restart
make docker/force-recreate    # Force recreate all containers
make update-nginx-assets      # Generate health.json and 404.html for nginx
```

## Architecture

### Services

Each service lives in its own folder under `docker/compose/<service>/`, next to its runtime config files (e.g. `health.json`, `entrypoint.sh`):

| File                               | Description                                       |
| ---------------------------------- | ------------------------------------------------- |
| `nginx/compose.yml`                | Nginx reverse proxy (config in `docker/nginx/`)   |
| `database/compose.yml`             | PostgreSQL (localhost:5432 only)                  |
| `jrbaena/compose.yml`              | jrbaena.com web app                               |
| `meteosaucana/compose.yml`         | meteosaucana.com web app                          |
| `afonsodev/compose{,.staging}.yml` | afonso.dev web + API                              |
| `ephemeral/compose{,.staging}.yml` | ephemeral-web: short links, pastes, files         |
| `snippetbox/compose.yml`           | Snippetbox app + temporary MySQL (localhost:3306) |
| `psono/compose.yml`                | Psono password manager                            |
| `vpn/compose.yml`                  | WireGuard Easy VPN                                |
| `pgadmin/compose.yml`              | pgAdmin database UI                               |
| `uptime-kuma/compose.yml`          | Uptime Kuma monitoring                            |
| `certbot/compose.yml`              | Certbot SSL certificates (`ondemand` profile)     |

To add a new service: create `docker/compose/<service>/compose.yml` (or `compose.<env>.yml` for per-environment variants), then add an `include:` entry to the relevant top-level compose file(s).

### Nginx Reverse Proxy

`docker/nginx/` layout:

```
nginx.conf                  Main nginx config
sites-available/            One .conf per vhost
sites-enabled/              Symlinks to enabled vhosts (mounted as conf.d, git-ignored, per server)
snippets/                   Reusable includes (security, proxy, ssl-common)
html/404.html               404 page template
```

`make update-nginx-assets` (run automatically by `up`, `nginx-reload`, `docker/update-images` and `docker/force-recreate`) renders the 404 page and generates `health.json` into `$DATA_DIR/nginx/dist/`.

To add a new vhost: create a config in `sites-available/`, symlink it in `sites-enabled/` on the server, then run `make nginx-reload`.

### SSL Certificates

Managed by Certbot via Cloudflare DNS-01 challenge. Cert data is stored in `$DATA_DIR/letsencrypt/data` (mounted read-only into nginx). Renewal runs via cron on a per-server schedule defined in `config/crontab.$SERVER_HOSTNAME`.

### Backups

`bin/postgres-backup.sh` runs from each server's crontab and writes backups to `$PG_BACKUP_BACKUP_DIR/<timestamp>.tgz`. It uploads each one to R2 and deletes local copies before they reach `$PG_BACKUP_RETENTION_DAYS` (2–30) days old. `bin/r2-lifecycle.sh` (run once, from one server) makes R2 expire them too. Restore with `bin/postgres-restore.sh <timestamp>`.

### Observability

- **Uptime Kuma** — service uptime monitoring dashboard
- **Health checks** — `/health.json` served by nginx per server

## Utility Scripts

```bash
bin/postgres-backup.sh               # Back up PostgreSQL
bin/postgres-restore.sh <timestamp>  # Restore a PostgreSQL backup
bin/r2-lifecycle.sh                  # Expire R2 backups (postgres/) after PG_BACKUP_RETENTION_DAYS
bin/certbot.sh <cmd>                 # Run certbot (e.g. renew), then reload nginx
bin/update-nginx-assets.sh    # Generate nginx health.json and 404.html
bin/install-crontab.sh               # Install crontab from config/crontab.$SERVER_HOSTNAME
bin/setup-host.sh                    # Set up the host: packages, Docker, config, node + wrangler, data dirs, crontab
bin/deploy-ephemeral-web.sh <tag>    # Deploy an ephemeral-web image tag (see docs/operations.md)
```

## Devcontainer Images

Custom base images are defined in `docker/images/devcontainers/` and published to `ghcr.io/afonsodemori/devcontainers/` via GitHub Actions.

| Image       | Base      | Make target                          |
| ----------- | --------- | ------------------------------------ |
| `debian-13` | Debian 13 | `make devcontainers/debian-13/build` |
| `go-1-27`   | debian-13 | `make devcontainers/go-1-27/build`   |
| `node-24`   | debian-13 | `make devcontainers/node-24/build`   |

The workflow (`.github/workflows/devcontainers.yml`) is manually triggered and supports building individual images or all at once.

See [`docker/images/devcontainers/README.md`](docker/images/devcontainers/README.md) for usage, including the optional volumes for persisting shell history and Claude Code config.

## License

[MIT](LICENSE)
