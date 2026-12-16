# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

@AGENTS.md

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
