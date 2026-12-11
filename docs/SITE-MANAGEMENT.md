# Site Management Reference

This document covers the complete lifecycle of a hosted site — from creation through operation to deletion.

## Site Creation

### Command

```shell
/root/scripts/rsl/std-webserver-nginx/scripts/create-site.sh <domain> <template>
```

### Templates

| Template | Use case |
|----------|----------|
| `std-ssl` | Standard HTTPS site with PHP |
| `wordpress-ssl` | WordPress with caching and SEO configs |
| `zope-ssl` | Reverse proxy for Zope/Plone |
| `container-ssl` | Reverse proxy for container apps (Docker Compose), see [Container Sites](#container-sites) |
| `default-admin-site` | Admin interface (only one per server) |

### What create-site.sh does

1. **Creates a Unix account** named `s_<domain>` in the `nginx` group (shell: `/bin/false`). If the name exceeds 32 characters, it is shortened to `s_<first15chars>_<uuid>`.

2. **Creates the directory structure:**
   ```
   /home/sites/<domain>/
   ├── auth/              htpasswd files
   ├── cache/             Application cache (writable by PHP)
   ├── conf/              Configuration
   │   ├── nginx.conf     Nginx vhost config
   │   ├── nginx-rewrites.conf   SEO rewrites (editable)
   │   ├── php-cli/        PHP CLI config + version symlink
   │   └── php-fpm/        PHP-FPM pool config + version symlink
   ├── pub/
   │   ├── httpdocs/       Document root
   │   ├── log/            Nginx and PHP logs (writable)
   │   ├── sessions/       PHP session storage
   │   ├── scripts/        Site-specific scripts
   │   └── tmp/fcgi/       FastCGI temp files
   ├── run/                PHP-FPM unix socket
   ├── scripts/            Admin scripts (composer.sh, php-cli.sh, php-fpm.sh)
   └── ssl/                Symlinks to SSL certificates
   ```

3. **Allocates a port range** (10 ports starting from 10010, tracked in `/var/rsl/state/last-port-offset`). In practice, PHP-FPM uses a unix socket at `run/php-fpm.sock`.

4. **Generates Nginx config** from the selected template with `SITE_NAME` and `PHPFPM_PORT` substituted.

5. **Generates PHP-FPM config** — systemd unit, pool config, CLI/FPM wrappers, php.ini files.

6. **Sets permissions** via `reset-access-rights.sh`.

7. **Outputs instructions** for enabling the site.

### After Creation

The site is created but not yet active. Enable it:

```shell
/root/scripts/rsl/std-webserver-nginx/scripts/manage-site.sh <domain> site-enable
/root/scripts/rsl/std-webserver-nginx/scripts/manage-site.sh <domain> php-enable
```

## Site Actions

### Command

```shell
/root/scripts/rsl/std-webserver-nginx/scripts/manage-site.sh <domain> <action>
```

### Available Actions

#### site-enable

Symlinks the site's Nginx config to `/etc/nginx/sites-enabled/` and reloads Nginx.

#### site-disable

Removes the Nginx symlink, reloads Nginx, and also disables the PHP-FPM pool.

#### site-delete

Deletes the site completely (with confirmation prompt):
- Removes all FTP accounts associated with the site
- Deletes `/home/sites/<domain>/` and all contents
- Deletes the Unix account
- Removes the PHP-FPM systemd unit

**Databases are NOT deleted** — this must be done manually.

#### site-archive

Creates a tarball at `/home/archived/<domain>-<YYYYMMDD>.tar.gz`, then performs `site-delete`.

#### php-enable

Enables and starts the PHP-FPM systemd service `php-fpm_<domain>.service`.

#### php-disable

Stops and disables the PHP-FPM service.

#### php-set &lt;version&gt;

Switches the site to a different PHP version (e.g. `php-set php84`):
- Installs the PHP version if not already present
- Updates the version symlinks in `conf/php-cli/php` and `conf/php-fpm/php`
- Updates the `composer.sh` wrapper

After switching, the FPM pool must be stopped and started (restart is not sufficient):
```shell
systemctl stop php-fpm_<domain>.service
systemctl start php-fpm_<domain>.service
```

#### php-enable-nginx-pool

Adds a second PHP-FPM pool running as the `nginx` user (instead of the site owner). Useful when Nginx needs to execute PHP directly (e.g. phpMyAdmin on the admin site).

#### waf-enable &lt;provider&gt; [--mode=enforce|realip] [--dry-run]

Enables WAF protection for a site (supported providers: `wedos`, `sucuri`):
- **New sites** already include `/home/sites/<domain>/conf/nginx/waf.conf` in every `server {}` block.
- **Existing/legacy sites** without that include get a one-time brace-aware injection into every `server {}` block of `/home/sites/<domain>/conf/nginx.conf` (creating a timestamped `.pre-waf.*` backup and rolling back automatically if `nginx -t` fails).
- `--mode=realip` restores real client IPs without blocking (recommended first step when onboarding a live site).
- `--mode=enforce` (default) restores real client IPs and returns `403` for non-WAF / non-bypass traffic.
- `--dry-run` prints the proposed diff without modifying files.

#### waf-disable [--dry-run]

Disables WAF protection for the site by resetting `/home/sites/<domain>/conf/nginx/waf.conf` to an empty placeholder (leaving the `include` hook intact for instant re-enabling).

#### waf-status

Displays whether server-wide `/etc/nginx/waf/` is initialized, whether the site's `nginx.conf` has the `waf.conf` hook, and the active WAF provider/mode.

## Database Management

### Create a MariaDB Database

```shell
/root/scripts/rsl/std-webserver-nginx/scripts/create-mariadb-db.sh <db_name> <db_user>
```

- Username max 16 characters
- Generates a random password
- Creates the database and a dedicated user with full privileges on that database only
- Credentials stored in `/root/generated-passwords.txt`

Admin access: `mysql` (uses credentials from `/root/.my.cnf`)

### Create a PostgreSQL Database

PostgreSQL is not installed by the standard webserver setup. Install it on request first:

```shell
/root/scripts/rsl/std-webserver-nginx/util/install-postgresql.sh
```

Then create databases:

```shell
/root/scripts/rsl/std-webserver-nginx/scripts/create-pgsql-db.sh <db_name> <db_user>
```

- Starts PostgreSQL if not already running
- Same credential handling as MariaDB

Admin access: `psql` (alias configured to use dbadmin user)

## SSL Certificates

### Self-Signed (Default)

Created automatically during bootstrap. Symlinked into every site at:
- `ssl/package.pem` → self-signed certificate
- `ssl/private.key` → private key

### Let's Encrypt

```shell
/root/scripts/rsl/std-webserver-nginx/scripts/ssl-letsencrypt-certificate.sh <domain>
```

This script:
1. Requests a certificate via certbot
2. Replaces the SSL symlinks to point to the Let's Encrypt certificate
3. Tests the Nginx config
4. Reloads Nginx
5. Adds a daily certbot renewal cron job (if not already present)

**Prerequisites:**
- Certbot must be installed (`std-linux-addons/standard-certbot.sh`)
- `ADMIN_EMAIL` must be set in `/root/.rslcfg` (used as ACME account)

## HTTP BasicAuth

```shell
/root/scripts/rsl/std-webserver-nginx/scripts/create-http-account.sh <domain> <username>
```

Generates a password and adds the user to `/home/sites/<domain>/auth/htpasswd`.

## FTP Accounts

```shell
/root/scripts/rsl/std-webserver-nginx/scripts/create-ftp-account.sh <domain> <username>
```

- Requires Pure-FTPd addon to be installed
- FTP root is restricted to `/home/sites/<domain>/pub/`
- One FTP account per site
- Starts Pure-FTPd if not already running

## Permission Model

Permissions are set by `reset-access-rights.sh` and follow this policy:

| Directory | Owner | Permissions | Purpose |
|-----------|-------|-------------|---------|
| Site root | `s_<domain>:nginx` | PHP writes, Nginx reads | Application files |
| `cache/`, `run/`, `pub/tmp/`, `pub/log/` | `s_<domain>:nginx` | Both write | Runtime data |
| `auth/`, `conf/`, `ssl/` | `root:root` | Read-only for PHP/Nginx | Security-sensitive config |
| `scripts/` | `root:root` | Execute for all | Admin scripts |
| `pub/scripts/` | `s_<domain>:nginx` | Owner executes | Site-specific scripts |
| `.ssh/` | `s_<domain>` | Owner only | SSH keys |

To repair permissions:
```shell
# Single site
/root/scripts/rsl/std-webserver-nginx/scripts/reset-access-rights.sh <domain>

# All sites (interactive)
/root/scripts/rsl/std-webserver-nginx/scripts/reset-access-rights.sh
```

## Nginx Configuration

### Site Config Location

- Template-generated: `/home/sites/<domain>/conf/nginx.conf`
- Enabled symlink: `/etc/nginx/sites-enabled/<domain>.conf`
- Custom rewrites: `/home/sites/<domain>/conf/nginx-rewrites.conf`

### Key Nginx Features per Site

- HTTP → HTTPS redirect
- PHP via unix socket (`run/php-fpm.sock`)
- Static file caching (1 day for images, CSS, JS)
- Dotfile and temp file denial
- ACME challenge passthrough for certbot
- Optional: HTTP BasicAuth, maintenance mode, custom error pages (see template comments)

### Reload After Changes

```shell
/root/scripts/rsl/std-webserver-nginx/scripts/update-static.sh
```

Or directly:
```shell
nginx -t && systemctl reload nginx
```

## Container Sites

The template `container-ssl` puts Nginx in front of a container app (Docker Compose). Nginx is the only entry on ports 80/443 and terminates TLS. The containers bind to `127.0.0.1` on the port block of the site. Images come from a registry (e.g. GHCR) with a fixed tag, nothing is built on the server.

### Prerequisite: Docker (once per server)

```shell
/root/scripts/rsl/std-linux-addons/standard-docker.sh
docker login ghcr.io -u <github-user>     # password: token with read:packages, stored for root
```

`standard-docker.sh` installs Docker CE with the Compose plugin from the official repository, writes `/etc/docker/daemon.json` (container logs limited to 5 × 20 MB per container, optional data path and outgoing proxy, see below), and enables IP forwarding in `/etc/sysctl.d/rsl-docker.conf`. That file overrides `net.ipv4.ip_forward = 0` from `rsl-defaults.conf`; containers need forwarding for outgoing connections. Conflicting packages (podman, runc, old docker packages) are removed on the first installation.

Optional settings in `/root/.rslcfg`, set them before running the script:

```
DOCKER_DATA_ROOT=/services/docker          # data path of Docker (images, containers, volumes), default /var/lib/docker
DOCKER_HTTP_PROXY=http://proxy.example:3128   # outgoing proxy for the Docker daemon (docker pull)
DOCKER_NO_PROXY=localhost,127.0.0.1           # hosts without proxy, default localhost,127.0.0.1
```

`DOCKER_DATA_ROOT` belongs on a large volume, the system volume is often small. `DOCKER_HTTP_PROXY` is needed where the server reaches the internet only through a proxy; it is used for HTTP and HTTPS and applies to the daemon only (pulls), not to the containers. The script writes `daemon.json` only if it does not exist yet. If it exists with other content, the script leaves it untouched, writes the desired content to `daemon.json.rsl-new` and prints a warning; merge it manually and restart Docker. Existing data is not moved to a new data path.

### Create a container site

```shell
/root/scripts/rsl/std-webserver-nginx/scripts/create-site.sh <domain> container-ssl
```

In addition to the usual site structure (see [What create-site.sh does](#what-create-sitesh-does)), the template creates:

```
/home/sites/<domain>/
├── app/                      root only (mode 700), holds secrets
│   ├── rsl.env               project name, image tag, site user, ports (from RSL)
│   ├── .env                  secrets of the app (added by you, overrides rsl.env)
│   └── compose.example.yml   example, copy to compose.yml
├── conf/
│   ├── nginx-routes.conf     locations and target ports (created once, edit freely)
│   └── nginx/
│       ├── proxy.conf        proxy settings, timeouts, security headers (managed by RSL)
│       └── proxy-headers.conf
├── data/                     persistent data of the containers (bind mounts)
├── pub/
│   ├── error-page/50x.html   shown when the container is not reachable (502/504)
│   └── log/app/              app logs (bind mount), next to the nginx logs
└── scripts/app.sh            control the containers
```

`data/` and `pub/log/app/` are created by `scripts/app.sh` before the containers start, owned by the site user.

Files from `templates/nginx-site-container-ssl-site/` are only created if they do not exist. Running `create-site.sh` again never overwrites `app/rsl.env`, `app/.env`, `compose.yml` or `conf/nginx-routes.conf`. The files in `conf/nginx/` are rewritten on every run; site specific changes belong in `conf/nginx-routes.conf`.

### Ports

Every site has a block of 10 ports (`conf/ports.txt`, e.g. 10020–10029). `app/rsl.env` maps them for the compose file:

| Variable | Port | Default use |
|----------|------|-------------|
| `HTTP_PORT` | first port of the block | main app, target of `location /` |
| `DOC_PORT` | second port | e.g. documentation under `/doc/` |
| `HTTP_BIND` | `127.0.0.1` | bind address for the published ports |
| (free) | third to tenth port | further containers |

Publish ports on `127.0.0.1` only, e.g. `"127.0.0.1:${HTTP_PORT}:8080"`. A port on `0.0.0.0` would be reachable from outside and bypass Nginx.

### Bring the app online

1. Put the compose file of the app to `app/compose.yml` (see `compose.example.yml`) and add the secrets of the app to `app/.env`.
2. Check `conf/nginx-routes.conf`. `location /` points to `HTTP_PORT`; examples for a second path (`/doc/`), WebSockets and IP restriction are included as comments.
   For a container under a path, `proxy_pass http://127.0.0.1:<port>;` (no trailing slash) passes the full path including the prefix, e.g. `/doc/guide`. This is the default in the example and fits containers that know their base path. With a trailing slash (`http://127.0.0.1:<port>/`) Nginx strips the prefix and the container receives `/guide`. A container that expects the prefix but gets it stripped redirects in a loop.
3. Start the containers: `/home/sites/<domain>/scripts/app.sh up`
4. Activate the site: `manage-site.sh <domain> site-enable`
5. Certificate: Let's Encrypt or own certificate, see [SSL Certificates](#ssl-certificates).

### scripts/app.sh

| Action | Effect |
|--------|--------|
| `pull` | pull the images |
| `up` | pull the images and (re)create the containers |
| `down` | stop and remove the containers (data stays) |
| `restart [service]` | restart the containers |
| `logs [args]` | container output, e.g. `logs -f --tail=100 app` |
| `status` | containers and their state |
| `config` | resolved compose configuration |
| `compose <args>` | any `docker compose` command for this app |

### Environment files

`app.sh` passes `app/rsl.env` and then `app/.env` (if present) to Docker Compose. Values in `.env` override `rsl.env`. RSL writes `rsl.env` once and never touches the `.env` of the app, so secrets stay under the control of the app. Run Compose commands through `app.sh` (e.g. `app.sh compose ps`); a plain `docker compose` in `app/` only reads `.env` and misses the RSL values.

Deploy: set `APP_TAG` in `app/rsl.env` (or `app/.env`) to the new tag, then `app.sh up`. Rollback: set the previous tag, `app.sh up`.

`manage-site.sh <domain> site-delete` and `site-archive` stop the containers (`app.sh down`) before the site is removed or archived. Images and Docker volumes are not removed.

### Proxy settings (conf/nginx/proxy.conf)

- Request headers: `Host`, `X-Real-IP`, `X-Forwarded-For`, `X-Forwarded-Proto` (always `$scheme`, a value sent by the client is overwritten), `X-Forwarded-Host`, `X-Forwarded-Port`
- Timeouts: connect 10 s, send/read 300 s
- Security headers: `Strict-Transport-Security` (1 year, without subdomains), `X-Content-Type-Options`, `X-Frame-Options: SAMEORIGIN`, `Referrer-Policy`. The values set by Nginx replace those of the app. No `Content-Security-Policy`, that belongs to the app.
- `client_max_body_size` comes from the global `nginx.conf` (1280m).

Nginx drops inherited `proxy_set_header` and `add_header` directives in a block that sets its own. A location in `nginx-routes.conf` that needs an additional header therefore includes `conf/nginx/proxy-headers.conf` again (see the WebSocket example), and must not use `add_header` unless it repeats the security headers.

### App behind the proxy (e.g. Laravel)

- The app has to trust the proxy headers, in Laravel via TrustProxies (Laravel 11+: `trustProxies(at: ...)` in `bootstrap/app.php`).
- Requests do not come from `127.0.0.1`: with published ports the source address is the gateway of the Compose network. Trust that subnet (fix it in the compose file) or `*`, which is acceptable because the ports only listen on `127.0.0.1`.
- Set `APP_URL=https://<domain>`; secure cookies (`SESSION_SECURE_COOKIE=true`).
- Logs: mount the log directory of the app to `/home/sites/<domain>/pub/log/app` and use a rotating channel (Laravel: `LOG_CHANNEL=daily`). The RSL logrotate configuration only covers `pub/log/nginx-*.log`.
- Run the containers as the site user (`user: "${SITE_UID}:${SITE_GID}"`) so that the files in `data/` and `pub/log/app/` belong to the site. If the image does not support a different user, give the directory to the user of the image instead.

### Logs

| Log | Location |
|-----|----------|
| Nginx | `pub/log/nginx-error.log` (access log: uncomment in `conf/nginx.conf`) |
| App | `pub/log/app/` (bind mount, see above) |
| Container output | `scripts/app.sh logs`, rotated by Docker |

### Shorewall

Docker manages its own iptables rules. If Shorewall is active, a restart of Shorewall removes them and the containers lose their network. `standard-docker.sh` detects an active Shorewall and only prints a warning; the configuration is done manually, because it affects the whole server:

- `DOCKER=Yes` in `/etc/shorewall/shorewall.conf` (Shorewall 5.0.6 or newer) keeps the Docker rules.
- A zone for the containers, e.g. `dock` in `zones` and the interfaces in `interfaces`. Docker Compose creates its own bridges (`br-…`) besides `docker0`; both have to be in the zone.
- A policy for the zone, e.g. `dock all ACCEPT` and `dock $FW REJECT`. The RSL default policy `all all DROP` blocks the containers otherwise.

Test after every Shorewall restart: `scripts/app.sh status` and a request to the site. Reference: https://shorewall.org/Docker.html
