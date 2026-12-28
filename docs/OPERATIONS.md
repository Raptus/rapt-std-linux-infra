# Operations Runbook

This document is a reference for engineers setting up and operating servers provisioned with raptus-std-linux.

## Initial Server Setup

### Prerequisites

- Linux VM with a supported distribution (e.g. Azure Marketplace: Rocky Linux for x86_64)
- Non-LVM partition layout (XFS is flexible enough)
- Disk resized to target size

### Step 1: Prepare the System

Resize partition and filesystem:
```shell
growpart /dev/nvme0n1 4
xfs_growfs /dev/nvme0n1p4
```

Set up swap (adjust size as needed):
```shell
touch /var/lib/cloud/scripts/per-boot/create_swapfile.sh
chmod +x /var/lib/cloud/scripts/per-boot/create_swapfile.sh

cat > /var/lib/cloud/scripts/per-boot/create_swapfile.sh << EOF
#!/bin/sh
if [ ! -f '/var/swapfile' ]; then
fallocate --length 4GiB /var/swapfile
chmod 600 /var/swapfile
mkswap /var/swapfile
swapon /var/swapfile
swapon -a
else
swapon /var/swapfile; fi
EOF
```

### Step 2: Configure

Set hostname (must be a FQDN):
```shell
hostnamectl set-hostname hostname.domain.tld
```

Create configuration file:
```shell
echo "ADMIN_EMAIL=admin@example.com" >> /root/.rslcfg
```

Optional settings in `/root/.rslcfg`:
```
OUR_IPS=1.2.3.4,5.6.7.8      # Management IPs (comma-separated, used for admin site ACLs)
                             # Hostnames are only used for the WAF bypass, not for site ACLs
STATUS_URL=https://...        # Status page: 5xx errors redirect to STATUS_URL/overload/ and /maintenance/
FIREWALL_ALLOW="22/tcp@10.0.0.0/8 80/tcp 443/tcp"  # Open ports, see "Firewall" (default: 22, 80, 443/tcp)
SNMP_COMMUNITY=...            # Enables SNMP v2c for OUR_IPS (optional; without it snmpd stays disabled)
ABUSEIPDB_KEY=...             # AbuseIPDB API key (optional; used by nginx-traffic-analysis.sh --enrich)
#DOCKER_DATA_ROOT=/var/lib/docker  # Docker data path (optional; default /var/lib/docker, set only for a separate data disk)
DOCKER_HTTP_PROXY=http://proxy:3128 # Outgoing proxy for docker pull (optional; standard-docker.sh)
DOCKER_NO_PROXY=localhost,127.0.0.1 # Hosts without proxy (optional; default as shown)
```

### Step 3: Bootstrap

```shell
bash <(curl -s https://raw.githubusercontent.com/Raptus/rapt-std-linux-infra/master/kickstart-standard-linux.sh)
```

This installs base packages, configures security, SSH, mail, monitoring, and system tuning. **Reboot after completion.**

The host firewall is active after the reboot, see [Firewall](#firewall). It complements a dedicated firewall or an Azure Network Security Group in front of the server.

### Step 4: Security Hardening

Add the admin user and the sources of the central public keys to `/root/.rslcfg` (values: see internal documentation):
```
SSH_ADMIN_USER=<username>
SSH_KEYS_URLS=https://<host>/<keyfile>[,https://<host>/<keyfile>]
```

Then run interactively, and keep the session open until the script has finished:
```shell
/root/scripts/rsl/std-linux/secure-access.sh
```

The script:
- creates the admin user (you set the password; it is not stored on the server) and allows `sudo su` with password
- replaces the user's `authorized_keys` with the central keys, refreshed daily via `/etc/cron.d/rsl-admin-keys`. If a source fails or delivers invalid keys, the existing keys stay in place
- disables SSH root login and SSH password authentication for **all** users in `/etc/ssh/sshd_config.d/00-rsl-access.conf`
- asks you to test the login in a second terminal, before and after the change. If the second test fails, the SSH settings are rolled back
- moves existing root `authorized_keys` and cloud-init sudo rules to `/var/rsl/state/secure-access/`

Afterwards change the root password and save it in the password manager. The script can be run again at any time.

### Step 5: Application Layer

Choose one:

**Webserver** (Nginx + PHP + MariaDB + Memcached):
```shell
/root/scripts/rsl/std-webserver-nginx/standard-webserver.sh
```

**Upstream Proxy** (Nginx + Memcached only):
```shell
/root/scripts/rsl/std-upstream-proxy-nginx/standard-webproxy.sh
```

**Optional: PostgreSQL** — not installed by the webserver setup. Install on request:
```shell
/root/scripts/rsl/std-webserver-nginx/util/install-postgresql.sh
```
This installs PostgreSQL (service disabled by default) and enables the hourly dump cron. The major version is set via `DEFAULT_PGSQL` in `common.inc`. PostGIS is not installed by default.

### Optional Addons

```shell
# FTP server (Pure-FTPd)
/root/scripts/rsl/std-linux-addons/standard-pureftp.sh

# Certbot for Let's Encrypt
/root/scripts/rsl/std-linux-addons/standard-certbot.sh

# Docker CE for container sites (template container-ssl)
/root/scripts/rsl/std-linux-addons/standard-docker.sh
```

## Day-to-Day Operations

All scripts are located at `/root/scripts/rsl/`. The examples below use the webserver module. For the proxy module, replace `std-webserver-nginx` with `std-upstream-proxy-nginx`.

### Creating a Site

```shell
/root/scripts/rsl/std-webserver-nginx/scripts/create-site.sh example.com std-ssl
```

Available templates:
- `std-ssl` — standard HTTPS site
- `wordpress-ssl` — WordPress-optimized with caching configs
- `zope-ssl` — Zope/Plone reverse proxy
- `container-ssl` — reverse proxy for container apps (Docker Compose)
- `default-admin-site` — admin interface (created automatically during setup)

After creation, enable the site and PHP:
```shell
/root/scripts/rsl/std-webserver-nginx/scripts/manage-site.sh example.com site-enable
/root/scripts/rsl/std-webserver-nginx/scripts/manage-site.sh example.com php-enable
```

### Creating a Database

**MariaDB:**
```shell
/root/scripts/rsl/std-webserver-nginx/scripts/create-mariadb-db.sh mydb mydbuser
```

**PostgreSQL:** (requires `util/install-postgresql.sh` to have been run first)
```shell
/root/scripts/rsl/std-webserver-nginx/scripts/create-pgsql-db.sh mydb mydbuser
```

Both scripts generate a random password and store it in `/root/generated-passwords.txt`.

### SSL Certificates (Let's Encrypt)

Requires certbot addon to be installed first.

```shell
/root/scripts/rsl/std-webserver-nginx/scripts/ssl-letsencrypt-certificate.sh example.com
```

This creates the certificate, updates the SSL symlinks, and installs a deploy hook that reloads Nginx after each renewal. The renewal itself is done by the certbot timer. Add `--www` to include `www.<domain>`.

### Creating User Accounts

**HTTP BasicAuth** (for site access restriction):
```shell
/root/scripts/rsl/std-webserver-nginx/scripts/create-http-account.sh example.com myuser
```

**FTP** (requires Pure-FTPd addon):
```shell
/root/scripts/rsl/std-webserver-nginx/scripts/create-ftp-account.sh example.com myftpuser
```

### Firewall

Every server has a host firewall (nftables). Incoming connections are only accepted on the ports in `FIREWALL_ALLOW` in `/root/.rslcfg`, optionally limited to a source. Outgoing connections are not restricted.
```
FIREWALL_ALLOW="22/tcp@10.0.0.0/8 443/tcp 514/udp@10.0.0.0/8"
```

Apply a change, also for the first time on an existing server:
```shell
/root/scripts/rsl/std-linux/scripts/update-firewall.sh          # Test with automatic rollback, then enable
/root/scripts/rsl/std-linux/scripts/update-firewall.sh --show   # Only print the rules
```

- The list also applies to ports published by Docker. Use the published port, not the one inside the container.
- FTP needs `21/tcp 30000-30100/tcp`.
- SNMP is opened for `OUR_IPS` automatically if `SNMP_COMMUNITY` is set.
- Emergency (console): `systemctl stop rsl-firewall`

### Restricting Deployment Keys

`/home/restricted/scripts/ssh-deployment-verify.sh` limits an SSH key of a site user to the known deployment commands. In `/home/sites/<domain>/.ssh/authorized_keys`:
```
restrict,command="/home/restricted/scripts/ssh-deployment-verify.sh" ssh-ed25519 AAAA...
```
Rejected commands are logged to syslog (tag `ssh-deployment-verify`). Database passwords may only contain letters, digits and `-_.,:@%+=/`.

### Managing Sites

```shell
MANAGE="/root/scripts/rsl/std-webserver-nginx/scripts/manage-site.sh"

$MANAGE example.com site-enable          # Enable Nginx config
$MANAGE example.com site-disable         # Disable site and PHP
$MANAGE example.com site-delete          # Delete site (keeps databases!)
$MANAGE example.com site-archive         # Archive to tarball, then delete

$MANAGE example.com php-enable           # Start PHP-FPM pool
$MANAGE example.com php-disable          # Stop PHP-FPM pool
$MANAGE example.com php-set php84        # Switch to a given PHP version
$MANAGE example.com php-enable-nginx-pool  # Add separate FPM pool as nginx user

$MANAGE example.com waf-status             # Show WAF status for site
$MANAGE example.com waf-enable wedos --mode=realip --dry-run  # Preview injection
$MANAGE example.com waf-enable wedos --mode=realip            # Restore real IPs only
$MANAGE example.com waf-enable wedos --mode=enforce           # Block non-WAF traffic (visitors see 404)
$MANAGE example.com waf-disable            # Disable WAF for site
```

### WAF IP Allowlists (Wedos / Sucuri)

WAF IP lists are managed **globally per server** under `/etc/nginx/waf/` by `update-waf-ips.sh` (automatically initialized during new server setup, with a cron job at `/etc/cron.d/update-waf-ips` refreshing every 2 hours and only reloading Nginx when IPs change).

On **existing servers**:

1. Update `/root/scripts/rsl` (servers provisioned before the GitHub migration still point to Bitbucket):
   ```shell
   cd /root/scripts/rsl
   git remote set-url origin https://github.com/Raptus/rapt-std-linux-infra.git
   git pull --autostash
   ```

2. Initialize the global WAF configs once before enabling per-site WAF:
   ```shell
   /root/scripts/rsl/std-webserver-nginx/scripts/update-waf-ips.sh --init
   ```

This creates `/etc/nginx/waf/` (including `bypass-ips.conf` from `OUR_IPS` in `/root/.rslcfg` and a manually editable `static-ips.conf`), appends `include /etc/nginx/waf/geo.conf;` to `/etc/nginx/conf.d/global-maps.conf`, and installs the cron job. Then enable WAF per site using `manage-site.sh <domain> waf-enable <provider>`.

Hostnames in `OUR_IPS` (e.g. `host8.raptus.com`) are resolved on every run of `update-waf-ips.sh` (cron: every 2 hours) and written to `bypass-ips.conf` with the hostname as comment. If a hostname does not resolve, the IPs from the previous run are kept and a warning is logged (syslog tag `update-waf-ips.sh`).

### Installing Additional PHP Versions

```shell
/root/scripts/rsl/std-webserver-nginx/util/install-php.sh php83
```

Then switch individual sites using `manage-site.sh <domain> php-set <version>`.

After switching PHP versions, the FPM pool must be stopped and started (not restarted):
```shell
systemctl stop php-fpm_example.com.service
systemctl start php-fpm_example.com.service
```

### Fixing Permissions

For a single site:
```shell
/root/scripts/rsl/std-webserver-nginx/scripts/reset-access-rights.sh example.com
```

For all sites (interactive confirmation):
```shell
/root/scripts/rsl/std-webserver-nginx/scripts/reset-access-rights.sh
```

### Traffic Analysis (Overload Diagnosis)

When a site overloads the server because unwanted traffic (bots, scrapers,
brute-forcers) reaches the backend, `nginx-traffic-analysis.sh` produces a
readable report from the site's access log:

```shell
/root/scripts/rsl/std-webserver-nginx/util/nginx-traffic-analysis.sh example.com
```

Requires the per-site `access_log` (cache_log format) to be enabled — by
default it is commented out in the site config. The report classifies every
request into **CACHE** (HIT), **STATIC** (served by nginx from disk) or
**BACKEND** (MISS/BYPASS/EXPIRED/… plus uncached dynamic requests), and ranks
IPs, URLs and bots by **backend load** — the traffic that actually stresses
PHP-FPM / the proxy. Static assets are excluded so the backend figure is realistic.

Options:
- `--no-dns` — skip reverse-DNS of the top IPs (faster)
- `--enrich` — enrich the top offender IPs with **Geo** (country/city), **ASN /
  network operator** and **AbuseIPDB reputation**. Geo/ASN come from
  ip-api.com (HTTP) with a Team Cymru DNS fallback; abuse reputation requires
  an `ABUSEIPDB_KEY` (env var or `/root/.rslcfg`). These lookups query external
  services and send the offender IPs there, hence opt-in.

```shell
# Full report including geo/ASN/abuse for the worst offenders
/root/scripts/rsl/std-webserver-nginx/util/nginx-traffic-analysis.sh example.com --enrich
```

The report ends with ready-to-paste mitigations (nginx `deny`, firewall/WAF,
rate-limiting). Runtime is typically 1-2 minutes on large logs.

## Updating Existing Servers

A `git pull` in `/root/scripts/rsl` updates the scripts, but not the configuration that was generated earlier. To bring the admin site to the current template (`<host>` is its name), then compare it with the backup for own changes:
```shell
mv /home/sites/<host>/conf/nginx.conf /home/sites/<host>/conf/nginx.conf.bak
rm /home/ADMIN-SITE
/root/scripts/rsl/std-webserver-nginx/scripts/create-site.sh <host> default-admin-site
nginx -t && systemctl reload nginx
```

Notes:
- The dump directories below `/home/backups` belong to root only. Backup jobs of other users need to be adapted.
- `/etc/php/conf.d` of older servers loads the PHP extensions itself. New sites then log "already loaded" warnings. Remove the `extension=` files there once all sites use the current `php-fpm.sh` and `php-cli.sh`.

## Backups

### MariaDB

Automated hourly dumps via cron to `/home/backups/mariadb/`. Each database gets a separate gzipped dump file named by hour (`mysql_dbname_dump_04h.mysql.gz`). This gives 24 rotating hourly snapshots. The directory is readable for root only. A failed dump never replaces the last good one; the error is mailed by cron.

### PostgreSQL

Automated hourly dumps via cron to `/home/backups/pgsql/`. The cron entry is added by `util/install-postgresql.sh`, so dumps only exist once PostgreSQL has been installed. The dump script auto-detects the installed PostgreSQL version and no-ops while its service is inactive.

### Database Maintenance

MariaDB maintenance runs daily at 04:00:
- **First Sunday of the month**: full `--optimize` on all databases
- **All other days**: `--check-only-changed`

Log: `/var/log/mariadb-maintenance.log`

## Generated Passwords

All auto-generated passwords are written to `/root/generated-passwords.txt` (mode 600).

**Important:** After setup, document all passwords in the Raptus password vault, then delete the file from the server:
```shell
rm /root/generated-passwords.txt
```

## Useful Aliases

After installation, the following alias is available:
```shell
logtail    # Tails all important log files (nginx, mail, cron, php, etc.)
```

## Key Paths on the Server

| Path | Purpose |
|------|---------|
| `/root/scripts/rsl/` | This repository |
| `/root/.rslcfg` | Server configuration |
| `/root/generated-passwords.txt` | Generated credentials |
| `/root/.my.cnf` | MariaDB admin credentials |
| `/root/.pgpass` | PostgreSQL admin credentials |
| `/home/sites/` | All hosted sites |
| `/home/sites/{domain}/pub/httpdocs/` | Document root |
| `/home/sites/{domain}/pub/log/` | Site-specific logs |
| `/home/sites/{domain}/conf/` | Site-specific config |
| `/home/sites/{domain}/ssl/` | SSL certificate symlinks |
| `/home/backups/` | Database dumps |
| `/var/rsl/log/` | Script execution logs |
| `/var/rsl/lock/` | Execution lock files |
