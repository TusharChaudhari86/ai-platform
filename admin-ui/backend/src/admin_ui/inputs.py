"""What Terraform procured, read from its outputs: Azure IDs and endpoints only.

The reconciler never reads Terraform state; it runs `infra/tf <env> <stack> output`
like every other tool, so the same stack outputs serve the deploy and this.
"""

import json
import subprocess
from collections.abc import Callable
from pathlib import Path

from pydantic import BaseModel, ConfigDict

Runner = Callable[[list[str]], str]


class Frozen(BaseModel):
    model_config = ConfigDict(frozen=True, extra="ignore")


class TokenExchangeIdentity(Frozen):
    client_id: str
    principal_id: str


class Apim(Frozen):
    id: str
    name: str
    gateway_url: str
    principal_id: str
    token_exchange_identity: TokenExchangeIdentity


class EventHubs(Frozen):
    llm: str
    mcp: str


class EntraNames(Frozen):
    platform_api: str
    platform_api_uri: str
    vdi_client: str
    mcp_gateway_api: str
    mcp_gateway_api_uri: str
    token_exchange_credential: str
    res_group_prefix: str


class TfInputs(Frozen):
    subscription_id: str
    tenant_id: str
    environment: str
    resource_group: str
    apim: Apim
    mcp_gateway_url: str | None
    event_hubs_namespace: str
    event_hubs_endpoint: str
    event_hubs: EventHubs
    openai_endpoint: str
    entra_names: EntraNames
    # Azure OpenAI deployments (data stack): the models the platform can offer.
    deployments: frozenset[str]
    # The environment's Key Vault (data stack), where client secrets are written.
    key_vault_uri: str = ""

    def group_name(self, key: str) -> str:
        return f"{self.entra_names.res_group_prefix}-{key}"


def _run(args: list[str]) -> str:
    result = subprocess.run(args, check=False, capture_output=True, text=True)
    if result.returncode != 0:
        raise RuntimeError(f"{' '.join(args[1:4])} output failed: {result.stderr.strip()[-400:]}")
    return result.stdout


def load_inputs(infra: Path, env: str, run: Runner = _run) -> TfInputs:
    tf = str(infra / "tf")
    reconciler = json.loads(run([tf, env, "gateway", "output", "-json", "reconciler"]))
    openai = json.loads(run([tf, env, "data", "output", "-json", "openai"]))
    vault = json.loads(run([tf, env, "data", "output", "-json", "key_vault"]))
    return TfInputs.model_validate(
        {**reconciler, "deployments": openai.get("deployments") or [], "key_vault_uri": vault.get("uri", "")}
    )
