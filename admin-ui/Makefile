# The admin engine: config models, reconciler, CLI and the admin API. The portal
# UI is the AI platform simulation (../../ai-platform-simulation), which mounts
# this package's API under /api/admin.
ENV ?= dev

.PHONY: install plan check

install:
	cd backend && uv sync

plan:
	cd backend && uv run reconcile $(ENV) plan

check:
	cd backend && uv run ruff check . && uv run ruff format --check . && uv run mypy src && uv run pytest -q --cov
