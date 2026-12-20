# Repository Guide

## Source Of Truth

- This is a collection of independent Docker Compose projects under `stacks/<name>/` or, for grouped products (`fuelrod`, `fees`, `akilimo`, `observability`, `databases`), `stacks/<group>/<name>/`, not an application with a repository-wide build or test suite.
- Trust compose files, stack `.env.example` files, Caddyfiles, and scripts over `README.md`, `CLAUDE.md`, and `docs/deployment.md`; verify any prose that conflicts with those executable sources.
- Public HTTP services currently bind host ports, usually on `127.0.0.1`, and are routed by snippets in `stacks/<name>/Caddyfile`. Compose files do not define Traefik labels. Merge snippets into the host Caddyfile rather than editing an assumed generated config.

## Validate Changes

- Use the stack's actual `.env`; `${VAR:?message}` in Compose is authoritative because several examples omit or misname required variables.
- Validate one stack without printing resolved secrets:
  `docker compose --env-file stacks/<stack>/.env -f stacks/<stack>/docker-compose.yml config --quiet`
- Inspect focused output with `config --services` or `config --images`. Operate on one service with `up -d <service>`, `logs -f <service>`, or `ps` using the same `--env-file` and `-f` arguments.
- Do not add `--project-directory .`: bind sources such as `../../config/...` and stack-local environment loading rely on the stack directory as the project base.
- Shell-only verification is `bash -n scripts/*.sh stacks/databases/postgres/init/*.sh`; use `shellcheck` when installed. Preserve LF endings for shell files (`.gitattributes`).
- Validate a stack Caddyfile with `caddy adapt --config stacks/<stack>/Caddyfile --adapter caddyfile`; validate the merged host config before reload with `caddy validate --config /etc/caddy/Caddyfile`.

## Runtime Wiring

- `dokploy-network` is external and must already exist; without Dokploy create it with `docker network create dokploy-network`.
- `stacks/databases/{postgres,mariadb,mssql}/` are three independent stacks, each deployed on its own with its own `.env` (e.g. `docker compose -f stacks/databases/postgres/docker-compose.yml up -d`). MSSQL was folded in from the old `stacks/mssql`. Compose project names are `postgres`, `mariadb`, `mssql`; moving from the old combined `databases` project needs `docker compose -p databases down` first (fixed container names; named volumes are kept).
- Deploy `databases/postgres` and `databases/mariadb` before PostgreSQL/MariaDB consumers and deploy `cache` separately before Redis consumers. Redis is not part of `databases`.
- PostgreSQL files in `stacks/databases/postgres/init/` and `ADDITIONAL_DBS` run only when `pgdata-main` is empty. Later environment changes do not create databases automatically.
- The network key `internal` usually has explicit `name: internal`, so it is shared across Compose projects despite older docs calling it private per-stack.
- Explicit container, network, and volume names bypass Compose project isolation; do not assume parallel copies of a stack are safe.
- Application logs are emitted to Docker stdout and collected by Alloy into Loki. Farm's `uploads` and Fuelrod's `fuelrod-uploads` remain separate data volumes. The separate Netdata stack handles host and container metrics; it does not replace Loki.
- Netdata uses host PID/network access, the Docker socket, `SYS_ADMIN`, and `SYS_PTRACE`; its web listener is constrained to `127.0.0.1` and exposed publicly only through Caddy.
- The monitoring stack includes privileged cAdvisor; its Docker and host mounts are intentional and should not be removed without replacing the container dashboard.
- Grafana is the browser UI for Loki logs; its Caddy route is `logs.munywele.co.ke` and the app is bound to `127.0.0.1:9600`.
- Database ports (PostgreSQL `5432`, PgBouncer `6432`, MariaDB `3306`, MSSQL `1433`) bind `127.0.0.1` only; other stacks reach them over `dokploy-network`. Mailpit SMTP `1025` still binds all interfaces.

## Safety And Workflow

- Never commit real `.env` files, root `.backup`, credentials, certificates, logs, uploads, downloads, or database backup/restore data. `.Renviron` is not ignored, and the Agwise Compose file currently does not load it.
- Do not run `scripts/dokploy-uninstaller.sh` during normal work; it removes all Docker containers, networks, volumes, configs, and secrets on the host.
- Do not run `scripts/auto-git-backup.sh` during normal work; it stages all files, commits, rebases, pushes, changes global Git configuration, and may remove a Git lock.
- Commit only when requested. Use Conventional Commits and split unrelated changes; `fix:` drives patch releases, `feat:` minor releases, and breaking changes must use `!` and/or a `BREAKING CHANGE:` footer.
- `.github/workflows/release.yml` is the only workflow that tags and releases on pushes to `main`.
- If the SonarQube MCP is available, follow `.github/instructions/sonarqube_mcp.instructions.md`, including disabling automatic analysis during edits and analyzing changed code before re-enabling it.

## Layout And Extra Commands

- `scripts/validate-compose.sh [stack ...]` renders every stack and is run by CI (`validate-compose.yml`).
- Deploy order: `databases` → `cache` → consumers; `akilimo/api` before `akilimo/mcp` and `akilimo/use-uptake`. Other stacks are order independent.
- `scripts/deploy-caddy.sh` (root-only) installs `config/caddy` into `/etc/caddy` and hard-restarts Caddy. Backups run through the external `fuelrod-backup` tool, configured by `.backup` (copy `.backup-example`) and driven by `scripts/autobackup.sample.sh`; `db-backup/`, `db-restore/`, `uploads/` and `downloads/` hold data and stay out of Git.
- `stacks/<name>/docker-compose.yml` is self-contained apart from `budget` and `invoice`, which `include:`/`extends:` files under `services/`; bind paths are relative to it. Config used by a single stack lives in that stack's folder; only config shared by several services lives in `config/` and is referenced as `../../config/...`.
- `config/caddy/` holds the host Caddyfile, with per-domain snippets in `snippets/domains/*.caddy` and a custom Caddy build (see `docs/caddy-builder.md`).
- `config/supervisor/<app>/` has one `.conf` per process for Laravel apps (Fuelrod, Fees, Akilimo). No compose file in this repo currently mounts it, so confirm how it is deployed before editing or deleting. Retired processes were removed, not kept in `disabled/`.
- Monitoring config lives in each stack folder (`stacks/observability/grafana/{provisioning,dashboards}`, `stacks/observability/loki/loki-config.yaml`, `stacks/observability/prometheus/{prometheus.yml,rules}`, `stacks/observability/monitoring/{blackbox.yml,agent/config.alloy}`); Postgres and MariaDB config and init scripts live in their own `stacks/databases/<db>/` folder.
- `docs/` (ports, Redis instances, MQTT, deployment) may be stale; prefer compose files.
- Fuelrod lives in `stacks/fuelrod/{api,portal}/` (independent stacks); Fees in `stacks/fees/{prod,dev}/`; Akilimo in `stacks/akilimo/{api,mcp,use-uptake}/`; the SMS gateway in `stacks/fuelrod/gateway/`.
- `stacks/databases/<db>/` keep their config files next to the compose file (`postgres.conf`, `postgres/init/`, `mariadb.cnf`, `mssql.conf`), mounted as read-only bind mounts.
- Postgres archives WAL to the `pg-wal-archive` volume (`/wal-archive`, `archive_mode=on`); the external backup tool must collect and prune it, and `archive_mode` changes need a restart.
- Each stack has a gitignored `.env` and a tracked `.env.example`; stacks sharing Postgres credentials must match `stacks/databases/postgres/.env`.
- SonarQube MCP: use USER tokens (project tokens give "Not authorized") and find project keys with `search_my_sonarqube_projects`.

<!-- handoff:learnings:begin -->
## Session Learnings (auto-updated by handoff)

### Implicit Rules
- Repo is independent Docker Compose stacks under stacks/<name>/; no global build or tests
- Validate: docker compose --env-file stacks/<s>/.env -f stacks/<s>/docker-compose.yml config --quiet
- Conventional Commits; fix=patch, feat=minor, ! or BREAKING CHANGE=major; release workflow on push to main
- Never use worktrees; never add Claude co-author trailer or Generated-with lines
- Alloy config strings are double-quoted with escape processing; regex backslashes need doubling

### Key Decisions
- Decision: stack-local config beside compose file — Reason: user asked, mirrors databases stacks
- Decision: keep config/caddy and config/supervisor — Reason: caddy deployed via deploy-caddy.sh; supervisor mounting unverified
- Decision: no Co-Authored-By trailer — Reason: global CLAUDE.md forbids it, overrides reminder
- Decision: commits marked ! (breaking) — Reason: repo release flow; triggers major release on main, user may want to drop
- Decision: left config/supervisor active confs and 4 unused caddy header snippets — Reason: possibly defined/used on server only

<!-- handoff:learnings:end -->
