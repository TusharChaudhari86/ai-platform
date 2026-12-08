"""The service as the operator runs it: real Graph, ARM and Event Hubs, with their own az login."""

from functools import cache
from pathlib import Path

from admin_ui.arm_client import ArmApim
from admin_ui.audit import event_hub_sender
from admin_ui.graph_client import GraphDirectory
from admin_ui.http import azure_cli_token
from admin_ui.inputs import load_inputs
from admin_ui.service import Service, Workspace

ADMIN_UI = Path(__file__).resolve().parents[3]  # admin-ui/


def production_service(env: str, root: Path = ADMIN_UI) -> Service:
    graph = cache(GraphDirectory)
    return Service(
        workspace=Workspace(root, env),
        inputs=lambda: load_inputs(root.parent / "infra", env),
        directory=graph,
        apim=lambda tf: ArmApim(tf.apim.id),
        operator_oid=lambda: str(graph().me()["id"]),
        sender=lambda tf: event_hub_sender(
            tf.event_hubs_endpoint, tf.event_hubs.llm, azure_cli_token("https://eventhubs.azure.net/.default")
        ),
    )
