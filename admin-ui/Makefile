# Local admin UI: build the frontend, serve it with the API on 127.0.0.1.
ENV ?= dev
PORT ?= 8600

.PHONY: install build run plan check

install:
	cd backend && uv sync
	cd frontend && pnpm install

build:
	cd frontend && pnpm build

# Opens nothing itself: browse to http://127.0.0.1:$(PORT)/ (az login first).
run: build
	cd backend && uv run admin-ui $(ENV) --port $(PORT)

plan:
	cd backend && uv run reconcile $(ENV) plan

check:
	cd backend && uv run ruff check . && uv run ruff format --check . && uv run mypy src && uv run pytest -q --cov
	cd frontend && pnpm lint && pnpm typecheck && pnpm test
