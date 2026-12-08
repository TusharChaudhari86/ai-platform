"""reconcile <env> plan | apply --fingerprint F [--confirm-deletes] | outputs | approve F | request F

The admin UI is the usual way; the CLI does the same for scripts. apply needs the
fingerprint a plan printed, so nothing is applied that was not reviewed.
"""

import argparse
import json
import sys
from collections.abc import Callable

from admin_ui.config import ConfigError
from admin_ui.engine import ApplyError
from admin_ui.service import ApprovalError, Service


def run(argv: list[str], make: Callable[[str], Service]) -> int:
    parser = argparse.ArgumentParser(prog="reconcile", description=__doc__)
    parser.add_argument("env", choices=["dev", "uat", "nonprod", "prod"])
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("plan")
    sub.add_parser("outputs")
    for name in ("request", "approve"):
        sub.add_parser(name).add_argument("fingerprint")
    applying = sub.add_parser("apply")
    applying.add_argument("--fingerprint", required=True)
    applying.add_argument("--confirm-deletes", action="store_true")
    args = parser.parse_args(argv)
    service = make(args.env)
    try:
        if args.command == "plan":
            result = service.plan()
            for change in result.changes:
                print(f"{change.action:7} {change.kind:20} {change.target}  {change.detail}")
            print(f"{len(result.changes)} change(s); fingerprint {result.fingerprint}")
        elif args.command == "apply":
            done = service.apply(args.fingerprint, args.confirm_deletes)
            print(f"applied {len(done)} change(s); outputs in {service.workspace.outputs}")
        elif args.command == "outputs":
            service.write_outputs()
            print(service.workspace.outputs)
        elif args.command == "request":
            print(json.dumps(service.request_approval(args.fingerprint)))
        else:
            print(json.dumps(service.approve(args.fingerprint)))
    except (ConfigError, ApplyError, ApprovalError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    return 0


def main() -> None:
    from admin_ui.wiring import production_service

    sys.exit(run(sys.argv[1:], production_service))
