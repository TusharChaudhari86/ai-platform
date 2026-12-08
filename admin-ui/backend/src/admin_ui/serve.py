"""admin-ui <env> [--port 8600]: the local admin UI on 127.0.0.1 only."""

import argparse
from pathlib import Path

import uvicorn

from admin_ui.web import create_app
from admin_ui.wiring import ADMIN_UI, production_service

STATIC = ADMIN_UI / "frontend" / "out"


def main() -> None:
    parser = argparse.ArgumentParser(prog="admin-ui", description=__doc__)
    parser.add_argument("env", choices=["dev", "uat", "nonprod", "prod"])
    parser.add_argument("--port", type=int, default=8600)
    args = parser.parse_args()
    app = create_app(production_service(args.env), static_dir=Path(STATIC))
    print(f"Admin UI for {args.env}: http://127.0.0.1:{args.port}/  (Ctrl+C to stop)")
    uvicorn.run(app, host="127.0.0.1", port=args.port, log_level="warning")
