"""Wire the whole local request path together in one process.

caller -> Apim (APIM) -> Gateway (mcp-gateway) -> upstream MCP stubs
                                               -> Varonis stub
                                               -> LocalEventHubs / LocalOutbox
       -> Apim (APIM) -> OpenAI stub (LLM path, D1)

Every hop is an in-process ASGI call through httpx, so no ports are used.
"""

from __future__ import annotations

import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable

import httpx
from starlette.applications import Starlette

from harness.apim_sim import Apim, ApimConfig, NamedValues
from harness.audit import CaptureWriter, LocalEventHubs, LocalOutbox
from harness.mcp_gateway import Gateway, GatewayConfig, ServerEntry
from harness.mock_entra import CHATBOT_CLIENT_ID, PERSONAS, MockEntra
from harness.stubs import OpenAiStub, UpstreamMcpStub, VaronisStub
from harness.tokens import Validator

TENANT_ID = "00000000-0000-4000-8000-00000000000a"
API_CLIENT_ID = "00000000-0000-4000-8000-000000000a02"
IDENTIFIER_URI = f"api://{TENANT_ID}/ai-platform-dev"
VENDOR_SECRET = "local-servicenow-api-key"

TICKET_TOOL_CLASSES = {"get_ticket": "read", "create_ticket": "write"}  # bulk_export unclassified


def _client(app: Starlette, host: str) -> httpx.AsyncClient:
    return httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url=f"http://{host}")


@dataclass
class LocalStack:
    entra: MockEntra
    named_values: NamedValues
    hubs: LocalEventHubs
    outbox: LocalOutbox
    varonis: VaronisStub
    openai: OpenAiStub
    upstreams: dict[str, UpstreamMcpStub]
    apim: Apim
    gateway: Gateway
    apim_config: ApimConfig = field(default_factory=ApimConfig)

    @property
    def app(self) -> Starlette:
        return self.apim.app()

    def mcp_path(self, server: str) -> str:
        return f"/{self.apim_config.path_prefix}/ai/mcp/{server}"

    def llm_path(self, deployment: str = "gpt-4o") -> str:
        return f"/{self.apim_config.path_prefix}/ai/llm/deployments/{deployment}/chat/completions"


def build_stack(data_dir: Path, apim_config: ApimConfig | None = None,
                clock: Callable[[], float] = time.monotonic,
                varonis_timeout_seconds: float = 0.5) -> LocalStack:
    config = apim_config or ApimConfig()
    entra = MockEntra(TENANT_ID, API_CLIENT_ID, IDENTIFIER_URI)
    validator = Validator(TENANT_ID, entra.issuer, entra.audiences, entra.jwks())
    hubs = LocalEventHubs(data_dir / "event-hubs")
    outbox = LocalOutbox(data_dir / "outbox")
    varonis, openai = VaronisStub(), OpenAiStub()
    upstreams = {"servicenow": UpstreamMcpStub("servicenow"), "jira": UpstreamMcpStub("jira")}

    servers = {
        # Vendor API key from the vault; only entitled callers (stage 2).
        "servicenow": ServerEntry(
            "servicenow", "vendor_token", TICKET_TOOL_CLASSES,
            _client(upstreams["servicenow"].app(), "servicenow.local"),
            vault_secret="servicenow-api-key",
            entitled=frozenset({CHATBOT_CLIENT_ID.lower(), PERSONAS["vdi-user"].oid}),
        ),
        # On-behalf-of the signed-in user.
        "jira": ServerEntry("jira", "obo", TICKET_TOOL_CLASSES,
                            _client(upstreams["jira"].app(), "jira.local")),
    }
    gateway = Gateway(
        GatewayConfig(config.public_base_url, config.path_prefix, entra.issuer, IDENTIFIER_URI,
                      varonis_timeout_seconds),
        validator, servers, CaptureWriter(hubs, outbox),
        _client(varonis.app(), "varonis.local"), {"servicenow-api-key": VENDOR_SECRET},
    )
    named_values = NamedValues()
    apim = Apim(config, validator, named_values, _client(gateway.app(), "mcp-gateway.local"),
                _client(openai.app(), "oai.local"), hubs, clock)
    return LocalStack(entra, named_values, hubs, outbox, varonis, openai, upstreams, apim,
                      gateway, config)
