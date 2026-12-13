# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

What's in the repo, and how it fits together, is in docs/architecture.md, imported here:

@docs/architecture.md

## Docs

- [docs/architecture.md](docs/architecture.md): what's here (imported above)
- [docs/operations.md](docs/operations.md): runbooks (bootstrap a server, add a service or vhost, update images, deploy ephemeral-web, afonsodev-api events, certificates, backup/restore, logs, local databases)
- [docs/decisions.md](docs/decisions.md): decision log, i.e. why things are the way they are. Read it before changing something that looks odd
- [docker/images/devcontainers/README.md](docker/images/devcontainers/README.md): using the devcontainer images
- [README.md](README.md): landing page, links only
- [CLAUDE.md](CLAUDE.md): project rules and conventions

### Where each fact lives

| Kind of fact                                                                                                                                            | Home                                    |
| ------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------- |
| What's here: hosts, environments, services, nginx layout and behavior, observability, make targets, scripts, env vars, devcontainer images              | `docs/architecture.md`                  |
| How to do things, and the facts of what those procedures run: certificates, backups, logs, ephemeral-web deploys, afonsodev-api events, local databases | `docs/operations.md`                    |
| Rules and conventions for changing the repo                                                                                                             | `CLAUDE.md`                             |
| Why something is the way it is, and what changed when                                                                                                   | `docs/decisions.md`                     |
| Using the devcontainer images                                                                                                                           | `docker/images/devcontainers/README.md` |

### Editing docs

- Every doc except `docs/decisions.md` is a spec: it describes the current state only. When something changes, edit the sentence that's now wrong, in place. Never add changelog-style text to a spec: no "Update:", "(changed on …)", "now", "no longer", "used to", "since #123", and no history sections.
- History and reasons go in `docs/decisions.md`. When you make a non-obvious choice someone could undo by mistake, add an entry in the same commit (newest first, format in the file's header).
- Never edit or delete an old decision's text. When a newer decision replaces it, or part of it, add the `**Superseded YYYY-MM-DD**` marker the file's header describes.
- Each fact lives in one place. Before adding one, find its home in the table above and grep the docs for it: if it's already written down, edit it there. Elsewhere, link to it instead of copying it. A one-line index entry with a link, like the scripts list, is fine.
- When a doc and the code disagree, don't change the doc to match the code without finding out which one is wrong: sometimes the code is the bug. Ask when it isn't clear.
- Doc changes go in the same commit as the code change they describe.

## Workflow

- Work that comes from a GitHub issue goes on its own branch, named `<issue-number>-<slug>` (e.g. `1-bin-common-lib`). It reaches `main` through a pull request that says `Closes #<n>`. Don't commit it to `main` directly.
- For any other work, decide each time whether it goes straight to `main` or on a branch. When unsure, ask.
- Servers deploy from `main`. If a branch touches running services, test it on oci-staging before merging.

## Devcontainer

The devcontainer has no docker, so nothing that needs it runs here (`make lint` does). Its `docker` shim only runs `docker compose exec` against the optional local PostgreSQL and MySQL, which the user turns on, so `bin/postgres-backup.sh` and `bin/postgres-restore.sh` can be tested. See [Local databases](docs/operations.md#local-databases-devcontainer).

## Conventions

### Shell scripts

Every script starts by sourcing `bin/lib/common.sh`, which sets strict mode (`set -Eeuo pipefail`), `cd`s to the repo root, sources `.env` and defines `log`/`warn`/`die`, `compose` (`docker compose -f compose.$SERVER_HOSTNAME.yml`), `require_days` (the 2–30 retention check) and `load_wrangler` (finds wrangler through nvm). So the scripts run from any directory. New scripts should use it too, not copy its parts.

Every shell file must pass `make lint`: shellcheck, plus shfmt with the style from `.editorconfig` (2 spaces, indented `case` branches). It checks every file `shfmt -f .` finds, by extension or shebang. The Lint workflow (`.github/workflows/lint.yml`) runs it on every push and PR. The tool versions are pinned in `.github/install-lint-tools.sh`, which CI and the devcontainer both use, so local results match CI. A line starting with `# shellcheck` is read as a directive, so don't start ordinary comments with that word.

### Compose services

- Production services use `{service}/compose.yml`, other environments `{service}/compose.{env}.yml`. Service names follow `<app>-<component>[-<env>]`, with no suffix for production (e.g. `afonsodev-api`, `afonsodev-api-staging`).
- Image tags come from required env vars (`${X:?}`), never `latest`.
- Every long-running service sets `security_opt: [no-new-privileges:true]`, except pgadmin (its entrypoint needs sudo).
- A service that uses PostgreSQL has `depends_on: postgres: condition: service_healthy`.
- Don't set `logging:` per service: container logs go to the systemd journal host-wide (see [Day to day](docs/operations.md#day-to-day)).
- nginx doesn't `depends_on` the services it proxies to: it resolves them at request time (see [nginx](#nginx)).
- Steps for a new service: [Add a service](docs/operations.md#add-a-service).

### nginx

- Proxy to containers via a variable (`set $upstream http://<service>:<port>; proxy_pass $upstream;`), not a literal `proxy_pass http://<service>:<port>;`, and keep upstreams as bare `http://host:port` (no URI path). Why: see the 2026-11-28 entry in [docs/decisions.md](docs/decisions.md).
- Change `X-Frame-Options` or `Referrer-Policy` for a host in the maps in `nginx.conf`, not with an `add_header` in the vhost (both would be sent).
- A vhost that serves an R2 bucket includes `snippets/proxy-r2.conf`, not `proxy.conf`, which turns caching off.
- Every vhost has its own port-80 `server` that 301s its names to HTTPS. Steps for a new vhost: [Add a vhost](docs/operations.md#add-a-vhost).
- nginx configs use 4-space indentation.
