# Proxy Tool — Docker Compose Orchestration

Docker Compose orchestration layer for multiple independent application stacks on a shared host under **munywele.co.ke**. Public HTTP services bind loopback host ports and are routed by host Caddy snippets; TLS termination is handled by Caddy.

---

## Repository Layout

Stacks are grouped by product where they belong together (`fuelrod/`, `fees/`, `akilimo/`, `observability/`, `databases/`). Each leaf folder is still an independent Compose project with its own `docker-compose.yml`, `.env` and `.env.example`; the group folder is only for organisation. Pass the nested name to the validator, e.g. `scripts/validate-compose.sh fuelrod/api`.

```
proxy-tool/
├── stacks/                    ← one folder per stack, each self-contained
│   ├── databases/             ← independent stacks: postgres/ (+pgbouncer), mariadb/, mssql/  [deploy first]
│   ├── cache/                 ← Redis  [deploy before Redis consumers]
│   ├── automation/            ← n8n
│   ├── activepieces/          ← Activepieces app + worker
│   ├── observability/         ← monitoring and log tooling
│   │   ├── monitoring/        ← Alloy agent, cAdvisor, exporters
│   │   ├── grafana/           ← Grafana (Loki logs UI)
│   │   ├── loki/              ← Loki
│   │   ├── prometheus/        ← Prometheus
│   │   ├── beszel/            ← Beszel hub and host agent
│   │   ├── netdata/           ← Netdata host/container metrics
│   │   └── dozzle/            ← Docker log viewer  [tunnel only]
│   ├── fuelrod/               ← Fuelrod (api, portal, gateway)
│   │   ├── api/               ← API, migration and init jobs
│   │   ├── portal/            ← SMS portal
│   │   └── gateway/           ← SMS gateway
│   ├── farm/                  ← Farm Manager API, web, migrations
│   ├── akilimo/               ← Akilimo stacks
│   │   ├── api/               ← Akilimo API
│   │   ├── mcp/               ← Akilimo 1.0 MCP server, agent web UI, weather MCP
│   │   └── use-uptake/        ← Use-Uptake frontend
│   ├── fees/
│   │   ├── prod/              ← Production Fee Syncer
│   │   └── dev/               ← Development Fee Syncer
│   ├── sonar/                 ← SonarQube  [optional]
│   ├── metabase/              ← Metabase BI  [optional]
│   ├── mail/                  ← Mailpit SMTP relay  [optional]
│   ├── mqtt/                  ← EMQX MQTT broker  [optional]
│   ├── kvuno/                 ← Kvuno API + web
│   ├── sentry/                ← GlitchTip error tracking (Sentry-compatible)
│   ├── db-tools/              ← Adminer + RedisInsight  [tunnel only]
├── config/
│   ├── caddy/                 ← Host Caddyfile and per-domain snippets
│   └── supervisor/            ← Supervisor process configs (common/, fuelrod/, fees/, akilimo/)
├── log/
│   └── supervisor/            ← Bind-mounted log dirs (fees.prod/, fees.dev/)
├── IMPROVEMENTS.md            ← reliability/security checklist
├── BACKLOG.md                 ← deferred work items
└── .backup-example            ← copy to .backup (backup credentials, gitignored)
```

EMQX deployment and WSS proxy routing are documented in
[`docs/mqtt.md`](docs/mqtt.md).

---

## Architecture

### Networks

| Network | Scope | Managed by |
|---|---|---|
| `dokploy-network` | External — inter-stack communication | Dokploy (created on install) |
| `internal` | Shared fixed-name network used by multiple stacks | Docker Compose |

Create `dokploy-network` manually when running without Dokploy:
```bash
docker network create dokploy-network
```

### Reverse Proxy & TLS

Public HTTP services are bound to host ports, usually on `127.0.0.1`. Each stack keeps the relevant routing snippets in `stacks/<name>/Caddyfile`; merge those snippets into the host Caddyfile. For Activepieces, `flow.munywele.co.ke` routes to `127.0.0.1:9710`.

Validate the merged host configuration before restarting it:

```bash
caddy validate --config /etc/caddy/Caddyfile
sudo systemctl restart caddy
```

### Bind Mount Paths

Bind mount paths in each compose file are **relative to that compose file's directory**. Config used by one stack lives in that stack's folder (databases, observability/*). Only config shared by several services stays under `config/`, referenced with `../../`:

```yaml
# From stacks/observability/loki/docker-compose.yml (stack-local config):
- ./loki-config.yaml:/etc/loki/local-config.yaml:ro       ✓
# From a stack that mounts shared config:
- ../../config/supervisor/common:/etc/supervisor/conf.d   ✓
- ./config/supervisor/common:/etc/supervisor/conf.d       ✗  (resolves to stacks/<stack>/config/...)
```

### PostgreSQL Initialisation

On first start (empty data volume) postgres runs `stacks/databases/postgres/init/` in sorted order:

| Script | Purpose |
|---|---|
| `00-extensions.sql` | Enables `uuid-ossp` and `pg_stat_statements` on the primary DB |
| `01-databases.sh` | Creates each database in `ADDITIONAL_DBS`; enables `uuid-ossp` on each |

### Cross-Stack Volumes

| Volume | Created by | Consumed by | Purpose |
|---|---|---|---|
| `uploads` | farm | — | Farm uploads |
| `fuelrod-uploads` | fuelrod/api | — | Fuelrod uploads |

Application services write logs to Docker stdout. Alloy discovers the selected Fuelrod, Fees, Fees Dev, and Akilimo containers through the Docker socket and forwards their logs to Loki. Netdata monitors host and Docker metrics independently.

---

## First-time Setup

```bash
# 1. Install Dokploy on the server (creates dokploy-network)
curl -sSL https://get.dokploy.com | sh

# 2. Copy and configure env files for each stack
for stack in databases/postgres databases/mariadb databases/mssql cache activepieces automation observability/monitoring observability/grafana observability/loki observability/prometheus observability/beszel observability/netdata observability/dozzle fuelrod/api fuelrod/portal fuelrod/gateway farm akilimo/api akilimo/mcp akilimo/use-uptake fees/prod fees/dev sonar metabase mail mqtt kvuno sentry; do
  cp stacks/$stack/.env.example stacks/$stack/.env
done
# Edit each .env — replace all placeholder values and domains

# 3. Deploy stacks in order (see Deployment Order below)
```

---

## Deployment Order

```bash
# 1. External network required by the stacks
docker network create dokploy-network

# 2. Databases — must be first for PostgreSQL/MariaDB consumers
docker compose -f stacks/databases/postgres/docker-compose.yml up -d
docker compose -f stacks/databases/mariadb/docker-compose.yml up -d
docker compose -f stacks/databases/mssql/docker-compose.yml up -d   # local development only

# 3. Cache — separate Redis stack
docker compose -f stacks/cache/docker-compose.yml up -d

# 4. Automation / Activepieces
docker compose -f stacks/automation/docker-compose.yml up -d
docker compose -f stacks/activepieces/docker-compose.yml up -d

# 5. Monitoring, Beszel, Netdata, and applications
docker compose -f stacks/observability/monitoring/docker-compose.yml up -d
docker compose -f stacks/observability/beszel/docker-compose.yml up -d
docker compose -f stacks/observability/netdata/docker-compose.yml up -d
docker compose -f stacks/fuelrod/api/docker-compose.yml up -d
docker compose -f stacks/fuelrod/portal/docker-compose.yml up -d
docker compose -f stacks/farm/docker-compose.yml up -d
docker compose -f stacks/akilimo/api/docker-compose.yml up -d
docker compose -f stacks/akilimo/mcp/docker-compose.yml up -d   # MCP server, agent web UI, weather and agriculture MCPs (needs the akilimo API)
docker compose -f stacks/fees/prod/docker-compose.yml up -d
docker compose -f stacks/fees/dev/docker-compose.yml up -d
docker compose -f stacks/kvuno/docker-compose.yml up -d
docker compose -f stacks/sentry/docker-compose.yml up -d
```

`activepieces` must exist in PostgreSQL before starting the Activepieces stack. Adding it to `ADDITIONAL_DBS` only creates it when `pgdata-main` is empty; on an existing database volume, create it explicitly with the shared PostgreSQL owner.

---

## Accessing Internal Tools via SSH Tunnel

**Adminer**, **RedisInsight**, and **Dozzle** are not exposed through Caddy. They bind only to `127.0.0.1` on the server and are accessed by forwarding a local port over SSH. This means no public URL or TLS certificate is needed.

### Bring up the stack

```bash
# On the server — deploy only when needed
docker compose -f stacks/db-tools/docker-compose.yml up -d   # Adminer + RedisInsight
docker compose -f stacks/observability/dozzle/docker-compose.yml up -d     # Dozzle
```

### Open the SSH tunnel

Run this on your **local machine**:

```bash
# Adminer (postgres / mariadb GUI) — opens at http://localhost:8080
ssh -L 8080:localhost:8080 user@your-server.munywele.co.ke

# RedisInsight — opens at http://localhost:5540
ssh -L 5540:localhost:5540 user@your-server.munywele.co.ke

# Dozzle (container log viewer) — opens at http://localhost:9999
ssh -L 9999:localhost:9999 user@your-server.munywele.co.ke

# All three at once (single SSH session)
ssh -L 8080:localhost:8080 \
    -L 5540:localhost:5540 \
    -L 9999:localhost:9999 \
    user@your-server.munywele.co.ke
```

Open your browser while the SSH session is active. The tunnel closes when you exit the session.

### Take down when done

```bash
# On the server — never leave these running unattended
docker compose -f stacks/db-tools/docker-compose.yml down
docker compose -f stacks/observability/dozzle/docker-compose.yml down
```

### Add to SSH config (optional convenience)

In `~/.ssh/config` on your local machine:

```
Host munywele-tools
    HostName your-server.munywele.co.ke
    User your-user
    LocalForward 8080 localhost:8080
    LocalForward 5540 localhost:5540
    LocalForward 9999 localhost:9999
```

Then just run `ssh munywele-tools` and all ports are forwarded automatically.

---

## Stack Setup Guides

Use the stack-local guide when configuring or troubleshooting a specific stack:

- [Fees production](stacks/fees/prod/README.md) and [Fees development](stacks/fees/dev/README.md) — independent Fee Syncer deployments.
- [Activepieces](stacks/activepieces/README.md) — app/worker split, database setup, secrets, and worker token.
- [Netdata](stacks/observability/netdata/README.md) — host metrics, privileged mounts, and Caddy access.
- [Monitoring](stacks/observability/monitoring/README.md) — Grafana, Prometheus, Loki, Alloy, and log UI.

## Environment Files

Each stack has its own `.env` (gitignored) sourced from `.env.example`. Stacks sharing postgres credentials must use matching values — copy from `stacks/databases/postgres/.env`.

| Stack | Key variables |
|---|---|
| `databases/postgres` | `POSTGRES_USER/PASSWORD/DB`, `ADDITIONAL_DBS` |
| `databases/mariadb` | `MARIADB_*` |
| `databases/mssql` | `MSSQL_SA_PASSWORD`, `MSSQL_PID` |
| `cache` | `REDIS_PASSWORD`, `REDIS_DEV_PASSWORD` |
| `automation` | `POSTGRES_*` (must match databases/postgres), n8n runtime settings |
| `activepieces` | `AP_FRONTEND_URL`, `AP_ENCRYPTION_KEY`, `AP_JWT_SECRET`, `AP_WORKER_TOKEN`, `POSTGRES_*`, optional `REDIS_PASSWORD` |
| `observability/monitoring` | `GRAFANA_*`, `LOKI_*`, shared `POSTGRES_*` and `REDIS_PASSWORD` for exporters |
| `observability/beszel` | `BESZEL_*`, host port `9625` |
| `observability/netdata` | `NETDATA_*` |
| `fees/prod` | Production Fee Syncer settings |
| `fees/dev` | Development Fee Syncer settings |
| `fuelrod/api`, `fuelrod/portal`, `fuelrod/gateway` | `FUELROD_TAG`, `PORTAL_TAG`, `FUELROD_DOMAIN`, `PORTAL_DOMAIN`, `GATEWAY_DOMAIN` (see each stack's `.env.example`) |
| `farm` | `FARM_TAG`, `POSTGRES_*`, `JWT_SECRET`, `DEFAULT_PASSWORD` |
| `akilimo/api`, `akilimo/use-uptake` | `AKILIMO_TAG`, `USE_UPTAKE_TAG`, `AKILIMO_DOMAIN`, `MARIADB_*` |
| `akilimo/mcp` | `AKILIMO_MCP_TAG`, `AKILIMO_WEB_TAG`, `AKILIMO_WEATHER_TAG`, `AKILIMO_AGRICULTURE_TAG`, `AKILIMO_MCP_*` |
| `kvuno` | `KVUNO_API_KEY`, `KVUNO_DOMAIN`, `DB_*`, `REDIS_*` |
| `kvuno-ui` | `KVUNO_WEB_*` |
| `sentry` | `DB_*`, `REDIS_*`, `DJANGO_SECRET_KEY`, `SENTRY_URL`, `MAILGUN_*` |
| `sonar` | `SONAR_TAG`, `SONAR_DOMAIN`, `POSTGRES_*` |
| `metabase` | `METABASE_DOMAIN`, `POSTGRES_*` |
| `mail` | `MAILPIT_DOMAIN` |
| `db-tools` | `ADMINER_DEFAULT_SERVER`, `ADMINER_DESIGN` |
| `observability/dozzle` | `DOZZLE_HOSTNAME` |

---

## Backup & Restore

The repository does not contain an active backup or migration toolchain. Use the database tooling appropriate for the deployment, and keep PostgreSQL/MariaDB backups outside Git. Never commit backup data or credentials.

---

## Caddy

Caddy is used as the host-level reverse proxy for WordPress-based stacks (Akilimo, and others as added). Each stack that uses Caddy keeps its own `Caddyfile` inside the stack directory (e.g. `stacks/akilimo/api/Caddyfile`). Copy the relevant blocks into the host's global Caddyfile.

### Common Commands

Validate config before applying (dry run):
```bash
caddy validate --config /etc/caddy/Caddyfile
```

Format / auto-indent the Caddyfile in place:
```bash
caddy fmt --overwrite /etc/caddy/Caddyfile
```

Restart Caddy after validation:
```bash
sudo systemctl restart caddy
```

Stop / start:
```bash
sudo systemctl stop caddy
sudo systemctl start caddy
```

Enable Caddy to start on boot:
```bash
sudo systemctl enable caddy
```

Check service status and tail logs:
```bash
sudo systemctl status caddy
sudo journalctl -u caddy -f
```

Inspect the adapted (parsed) config:
```bash
caddy adapt --config /etc/caddy/Caddyfile --pretty
```

View Caddy version:
```bash
caddy version
```

Run Caddy in the foreground (useful for debugging):
```bash
sudo caddy run --config /etc/caddy/Caddyfile
```

Create the log directory if missing (fixes log writer errors on first run):
```bash
sudo mkdir -p /var/log/caddy
sudo chown -R caddy:caddy /var/log/caddy
```

### File Permissions for PHP-FPM Mounts

Directories are owned by `akilimo:akilimo`. The `www-data` user (PHP-FPM inside the container) is added to the `akilimo` group and gets write access via group permissions. The setgid bit (`s`) ensures files created by `www-data` inherit the `akilimo` group so the host user retains full control.

Run once on the host:
```bash
# Grant www-data group membership
sudo usermod -aG akilimo www-data
```

```bash
# Set ownership and permissions (drwxrwsr-x = 2775)
sudo chown -R akilimo:akilimo /data/extra_storage/services/akilimo
sudo chown -R akilimo:akilimo /data/extra_storage/services/portal
sudo chown -R akilimo:akilimo /data/extra_storage/services/new_akilimo
sudo chown -R akilimo:akilimo /data/extra_storage/services/agwise_site
sudo chmod -R 2775 /data/extra_storage/services/akilimo
sudo chmod -R 2775 /data/extra_storage/services/portal
sudo chmod -R 2775 /data/extra_storage/services/new_akilimo
```

### WordPress File Permissions

The `wordpress:php8.4-fpm` container runs as `www-data` (uid `33`). Because the WordPress directories are bind-mounted from the host, all files must be owned by uid `33` on the host — group membership tricks do not cross the container boundary.

**Fix `wp-content/upgrade` not writable:**
```bash
sudo mkdir -p /data/extra_storage/services/akilimo/wp-content/upgrade
sudo mkdir -p /data/extra_storage/services/portal/wp-content/upgrade
sudo mkdir -p /data/extra_storage/services/new_akilimo/wp-content/upgrade
sudo chown 33:33 /data/extra_storage/services/akilimo/wp-content/upgrade
sudo chown 33:33 /data/extra_storage/services/portal/wp-content/upgrade
sudo chown 33:33 /data/extra_storage/services/new_akilimo/wp-content/upgrade
```

**Fix core WordPress files not writable (full reset):**
```bash
# akilimo-site
sudo chown -R 33:33 /data/extra_storage/services/akilimo
sudo find /data/extra_storage/services/akilimo -type d -exec chmod 755 {} \;
sudo find /data/extra_storage/services/akilimo -type f -exec chmod 644 {} \;

# akilimo-portal
sudo chown -R 33:33 /data/extra_storage/services/portal
sudo find /data/extra_storage/services/portal -type d -exec chmod 755 {} \;
sudo find /data/extra_storage/services/portal -type f -exec chmod 644 {} \;

# new-akilimo
sudo chown -R 33:33 /data/extra_storage/services/new_akilimo
sudo find /data/extra_storage/services/new_akilimo -type d -exec chmod 755 {} \;
sudo find /data/extra_storage/services/new_akilimo -type f -exec chmod 644 {} \;

# agwise
sudo chown -R 33:33 /data/extra_storage/services/agwise
sudo find /data/extra_storage/services/agwise -type d -exec chmod 755 {} \;
sudo find /data/extra_storage/services/agwise -type f -exec chmod 644 {} \;

```

> **Note:** `755` on directories and `644` on files is the standard WordPress permission pattern. After running this, WordPress auto-updates, plugin installs, and theme uploads will work correctly.

---

### Stack Caddyfiles

Each stack keeps its own Caddyfile. Copy the relevant blocks into the host's global Caddyfile.

| Stack | Service | Caddyfile | Port |
|---|---|---|---|
| akilimo | API | `stacks/akilimo/api/Caddyfile` | `90xx` (PHP-FPM), `91xx` (API) |
| akilimo-mcp | MCP server (`akilimo-mcp.akilimo.org`) | `stacks/akilimo/mcp/Caddyfile` | `9101` |
| akilimo-mcp | Agent web UI (`agent.akilimo.org`) | `stacks/akilimo/mcp/Caddyfile` | `9102` |
| fuelrod/api | API | `stacks/fuelrod/api/Caddyfile` | `92xx` |
| farm | API | `stacks/farm/Caddyfile` | `93xx` |
| fees-prod | Fee Syncer production | `stacks/fees/prod/Caddyfile` | `9400` |
| fees-dev | Fee Syncer development | `stacks/fees/dev/Caddyfile` | `9401` |
| use-uptake | Web | `stacks/akilimo/use-uptake/Caddyfile` | `95xx` |
| monitoring | Grafana | `stacks/observability/monitoring/Caddyfile` | `9600` |
| netdata | Host metrics | `stacks/observability/netdata/Caddyfile` | `19999` |
| automation | n8n | `stacks/automation/Caddyfile` | `9700` |
| activepieces | Activepieces app | `stacks/activepieces/Caddyfile` | `9710` |
| kvuno | API | `stacks/kvuno/Caddyfile` | `9800` |
| kvuno | Web | `stacks/kvuno/Caddyfile` | `9801` |
| sentry | API | Snippet in `config/caddy/snippets/domains/sentry.caddy` | `9805` |

---

## Versioning & CI

- Commits to `main` trigger automatic SemVer tagging via `masgeek/github-tag-action`
- Commit message prefixes drive version bumps: `fix:` → patch, `feat:` → minor, `BREAKING CHANGE:` → major
- Renovate Bot manages Docker image tag updates
- PRs from non-owner actors are auto-approved by the `pr-automation` workflow
