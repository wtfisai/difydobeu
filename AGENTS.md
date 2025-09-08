# Repository Guidelines

## Project Structure & Module Organization
- `stacks/` — Docker Compose stacks (e.g., `dify-platform.yml`, `portainer-be-enhanced.yml`, `monitoring-stack.yml`). Follow pattern: `stacks/<service>-<variant>.yml`.
- `scripts/` — Deployment and utilities (e.g., `deploy.sh`, `production-deploy.sh`, `export-stack.sh`).
- `tests/` — Lightweight validation tests for stacks (Python + PyYAML).
- `docs/` — Reference docs and checklists; see `PRODUCTION_CHECKLIST.md` and `FINAL_DEPLOYMENT_GUIDE.md`.
- `claude-config/` and `.claude/` — Agent configuration and guidance.

## Build, Test, and Development Commands
- Bootstrap env: `cp .env.example .env` then `./configure-env.sh` (interactive) or `./scripts/configure-registries.sh`.
- Validate stacks: `docker compose -f stacks/<file>.yml config` or validate all: `find stacks -name "*.yml" -exec docker compose -f {} config --quiet \;`.
- Deploy (local/server): `./scripts/deploy.sh production|development|ha [--dry-run] [--domain <host>] [--nodes N]`.
- Production helper: `./scripts/production-deploy.sh [--generate-secrets|--security-scan-only|--skip-security-scan]`.
- Tests: `pip install -r tests/requirements.txt && python -m pytest` (or `python -m unittest`).

## Coding Style & Naming Conventions
- YAML: 2‑space indent; lowercase keys; group `services`, `networks`, `volumes`; reuse anchors (e.g., `x-shared-env`).
- Shell: Bash with `set -e`; descriptive functions; file names `scripts/<action>-<target>.sh`.
- Python (tests): PEP 8, files `tests/test_<stack>.py`; clear test names describing the stack aspect validated.

## Testing Guidelines
- Frameworks: `pytest` or `unittest` with `pyyaml` for parsing Compose files.
- Scope: Assert critical env, ports, healthchecks, and network/volume wiring; prefer fast, deterministic checks.
- Run: `cd tests && python -m pytest` and spot‑check changed stacks with `docker compose -f stacks/<file>.yml config`.

## Commit & Pull Request Guidelines
- Commits: Prefer Conventional Commits (`feat:`, `fix:`, `chore:`). Sign commits (GPG) and never commit secrets; use `.env` and Vault.
- PRs: Include summary, motivation, affected stacks/scripts, test results, and `config` validation output; link issues and attach logs/screenshots for failures.

## Architecture Overview
- Path: Internet → Caddy (SSL) → app/monitoring/db services on segmented Docker overlay networks.
- Networks: isolate by concern (e.g., `dify_network`, `monitoring_network`, `portainer_network`).
- Persistence: named volumes for stateful services; healthchecks on critical containers.
- Secrets: injected via environment and Vault; no plaintext secrets in Compose files.

## CI/CD Overview (.github)
- Workflow: "Security & Production Readiness" runs on pushes/PRs to `main` and `develop`.
- Scans: Trivy filesystem scan (SARIF upload), Hadolint for Dockerfiles, TruffleHog for secrets.
- Validation: parse all `stacks/*.yml` with `docker compose config`; dry‑run `scripts/deploy.sh` for `production|development|ha`.
- Compliance: checks required files and `.env.example` vars; ensures `scripts/*.sh` are executable.
- Integrity: GPG signature verification on PR commits.
- Dependency updates: `dependabot.yml` configured; follow PR template and CODEOWNERS review gates.

## Security & Configuration Tips
- Use `./scripts/production-deploy.sh --security-scan-only` before production.
- Keep secrets out of Git; configure via `.env` and Vault; review `PRODUCTION_CHECKLIST.md` before go‑live.
