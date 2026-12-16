# Decision log

Non-obvious choices and why they were made, newest first. Read this before "fixing" something that looks odd; it may be deliberate. Add an entry when you make a choice someone could reasonably undo by mistake.

Format: `## YYYY-MM-DD — Decision` + why + commit(s). When the reason was never written down, say so instead of guessing.

When a later decision replaces an entry, or part of one, don't edit or delete the old text. Add `**Superseded YYYY-MM-DD** by "<newer entry's title>": <what changed>.`: as the first line under the heading when the whole entry is replaced, or right after the bullet or paragraph that changed.

## 2026-12-16 — afonsodev-web is also served on `afonsodemori.com`; the other personal domains redirect to one of the two

`afonsodev-web.conf` serves afonsodev-web on `afonsodemori.com` as well as `afonso.dev`, as the production config did before 4d963cc. The other names only redirect, each from a `server` on ports 80 and 443:

- `www.afonso.dev`, `alfonso.dev`, `www.alfonso.dev`, `demori.xyz` and `www.demori.xyz` 301 to `https://afonso.dev`.
- `www.afonsodemori.com`, `afonsosilva.com` and `www.afonsosilva.com` 301 to `https://afonsodemori.com`. Why `afonsosilva.com` goes there and not to `afonso.dev` wasn't written down.
- Both redirect to a literal hostname, not `https://$host`: they also listen on 443, so `$host` would send `https://www.afonso.dev` back to itself in a loop. That's why they differ from the multi-name port-80 blocks ("HTTP and `www.` redirect only known hostnames", 2026-12-04).
- `afonsodemori.com` on port 80 shares the `afonso.dev` port-80 block, which uses `$host`, so it stays on its own name.
- All of these names use one certificate, `afonso.dev-all`, which must list all ten of them. The other `*.afonso.dev` vhosts keep the `afonso.dev` certificate. Why the separate certificate, and how it was named, wasn't written down.

## 2026-12-16 — afonsodev-web goes to production on `afonso.dev`; afonsodev's production vhosts are one file per host

afonsodev-web runs on oci-prod too (`AFONSODEV_WEB_TAG`), served on `afonso.dev`, with `www.afonso.dev` redirected to it like the other apex domains ("HTTP and `www.` redirect only known hostnames", 2026-12-04). It uses the `afonso.dev` certificate, which must cover `www.afonso.dev`.

**Superseded 2026-12-16** by "afonsodev-web is also served on `afonsodemori.com`; the other personal domains redirect to one of the two": `afonso.dev` and `www.afonso.dev` use the `afonso.dev-all` certificate.

`afonsodev.conf`, which served `api.afonso.dev` and `static.afonso.dev`, became `afonsodev-api.conf` and `afonsodev-static.conf`, and `afonso.dev` got `afonsodev-web.conf`, matching the staging split ("afonsodev's staging vhosts are one file per host", 2026-12-14). The `static_production` cache zone moved with `static.afonso.dev`. Older entries that name `afonsodev.conf` mean the file before the split.

On oci-prod, the `sites-enabled/afonsodev.conf` symlink points to a file that no longer exists, and nginx fails to load with it: replace it with symlinks to the three new files.

## 2026-12-14 — afonsodev's staging vhosts are one file per host

`afonsodev-staging.conf`, which served `api.staging.afonso.dev` and `static.staging.afonso.dev`, became `afonsodev-api-staging.conf` and `afonsodev-static-staging.conf`, and the new `staging.afonso.dev` (afonsodev-web-staging) got `afonsodev-web-staging.conf`. Each file is named after what it serves, so a server enables each host with its own symlink. The `static_staging` cache zone moved with `static.staging.afonso.dev`: a zone can be declared only once, so it can't stay in the api file too. Older entries that name `afonsodev-staging.conf` mean the file before the split. The reason for one file per host wasn't written down.

On oci-staging, the `sites-enabled/afonsodev-staging.conf` symlink points to a file that no longer exists, and nginx fails to load with it: replace it with symlinks to the three new files.

## 2026-12-13 — afonsodev-api's events registry is versioned in this repo, one file per environment; its data dirs belong to uid 65534

afonsodev-api's events (afonsodev-api#9) need `EVENTS_APPS_FILE`, a file listing the apps allowed to send events, and a writable directory for the DB at `EVENTS_DB_PATH`. oci-prod and oci-staging both get them, so changes can be tested on staging before prod.

- The registry is committed in `docker/compose/afonsodev/` and mounted read-only, not a `.env` value or a file kept only on the server. Nothing in it is secret, and a change to it should be reviewed and recorded like any other config. Both files start with no apps.
- One file per environment (`events-apps.json`, `events-apps.staging.json`), not a shared one: the apps allowed on staging aren't the ones allowed on prod.
- `EVENTS_APPS_FILE` and `EVENTS_DB_PATH` are fixed container paths in the compose files, not `.env` variables, because nothing about them differs per deployment.
- The data dirs, `$DATA_DIR/afonsodev-api` and `$DATA_DIR/afonsodev-api-staging` (named after the service, like ephemeral-web's), belong to uid 65534, the user the image runs as, for the same reason as ephemeral-web's uid 1000 ("ephemeral-web deploys through its own script, scoped to its service", 2026-12-01): don't chown them to `ops` or override the container's user.

## 2026-12-08 — Each documented fact has one home; `docs/architecture.md` holds the reference

README.md and CLAUDE.md described the same things (environments, services, nginx layout, commands, scripts, certificates, devcontainer images), and operations.md repeated the conventions and the command list. The copies had drifted: README said `meteosaucana.com`, listed three of the five nginx snippets and said `certbot.sh` reloads nginx after any command; operations.md had `depends_on: database:` (the service is `postgres`) and a backup schedule only prod follows.

- `docs/architecture.md` holds what's in the repo: environments, services, nginx, commands, scripts, env vars, devcontainer images.
- `CLAUDE.md` holds the rules and conventions, and imports `docs/architecture.md` (`@docs/architecture.md`), so agents still get the reference in context.
- `docs/operations.md` holds the procedures, and the facts of the subsystems it covers (certificates, backups, logs, ephemeral-web deploys, local databases).
- `README.md` is a landing page that only links. Don't copy the reference back into it.
- The full map of which fact lives where, and the rules for editing docs, are in CLAUDE.md ("Docs").

## 2026-12-06 — ephemeral-web's user-content hosts are on `fnsusercontent.fyi`

`ephemeralusercontent.demori.xyz` became `ephemeral.fnsusercontent.fyi`, and `ephemeralusercontent.staging.demori.xyz` became `ephemeral.staging.fnsusercontent.fyi`. `fnsusercontent.fyi` is a domain registered for this, so `demori.xyz` goes back to only redirecting to `afonso.dev`, as it did before.

The same commit rewrote the hostnames in two older entries, "Production ephemeral hosts aren't proxied by Cloudflare" (2026-12-03) and "nginx sends no `X-Frame-Options` or `Referrer-Policy` on ephemeral-web's user-content hosts" (2026-12-06). When those decisions were made, the hosts were the `demori.xyz` ones. (2df7778)

## 2026-12-06 — nginx sends no `X-Frame-Options` or `Referrer-Policy` on ephemeral-web's user-content hosts

ephemeral-web#67 serves uploaded files from `ephemeral.fnsusercontent.fyi` (and `ephemeral.staging.fnsusercontent.fyi`) with its own headers: `Referrer-Policy: no-referrer`, and `Content-Security-Policy: sandbox; default-src 'none'; frame-ancestors <app origin>`, so that only the app host can frame a file. `snippets/security.conf` added `Referrer-Policy: strict-origin-when-cross-origin` on top. When a response carries several Referrer-Policy values, browsers apply the last one, which is nginx's, so it silently weakened the app's `no-referrer`. nginx's `X-Frame-Options: DENY` would also contradict the app's `frame-ancestors`, which allows the app host to frame previews (ephemeral-web#70).

Both headers now come from `map $host` entries in `nginx.conf` (like the 2026-12-05 entry below). The content hosts map to an empty value, and nginx skips an `add_header` whose value is empty, so the app's headers are the only ones. Every other host is unchanged. `X-Content-Type-Options: nosniff` stays: the app sends the same value, so the duplicate is harmless.

## 2026-12-05 — `X-Frame-Options` comes from a `map` in `nginx.conf`, not per-vhost `add_header`

`snippets/security.conf` sends `X-Frame-Options: DENY`, and pgadmin's vhost tried to override it with its own `add_header X-Frame-Options "SAMEORIGIN"`. Both lines end up in the same `server` block (the snippet arrives through `ssl-common.conf`), and nginx sends every `add_header` at a level, so responses carried both `DENY` and `SAMEORIGIN`. Browsers treat conflicting values as `DENY`, so the override never worked. pgAdmin wants same-origin framing (it sends `SAMEORIGIN` itself).

The snippet now sends `$x_frame_options`, which a `map $host` in `nginx.conf` sets: `DENY` by default, `SAMEORIGIN` for `pgadmin.afonso.dev`. To change it for a host, add the host to the map. Don't add a second `add_header X-Frame-Options` in a vhost.

- A `map` with a default, not a `set` in the vhost: a `set` variable is empty in every other server, and nginx skips an `add_header` with an empty value, so they would lose `DENY`.
- pgadmin.conf keeps `proxy_hide_header X-Frame-Options` to drop pgAdmin's own copy of the header.

## 2026-12-05 — `static.staging.afonso.dev` also restores the visitor IP from Cloudflare

Its `server` in `afonsodev-staging.conf` includes `snippets/real-ip-cloudflare.conf`, which until then only `ephemeral-staging.conf` did (2026-12-03 entry). Like the other staging hosts, it's proxied by Cloudflare, so without the snippet `$remote_addr`, and with it the access log, would show Cloudflare edge addresses. The reason wasn't written down. (d8f84b0)

## 2026-12-05 — `server_tokens off` is set in `nginx.conf`, not in a snippet

It used to sit in `snippets/security.conf`, which only the HTTPS servers include (through `ssl-common.conf`). The port-80 redirect servers include nothing, so their 301s sent `Server: nginx/<version>` and printed the version in the error page body. Setting it at `http` level covers every server, including future vhosts. Don't move it back into a snippet.

## 2026-12-05 — `static.*` hosts are proxied and cached by nginx, not served by R2 directly

`static.afonso.dev` (oci-prod, DNS only) and `static.staging.afonso.dev` (oci-staging, proxied by Cloudflare) point to the servers. nginx fetches from the R2 buckets' public URLs (`afonsodev-static-production.afonso.dev`, `afonsodev-static-staging.afonso.dev`) and caches the responses. An R2 custom domain is always served from Cloudflare's shared edge IPs, and ISPs in Spain block those during football matches, which took the static files down with them (same cause as "Production ephemeral hosts aren't proxied by Cloudflare", 2026-12-03). Visitors now reach the server's own IP; the server still fetches from Cloudflare, but its OCI connection isn't behind those ISPs' blocks. Staging stays proxied, like the other staging hosts.

- The vhosts include `snippets/proxy-r2.conf`, not `proxy.conf`. `proxy.conf` sets `proxy_buffering off`, which disables `proxy_cache`, and `Host $host`, which R2 rejects. The upstream is still a variable (see 2026-11-28), but `https://host`, the one exception to bare `http://host:port` (still no path). `proxy_ssl_server_name on` is required: Cloudflare refuses the handshake without SNI.
- R2's certificate is verified against the host's CA bundle (`/etc/ssl/certs/ca-certificates.crt`, mounted read-only). Ubuntu keeps it current, and the bundle path inside the DHI image isn't something to rely on.
- The cache honors R2's `Cache-Control`/`Expires`. Without them, 200/301/302 are kept 30 min and 404 1 min, so a new upload shows up quickly. `Accept-Encoding` is stripped upstream, so the cache holds one uncompressed copy and nginx gzips per client. `Set-Cookie` is ignored and hidden.
- The cache is a tmpfs (`/var/cache/nginx/static`, 256 MB, mode 1777 because nginx runs as UID 65532), so a restart empties it. That's fine for a 30-minute cache, and there's no host directory to create. Each environment has its own zone (`static_production`, `static_staging`), declared at the top of its vhost file. Adding the tmpfs or the mount needs `make up` (recreate), not just a reload.
- `X-Cache-Status` is set at server level: an `add_header` inside the `location` would drop the `security.conf` headers.

## 2026-12-05 — Certificate renewal runs daily, an hour apart per server

`certbot renew` runs every day: 17:17 on labs, 18:17 on staging, 19:17 on prod. Before, each server ran it on its own days (monthly on labs, twice a month on staging, weekly on prod), spread out to avoid hitting Let's Encrypt rate limits. That spread didn't help. `certbot renew` contacts the CA only for a certificate within its renewal window, so a run with nothing due counts against no limit. Renewals are exempt from the certificates-per-domain limit, and the failed-validation limit (5 per hostname per hour) can't be reached by a job that runs once a day.

Running rarely was the real risk. A weekly job gets about 4 attempts in certbot's 30-day window, and a failed run waits a week for the next one. Let's Encrypt is shortening certificate lifetimes (64 days from February 2027, 45 days from February 2028), which shrinks that window. A bulk revocation gives a few days' notice, and certbot can only renew early if it runs often enough to notice. Let's Encrypt no longer sends expiry emails, so nothing else warns when renewals keep failing. Don't spread the runs out again to "save" rate limits.

- The minute is `:17`, not `:00`/`:30`, because Let's Encrypt asks clients to avoid the round times when everyone's cron fires.
- `bin/certbot.sh renew` chowns the certs and runs `make nginx-reload` even when nothing was renewed, so nginx reloads daily. The reload is graceful (SIGHUP), so this was accepted rather than adding a marker file to reload only after a real renewal (certbot's deploy hook runs inside its own container and can't reach nginx).

## 2026-12-04 — HTTP and `www.` redirect only known hostnames

`default.conf`'s port-80 `default_server` used to 308-redirect any request to `https://$host$request_uri`. Scanners hitting the bare IP or sending made-up `Host` headers got a redirect echoing their input back, and it confirmed there was a live web server.

- Each vhost now has its own port-80 `server` listing its names, which 301s to HTTPS. Single-name blocks redirect to the literal hostname. Blocks with several names use `$host`, which is safe because the block only matches the names it lists. `default.conf` does the same for the servers' own names (`oci-{prod,staging,labs}.afonso.dev`).
- The port-80 `default_server` returns 444: nginx closes the connection without a response.
- On 443 the `default_server` sets `ssl_reject_handshake on`. A TLS client whose SNI matches no `server` (or that sends none, e.g. the bare IP) gets its handshake refused, so no certificate goes out. The certificate used to be `afonso.dev`'s, which tied the IP to the domain for scanners (Shodan, Censys). A request that completes the handshake with a known SNI but carries an unknown `Host` also lands there and gets 444.
- The server-level `/health.json` and the branded 404 page are now served only on the servers' own names, from a named 443 block in `default.conf`. Both show `SERVER_HOSTNAME`, which scanners used to see too. Anything that probes `https://<ip>/…` or connects without SNI no longer works: use the hostname.
- 301 rather than 308: what was asked for. The only cost is that a client may retry a redirected POST as a GET, and nothing POSTs over plain HTTP.
- `www.` is stripped for the apex domains: `www.jrbaena.com`, `www.meteosaucana.es` and `www.fns.fyi` each have one `server` on ports 80 and 443 that 301s to `https://<apex>`. It uses the apex's certificate, which lists `www.<apex>` explicitly (none of them is a wildcard; `www.fns.fyi` is in the ephemeral certificate). The 443 listener is needed even though the certificate covers the name: nginx picks the `server` by name first and then uses that block's certificate, so without it `https://www.…` landed on the catch-all with the `afonso.dev` certificate.
- `jrbaena.es` and `www.jrbaena.es` only redirect: one `server` in `jrbaena.conf`, on ports 80 and 443, 301s both to `https://jrbaena.com`. It uses its own `jrbaena.es` certificate (`jrbaena.es` + `www.jrbaena.es`), not the `jrbaena.com` one.
- `meteosaucana.jrbaena.com` and `meteosaucana.jrbaena.es` only redirect, to `https://meteosaucana.es`, from two `server`s in `jrbaena.conf` (ports 80 and 443). There are two because each name uses its own domain's certificate (`jrbaena.com` and `jrbaena.es`), which must list the name explicitly.
- `www.` on deeper names (e.g. `www.api.afonso.dev`) isn't handled: a one-level wildcard like `*.afonso.dev` can't cover it, so it gets the refused handshake like any unknown name.
- A new vhost needs its own port-80 block, or plain HTTP to it gets 444.

## 2026-12-04 — ephemeral-web signs in with Google; `NUXT_ADMIN_USERS` is optional

ephemeral-web replaced GitHub login with Google (ephemeral-web#54). Its env changed from `NUXT_OAUTH_GITHUB_*` + `NUXT_ADMIN_GITHUB_IDS` to `NUXT_OAUTH_GOOGLE_*` + `NUXT_ADMIN_USERS`, so the `.env` variables became `EPHEMERAL_WEB_[STAGING_]OAUTH_GOOGLE_CLIENT_{ID,SECRET}` and `EPHEMERAL_WEB_[STAGING_]ADMIN_USERS`.

- `ADMIN_USERS` uses `:-`, not `:?`. Its entries are `google:<sub>`, and you only learn your `sub` after your first sign-in, so a required value would block the first deploy. Without it the app runs normally; admins are only exempt from the create quota.
- Images built before ephemeral-web#54 read the old GitHub variables, so with this compose they start without a login provider. Roll this out together with deploying an image that includes #54, and don't roll back past it.
- Fill the Google variables in `.env` right after `git pull` on each server: a missing `:?` variable makes every compose command on that server fail, cron's backups and certbot renewals included.

## 2026-12-03 — ephemeral-web's healthcheck uses the app's `/health.json`, and `NUXT_ENVIRONMENT` lives in compose

ephemeral-web added `/health.json` (ephemeral-web#52). It answers on every host, including `127.0.0.1:3000`, and returns 503 when the app can't query its SQLite database. `/robots.txt` only showed that Node was serving.

- The container healthcheck fetches `/health.json` instead of `/robots.txt`, so `bin/deploy-ephemeral-web.sh`'s `--wait` and rollback also catch a broken database.
- Images built before ephemeral-web#52 have no `/health.json` (404), so they never get healthy under this healthcheck. Deploy a newer tag, and don't roll back past it. If you ever must, switch the healthcheck back to `/robots.txt` for that deploy.
- `NUXT_ENVIRONMENT` (`staging` / `production`) is written as a literal in each compose file, not read from `.env`: it can't differ between servers running the same file, so a variable would only be one more thing to forget.
- The ephemeral vhosts proxy every path, so on their hosts `/health.json` is the app's. The server-level one from `bin/update-nginx-assets.sh` is served by `default.conf` on the servers' own names (`oci-{prod,staging,labs}.afonso.dev`; since 2026-12-04, see that entry).

## 2026-12-03 — Shell lint: pinned shellcheck/shfmt, files found by `shfmt -f .`

`make lint` runs shellcheck and `shfmt -d`, and the Lint workflow runs it on every push and PR (issue #4).

- shellcheck and shfmt are downloaded at pinned versions and their SHA-256 sums checked, by `.github/install-lint-tools.sh`. That script is the only place the versions live: the Lint workflow and `.devcontainer/install.sh` (into `/usr/local/bin`) both run it. Debian's packages and the runner's preinstalled shellcheck aren't used, because their versions differ and drift (the same rule as images: no `latest`). Debian's shellcheck 0.10 flagged a false SC2031 in `setup-host.sh` that 0.12.0 doesn't. The script doesn't source `bin/lib/common.sh`, because CI has no `.env`.
- The file list is `shfmt -f .`, not globs, so files without a `.sh` extension (`.devcontainer/bin/docker`) and new scripts are linted without editing the workflow. The `bashrc.d` files have no shebang, so they carry `# shellcheck shell=bash`.
- `.editorconfig` sets `switch_case_indent = true` in a `[[shell]]` section. That section is shfmt-only syntax that matches every file shfmt detects as shell, so the extensionless shim gets the same style. Indented `case` branches were already the scripts' style, so only the certbot entrypoint was reformatted. Don't turn the setting into an `[*.sh]` section: the shim would then be formatted differently.
- `.shellcheckrc` sets `source-path=SCRIPTDIR`, so `# shellcheck source=lib/common.sh` resolves from each script's own folder in CI and in editors alike.
- shellcheck's SC2337 caught `cmd | grep -q` under `pipefail`: grep exits on the first match, and if `cmd` then dies of SIGPIPE, the pipeline fails and the `if` takes the wrong branch. `r2-lifecycle.sh` and `setup-host.sh` now feed grep with `<<<` instead.

## 2026-12-03 — nginx assets are written on the host

`bin/update-nginx-assets.sh` used to start an `alpine:latest` container just to write `health.json` and `404.html`, because `$DATA_DIR/nginx/dist` was root-owned. It broke the pinned-tags rule, and the script runs from cron (`bin/certbot.sh renew` → `make nginx-reload`), where `sudo` would hang on a password prompt. Now `bin/setup-host.sh` gives the directory (and any root-owned files in it) to the ops user, and the script writes the files directly (issue #2).

- Each file is written to a temp file in the same directory, made 0644 (nginx runs as uid 65532), then `mv`'d into place, so nginx never serves a half-written file.
- nginx mounts the **directory** (`dist` → `/usr/share/nginx/html`), not the two files. A single-file bind mount pins the inode, so after an `mv` the container would keep serving the old file until it was recreated. Don't switch back to file mounts. Only `/health.json` (and `/404.html` internally) are reachable: `default.conf` returns 404 for everything else, so the temp files are never served.

## 2026-12-03 — Scripts stay in bash, with shared helpers in `bin/lib/common.sh`

The `bin/` scripts are glue around CLIs (docker compose, pg_dump, wrangler, certbot), and bash is on every Debian/Ubuntu host with no extra deps, so they weren't rewritten in another language. They had been written one at a time and their copies of the setup code had drifted: two log styles, three levels of strict mode, compose as a word-split string or an array, three copies of the 2–30 day check and two of the nvm loader. Four scripts also ran `source .env` without `cd`ing to the repo root, so they only worked from `/fns/infra` (as cron starts them). All of that now lives in `bin/lib/common.sh`. Each script sources it and stays its own entrypoint (issue #1).

- Logs use the `🤖` prefix with no timestamp, because the journal timestamps cron output.
- `.env` is sourced plainly, not with `set -a`. Scripts decide what reaches child processes: `deploy-ephemeral-web.sh` unsets its tag variable so compose reads the tag from `.env`.
- `deploy-ephemeral-web.sh` (an SSH forced command) was only switched over to the lib. Its validation, rollback and `flock` on its own file are unchanged. `env VAR=… compose` can't call a function, so the pull exports the tag in a subshell instead.
- `setup-host.sh` keeps its own nvm block (it installs nvm) inside `set +eu`/`set -eu`. It captures `wrangler whoami` before grepping, because under pipefail a non-zero exit would hide the "not logged in" warning.
- The ephemeral-web service-name `case` stays duplicated in `deploy-ephemeral-web.sh` and `setup-host.sh`. It's in only two places.
- The Makefile keeps its own `COMPOSE`, because Make can't source bash.

## 2026-12-03 — Optional databases in the devcontainer, with a docker shim

The devcontainer can run `postgres` and `mysql` services (official images, at the servers' versions) so database scripts can be tested before they reach a server.

- They're compose profiles, off unless `COMPOSE_PROFILES` in `.devcontainer/.env` turns them on. Most tasks don't need them.
- `.devcontainer/.env` is now required, because compose interpolates the image versions even for profiles that are off.
- The clients are installed by `.devcontainer/install.sh` (`postCreateCommand`), not baked into the debian-13 base image, which the node and go images and other projects share. `postgresql-client` comes from PGDG because Debian's is older than the servers' PostgreSQL, and `pg_dump` refuses a newer server.
- The scripts call `docker compose exec -T postgres …`. Rather than adding Docker-in-Docker (the devcontainer has no docker), a shim (`.devcontainer/bin/docker`) runs that one form locally against the service and refuses everything else, so a script never half-runs against the wrong thing. `install.sh` doesn't link it if a real docker exists.
- The official `postgres` image stands in for prod's `dhi.io/postgres`, which needs a registry login.

## 2026-12-03 — Production ephemeral hosts aren't proxied by Cloudflare

`ephemeral.afonso.dev`, `fns.fyi` and `ephemeral.fnsusercontent.fyi` are DNS only in Cloudflare: visitors connect to the server directly. Only staging goes through Cloudflare (Zero Trust). Cloudflare's shared edge IPs are sometimes blocked by ISPs in Spain, which makes proxied sites unreachable there, at times for hours. Serving production straight from the server takes that dependency out of the visitor's path. Staging stays proxied because it needs Cloudflare Access and has no public visitors. Certificates still use Cloudflare DNS-01, and production keeps `client_max_body_size 100M` to match staging.

nginx publishes port 80 (on every server, the compose file is shared) so plain-HTTP requests can be redirected to HTTPS (each vhost's own port-80 block since 2026-12-04, see that entry; at first a 308 catch-all in `default.conf`). Cloudflare used to do that, and short links (`fns.fyi`) are often typed or pasted without `https://`. Nothing else uses port 80: certificates come from DNS-01.

## 2026-12-03 — The ephemeral staging vhost restores the visitor IP from Cloudflare

ephemeral-web rate-limits its public abuse report form per visitor IP. The staging hosts are proxied by Cloudflare, so without help `$remote_addr` is a Cloudflare edge address and every visitor would share a handful of buckets. Production isn't proxied (entry above), so there `$remote_addr` already is the visitor.

- `snippets/real-ip-cloudflare.conf` sets `real_ip_header CF-Connecting-IP` with `set_real_ip_from` for Cloudflare's published ranges only. A request that doesn't come from Cloudflare (someone hitting the origin directly) can't pick its IP with that header. Update the ranges when Cloudflare changes them.
- Only `ephemeral-staging.conf` includes it, not `nginx.conf`: other apps keep their current behavior until someone decides otherwise. Production doesn't need it. **Superseded 2026-12-05** by "`static.staging.afonso.dev` also restores the visitor IP from Cloudflare": `afonsodev-staging.conf` includes it too.
- Side effect: the access log now records visitors' real IPs for the ephemeral staging hosts, as production always did. They still expire under `LOG_RETENTION_DAYS`, and ephemeral-web's Privacy Policy says visitor IPs are logged.
- The app reads `X-Real-IP`, which `proxy.conf` already sets to `$remote_addr`, overwriting whatever the client sent. `X-Forwarded-For` was rejected: `proxy.conf` appends to it (`$proxy_add_x_forwarded_for`), and Cloudflare appends too, so its first entry is whatever the client sent. Overriding it only for ephemeral would mean a second `proxy_set_header X-Forwarded-For` next to the shared snippet's, or a copy of `proxy.conf`.
- Caveat, production included: nginx publishes `[::]:443`. If Docker forwards IPv6 through `docker-proxy`, those connections arrive from the bridge gateway (172.x) and share one rate-limit bucket. Check the access log after deploying: requests should show visitor IPs, not 172.x.
- `sqlite3` is a host package, so the operator can open ephemeral-web's DB (as uid 1000) to act on reports.

## 2026-12-03 — Logs and backups expire after at most N days

The terms page promises a retention limit, so every log and backup the repo controls has to be gone by a known age, not just rotated by size.

- nginx logs straight to `/dev/stdout` and `/dev/stderr`, not `/var/log/nginx/*.log`. The official image symlinks those files to stdout, but nothing guarantees that `dhi.io/nginx` does. A real file inside the container would never rotate and would sit outside the retention below.
- Container logs use Docker's `journald` log driver, and a journald drop-in (`config/journald-retention.conf`, rendered by `bin/setup-host.sh`) sets `MaxRetentionSec`. Docker's file drivers (`local`, `json-file`) only rotate by size, so they can't promise an age. With journald, one knob covers containers, cron jobs and the host.
- `MaxRetentionSec` is `LOG_RETENTION_DAYS - 1` and `MaxFileSec=1day`. journald deletes a journal file only when its newest entry passes the limit, so entries live up to about one file's span longer. The day of margin keeps them under `LOG_RETENTION_DAYS`.
- `ForwardToSyslog=no`: if rsyslog is installed, it would otherwise keep its own copies under logrotate's weekly x4 (about 5 weeks). `SystemMaxUse=2G` is only a disk safety cap.
- Cron jobs pipe their output to `systemd-cat -t <job>` instead of appending to `$DATA_DIR/crontab/*.log`, which nothing ever rotated.
- certbot's `/var/log/letsencrypt` is no longer mounted from `$DATA_DIR/letsencrypt/logs`. Certbot keeps up to 1000 rotated log files and nothing pruned them. Its container runs with `--rm`, so the debug log goes away with it. To make up for that, `new` and `renew` run with `-v`, so the console output that reaches the journal (`journalctl -t certbot`) shows each step and the reason for a failure. Mounting the logs again and pruning them was rejected: the prune would only run when certbot does (then as rarely as monthly on labs; daily since 2026-12-05), so it would need a cron job of its own. Full tracebacks only go to the debug log, so for those, rerun with `-vv` by hand.
- `bin/postgres-backup.sh` prunes local backups **before** dumping, so retention still holds when a dump or upload fails. Recent archives (younger than the limit) are kept, so this costs nothing in safety. It deletes at `PG_BACKUP_RETENTION_DAYS - 1` days (`-mmin`, not `-mtime +N`, which really means N+1). It also removes leftover `<timestamp>/` dirs, which are partial dumps from failed runs. `PG_BACKUP_RETENTION_DAYS` is required now (it used to default to 7).
- R2 backups go under `postgres/` in the `backup` bucket (they used to sit at the root as `<timestamp>_postgres_<server>.tgz`). The bucket holds other things, so the lifecycle rule has to be scoped by prefix. `bin/r2-lifecycle.sh` applies it by hand, not from `setup-host.sh`: the rule is per bucket, and three hosts each rewriting it would mean the last one wins. It expires at `PG_BACKUP_RETENTION_DAYS - 1` because R2 deletes expired objects up to a day late.
- Logs now survive container recreation (a deploy no longer wipes them), but they expire by age.

## 2026-12-03 — Hosts run Ubuntu, the devcontainer stays on Debian

OCI only offers Ubuntu, so the servers run Ubuntu 24.04. The Debian assumptions date from the Ionos hosts. `bin/setup-host.sh` reads `/etc/os-release` and takes Docker's apt repo (`download.docker.com/linux/<id>`, suite `UBUNTU_CODENAME` or `VERSION_CODENAME`) from it, so Ubuntu and Debian both work. It refuses anything else before changing the host. Docker's repo was the only Debian-specific part.

The devcontainer images stay on Debian 13. They run the editor and build tools, not the stack, and `setup-host.sh` can't be tested in a container anyway (it needs real systemd, sudo and the Docker daemon). Labs is the test host. Matching the host OS would only cost churn. Moving the hosts to Ubuntu 26.04 LTS is a separate, later step (labs first).

## 2026-12-01 — ephemeral-web deploys through its own script, scoped to its service

`bin/deploy-ephemeral-web.sh` is the SSH forced command for ephemeral-web's Deploy workflow (the app repo can't run anything else on the server).

- It recreates only its service (`up -d --no-deps --wait <service>`), not `make up`. `make up` reconciles every service on the server, so a deploy would also apply unrelated `.env` edits, restart other apps whose config drifted, and reload nginx, which a container swap doesn't need (upstreams resolve at request time).
- It pulls first and only then writes the tag to `.env`, so a failed pull changes nothing. The tag stays in `.env`, so `make up` and the other targets keep running what was deployed.
- `.env` holds every secret on the server, so it's rewritten through a temp file + rename with the same mode, never edited halfway. `flock` allows one deploy at a time.
- The service has a healthcheck (node `fetch` of `/robots.txt`; the image has no curl or wget), so `--wait` means "serving", not just "started". If it doesn't pass within 120s, the script writes the previous tag back and recreates it. **Superseded 2026-12-03** by "ephemeral-web's healthcheck uses the app's `/health.json`, and `NUXT_ENVIRONMENT` lives in compose": the healthcheck fetches `/health.json`.
- It prints no container logs: its output ends up in the app's public Actions log.
- The deploy key sits in `ops`'s `authorized_keys` with `command=...,restrict`, not on a dedicated user. The `docker` group is root-equivalent, so a separate user isn't a real boundary (the forced command is), and the script has to write `.env`, which `ops` owns.
- The app's public URLs (`EPHEMERAL_WEB_STAGING_{APP,SHORT,CONTENT}_URL`, passed as `NUXT_PUBLIC_*`) live in `.env` like every other app setting (same as afonsodev-api), required with `:?` in compose.
- `$DATA_DIR/ephemeral-web-staging` belongs to the container's user (uid 1000, `node`), not to `ops` (uid 1002 on every OCI server), and that's on purpose. Don't chown it to `ops` or run the container as 1002: that would hard-code a host detail and break the app's "runs as node" contract. Anything that needs the data (backups) goes through Docker.
- `bin/setup-host.sh` gives back to 1000:1000 everything **inside** that directory, not just the directory (`find … -exec chown`, added 2026-12-03). `install -d -o 1000` only sets the directory's owner, so on 2026-12-03 production kept `ops`-owned `db.sqlite`/`-wal`/`-shm` after a rerun, and sign-in failed with `SQLITE_READONLY`. The read-only `/health.json` check still passed. Don't drop the `find`.
- The vhost sets `client_max_body_size 100M`: nginx's 1M default would reject file uploads, and 100 MB is Cloudflare's per-request cap anyway on staging (production isn't proxied, see the 2026-12-03 entry).

## 2026-12-01 — Node is pinned by `NODE_VERSION`, wrangler tracks `@latest`

`bin/setup-host.sh` installs nvm (pinned `NVM_VERSION` in the script), runs `nvm install $NODE_VERSION`, makes it nvm's `default` (which `postgres-backup.sh` relies on under cron) and runs `npm install -g wrangler@latest` on every run. Node majors change runtime behaviour, so they're an explicit `.env` choice. Wrangler is only a CLI for R2 uploads, and staying current avoids API deprecations, so rerunning the script is how it gets updated. npm 11 skips dependency install scripts, so the install passes `--allow-scripts=esbuild,workerd` (wrangler needs both postinstalls). Keep that list exact rather than allowing all scripts. `wrangler login` stays manual because it needs a browser.

The same run installs `cf` (the Cloudflare CLI, `npm install -g cf`), unpinned like wrangler, with no `--allow-scripts`: the workerd postinstall it pulls in through miniflare is skipped, and the CLI works without it. The devcontainer installs it from `.devcontainer/install.sh` and keeps `~/.config/cloudflare` (its login and state) in the `cloudflare-config` volume. The image has no such directory, so Docker creates the mount point as root, and `install.sh` chowns it (and `~/.config`) to vscode. Don't drop the chown (added 2026-12-05).

## 2026-12-01 — `setup-host.sh` converges config instead of writing it once

`bin/setup-host.sh` is meant to be rerun. `/etc/docker/daemon.json` is compared with `config/docker-daemon.json` and rewritten (plus a docker restart) only when they differ, so a rerun with no changes doesn't restart containers. `~/.vimrc` is a symlink into the repo (an existing regular file is moved to `~/.vimrc.bak`), and `~/.bashrc` gets one guarded line that sources `config/profile`. Before, both files were only written if missing, so repo changes never reached existing hosts. The script warns, but doesn't `usermod`, if the user isn't in the `docker` group. Group membership is a host prerequisite. It also installs the crontab by calling `bin/install-crontab.sh`, which stays a separate script for crontab-only changes. On a fresh host the jobs fail (and log) until `make up` and `wrangler login` are done. That was judged better than a bootstrap step that is easy to forget.

## 2026-12-01 — Reload nginx with SIGHUP to the master process

`make nginx/test-and-reload` runs `nginx -t`, then `docker compose kill -s HUP nginx`. `nginx -s reload` spawns a helper process that logs a "signal process started" notice to stderr on every reload. Do not switch back. (5607d5d)

## 2026-12-01 — Service names are `<app>-<component>[-<env>]`, no production suffix

E.g. `afonsodev-api`, `afonsodev-api-staging`, `jrbaena-web`. Production compose files are `compose.yml`, and other environments use `compose.<env>.yml`. Env vars follow the same rule (`AFONSODEV_API_TAG`, `AFONSODEV_API_STAGING_TAG`). (676aab4)

## 2026-12-01 — `postgres-backup.sh` finds wrangler through nvm, not a hardcoded path

The script used to prepend `/home/ops/.nvm/versions/node/v24.14.1/bin`, which broke when the host paths moved and on every node upgrade. Now, if `wrangler` isn't on PATH (cron's PATH is minimal), it sources `$NVM_DIR/nvm.sh` (default `~/.nvm`) and uses nvm's `default` alias. If wrangler still isn't found, it keeps the local `.tgz` and exits 1. (Since 2026-12-03 the lookup is `load_wrangler` in `bin/lib/common.sh`, shared with `r2-lifecycle.sh`.) (Until 2026-12-03 it also skipped the retention prune. The prune now runs first, see that entry.)

## 2026-11-30 — pgadmin does not set `no-new-privileges`

Its entrypoint needs sudo to bind port 80. It is the only long-running service without it. (f44cf69)

## 2026-11-30 — Hardening and pinning baseline

- Every long-running service sets `security_opt: [no-new-privileges:true]`.
- Image tags come from required env vars (`${X:?}`), never `latest`, so `docker/update-images` only changes what `.env` says.
- Container log rotation is set host-wide in `/etc/docker/daemon.json` (by `bin/setup-host.sh`), not per service. Since 2026-12-03 it's the journald driver with age-based retention (see that entry).
- PostgreSQL has a `pg_isready` healthcheck. Clients use `depends_on: condition: service_healthy`.

(eded3c6)

## 2026-11-30 — nginx is one shared service; top-level compose files are include-only

`docker/compose/nginx/compose.yml` is shared by all environments. `compose.<env>.yml` only lists `include:` entries. nginx has no `depends_on` on its upstreams (see request-time resolution below). In labs, vpn joins the `default` network so nginx doesn't need to join `wg`. (eded3c6)

## 2026-11-30 — One folder per service under `docker/compose/`

Each service's compose file sits next to its runtime config (health.json, entrypoint.sh), and relative mount paths resolve against that folder. The same commit renamed `docker/registry` to `docker/images` and `bin/create-server-health-check.sh` to `bin/update-nginx-assets.sh`. (3d82b98)

## 2026-11-30 — afonsodev "preview" environment renamed to "staging"

To match the oci-staging environment. The domain is now `api.staging.afonso.dev`. (162de34)

## 2026-11-30 — Host paths moved from `/home/ops` to `/fns`

Crontabs use `/fns/infra` and `/fns/data`. (1383d2b)

## 2026-11-28 — nginx resolves upstreams at request time

`proxy_pass` takes a variable (`set $upstream http://<service>:<port>; proxy_pass $upstream;`) and uses Docker's resolver (`127.0.0.11`, 10s cache). A literal hostname is resolved once at startup: a recreated container got a new IP, giving "113: Host is unreachable" until the next reload, and nginx refused to start if an upstream was down. Keep upstreams as bare `http://host:port`, because a URI path behaves differently when `proxy_pass` takes a variable. (9064aee)

## 2026-11-28 — Non-root nginx image (`dhi.io/nginx`), writable `/run`, and a preflight

The image runs as non-root (UID 65532), so `/run` is a tmpfs with mode 1777. Otherwise nginx can't write its pid file and crash-loops. `make docker/update-images` runs `make nginx/preflight` first. The preflight starts a throwaway nginx from the pulled image, and a broken image never replaces the live proxy. This is also why `bin/certbot.sh` chowns `/etc/letsencrypt` to 65532 after `new`/`renew`. (7097507)

## 2026-11-28 — ion-vps decommissioned

Its services (afonsodev, psono, jrbaena, meteosaucana) moved to oci-prod during 2026-03/04. Its config was then removed. (91617c5; moves in 0a0e98f, ba99019, efe73a3)

## 2026-11-28 — Grafana Alloy removed

Reason not recorded. (dea6aca)

## 2026-11-24 — The devcontainer has no Docker

The docker-in-docker feature was removed from `.devcontainer/devcontainer.json`, so nothing in the devcontainer can run containers. Reason not recorded. "Optional databases in the devcontainer, with a docker shim" (2026-12-03) builds on this. (40fba0c)

## 2026-11-24 — Image pulls include the `ondemand` profile

Otherwise certbot (profile `ondemand`, not started by `make up`) is never updated. (0801098)

## 2026-06-13 — Devcontainer uses Docker-in-Docker instead of Docker-outside-of-Docker

**Superseded 2026-11-24** by "The devcontainer has no Docker": Docker-in-Docker was removed.

Reason not recorded. (95aad63)

## 2026-06-05 — snippetbox runs its own temporary MySQL

The MySQL container (localhost:3306) is temporary, pending migration to the shared PostgreSQL. (3f4af73)

## 2026-04-14 — PostgreSQL backups go offsite to Cloudflare R2 via wrangler

`bin/postgres-backup.sh` dumps globals and each database into `<timestamp>.tgz`. It uploads the archive to R2 with `wrangler r2 object put` and prunes local archives older than `PG_BACKUP_RETENTION_DAYS`. This replaced the earlier rsync-based scripts. (1e680c9, .tgz restore fixed in f81fe71)

**Superseded 2026-12-03** by "Logs and backups expire after at most N days": local archives are pruned before the dump, at `PG_BACKUP_RETENTION_DAYS - 1` days, and the R2 key is under `postgres/`.

## 2026-03-29 — Self-hosted Grafana, Prometheus and cAdvisor removed

Reason not recorded. Monitoring is now Uptime Kuma plus per-server `/health.json`. (b1aee54)

## 2026-03-28 — nginx vhosts use `sites-available/` + per-server `sites-enabled/` symlinks

`sites-enabled/` is mounted as `conf.d`, and its contents are git-ignored. Each server enables only its own vhosts. (4cb06cc, 7260cca)
