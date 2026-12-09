"""reconcile <env> outputs | plan --rebuild | apply --rebuild --fingerprint F [--confirm-deletes]
reconcile <env> request F | approve F

Day to day, Entra and APIM are edited live in the portal; `outputs` refreshes
state/<env>/outputs.json from them. plan/apply rebuild an environment from the config
files and need --rebuild, because they would overwrite live edits. apply needs the
fingerprint a plan printed, so nothing is applied that was not reviewed.
"""

import argparse
import json
import sys
from collections.abc import Callable

from admin_ui.engine import ApplyError
from admin_ui.service import ApprovalError, Service


def run(argv: list[str], make: Callable[[str], Service]) -> int:
    parser = argparse.ArgumentParser(prog="reconcile", description=__doc__)
    parser.add_argument("env", choices=["dev", "uat", "nonprod", "prod"])
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("plan").add_argument("--rebuild", action="store_true")
    sub.add_parser("outputs")
    for name in ("request", "approve"):
        sub.add_parser(name).add_argument("fingerprint")
    applying = sub.add_parser("apply")
    applying.add_argument("--fingerprint", required=True)
    applying.add_argument("--confirm-deletes", action="store_true")
    applying.add_argument("--rebuild", action="store_true")
    args = parser.parse_args(argv)
    service = make(args.env)
    try:
        if args.command == "plan":
            result = service.plan(rebuild=args.rebuild)
            for change in result.changes:
                print(f"{change.action:7} {change.kind:20} {change.target}  {change.detail}")
            print(f"{len(result.changes)} change(s); fingerprint {result.fingerprint}")
        elif args.command == "apply":
            done = service.apply(args.fingerprint, args.confirm_deletes, rebuild=args.rebuild)
            print(f"applied {len(done)} change(s); outputs in {service.workspace.outputs}")
        elif args.command == "outputs":
            service.write_outputs()
            print(service.workspace.outputs)
        elif args.command == "request":
            print(json.dumps(service.request_approval(args.fingerprint)))
        else:
            print(json.dumps(service.approve(args.fingerprint)))
    except (ValueError, ApplyError, ApprovalError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    return 0


def main() -> None:
    from admin_ui.wiring import production_service

    sys.exit(run(sys.argv[1:], production_service))
