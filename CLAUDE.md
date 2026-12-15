# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

@AGENTS.md

AGENTS.md is the source of truth for validation commands, runtime wiring, networking, safety rules and commit/release workflow. Only repo-orientation details it lacks are below.

## Extra commands

```bash
scripts/validate-compose.sh [stack ...]   # renders every stack; also run by CI (validate-compose.yml)
docker compose -f stacks/<name>/docker-compose.yml up -d [service]
```

Deploy order: `databases` → `cache` → consumers; `akilimo` before `akilimo-mcp` and `use-uptake`. Other stacks are order independent.

`scripts/deploy-caddy.sh` (root-only) installs `config/caddy` into `/etc/caddy` and hard-restarts Caddy. Only backup samples exist (`scripts/autobackup.sample.sh`); `db-backup/`, `db-restore/`, `uploads/`, `downloads/` hold data and stay out of Git.

## Layout

- `stacks/<name>/docker-compose.yml` is self-contained (no `include:`); bind paths are relative to it, so shared config is `../../config/...`. Stacks with public services also carry a `Caddyfile` snippet.
- `config/caddy/` — host Caddyfile; per-domain snippets in `snippets/domains/*.caddy`; custom Caddy build (see `docs/caddy-builder.md`).
- `config/supervisor/<app>/` — one `.conf` per process for Laravel apps (Fuelrod, Fees, Akilimo), bind-mounted into containers.
- `config/monitoring/` — Prometheus, Loki, Grafana, Alloy (`agent/config.alloy`); `config/init/pgsql/` — Postgres init (`ADDITIONAL_DBS` creates databases, first start only).
- `docs/` — ports, Redis instances, MQTT, deployment notes (may be stale; prefer compose files).
- Fuelrod is split into `fuelrod-api` and `fuelrod-portal`; Fees into `fees-prod`/`fees-dev`.
- Each stack has a gitignored `.env` and tracked `.env.example`; stacks sharing Postgres credentials must match `stacks/databases/.env`.

## SonarQube MCP (if available)

Follow `.github/instructions/sonarqube_mcp.instructions.md`. Use USER tokens (project tokens give "Not authorized") and look up project keys with `search_my_sonarqube_projects`.
