# Monitoring

This stack runs Alloy and the metric exporters. Grafana, Prometheus, and Loki run in separate stacks on the shared `internal` network.

- Alloy reads selected Docker container logs and sends them to Loki.
- Loki stores logs and serves LogQL queries.
- Prometheus stores metrics scraped from Caddy, Loki, Alloy, Node Exporter, PostgreSQL, Redis, and Blackbox Exporter.
- Node Exporter provides host CPU, memory, disk, filesystem, and network metrics.
- Blackbox Exporter checks public service availability and TLS certificate validity.
- Grafana provides the log and metrics UI at `127.0.0.1:9600` from the separate `grafana` stack.
- Prometheus stores metrics in the separate `prometheus` stack.

## Setup

```bash
cp .env.example .env
# Set POSTGRES_USER, POSTGRES_PASSWORD, and REDIS_PASSWORD. Grafana and Prometheus settings live in their own stacks.
docker compose --env-file .env config --quiet
docker compose up -d
```

Start the separate Grafana, Prometheus, and Loki stacks before or alongside this stack. All stacks share the named `internal` network and their service names.

The Caddy route is `logs.munywele.co.ke`; merge `Caddyfile` into the host Caddyfile. Grafana handles application authentication.

## Verify

```bash
curl http://127.0.0.1:3100/ready
curl http://127.0.0.1:9090/-/ready
curl http://127.0.0.1:9600/api/health
```

The first check targets the separate Loki stack.

Loki retention is `48h` by default. Alloy drops health-check requests, favicon requests, and log lines over `32 KB` before ingestion.

Preloaded dashboards include Application Logs, Caddy, Prometheus, Loki Health, Docker Containers, PostgreSQL, Redis Cache, and Domain Health. Domain Health uses Blackbox Exporter metrics for reachability, status codes, redirects, HTTP version, latency, and certificate expiry. Prometheus rules also alert on unreachable domains, server errors, and certificates expiring within 14 days.

Prometheus, Grafana, and Loki retain their named volumes. Do not add `--volumes` during normal teardown.

The Docker dashboard uses privileged cAdvisor. Node Exporter runs with host PID and read-only host mounts. Blackbox Exporter uses `stacks/observability/monitoring/blackbox.yml` to probe public HTTPS services and certificate health. The PostgreSQL exporter uses the shared database credentials, and the Redis exporter uses the production cache password.
