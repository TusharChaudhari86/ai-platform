"""Plain dicts for config and Terraform inputs, shared by tests. IDs are fake GUIDs."""

from typing import Any

OWNER = "00000000-0000-0000-0000-0000000000a1"
TENANT = "00000000-0000-0000-0000-000000000002"


def platform_dict() -> dict[str, Any]:
    return {
        "owners": [OWNER],
        "platform_api": {"preauthorize_azure_cli": True},
        "apim": {
            "llm_tokens_per_minute": 1000,
            "mcp_calls_per_minute": 60,
            "token_trace": True,
            "log_user_upn": True,
            "log_client_ip": True,
            "kill_switch_seed": {"global": "false", "blocklist": "none"},
        },
        "approved_mcp_backends": ["http://10.20.0.250"],
    }


def access_dict() -> dict[str, Any]:
    return {
        "groups": {
            "LLM": {"description": "Chat models.", "members": ["jdoe@contoso.example"]},
            "MCP": {"description": "MCP servers.", "members": []},
            "SSO": {"description": "SSO frontends.", "members": []},
        },
        "mcp_servers": {
            "echo": {"backend": "http://10.20.0.250", "groups": ["MCP"]},
            "platform-tools": {"backend": "mcp-gateway", "groups": ["MCP"]},
        },
        "models": {"gpt-5-mini": {"groups": ["LLM"]}},
        "apps": {
            "sample-app": {
                "name": "aiplat-sample-app-dev",
                "owner": "owner@contoso.example",
                "description": "Test app.",
                "create_registration": True,
                "llm_models": ["gpt-5-mini"],
                "mcp_servers": ["echo", "platform-tools"],
            },
            "ai-platform-poc": {
                "name": "ai-platform-poc-dev",
                "owner": "owner@contoso.example",
                "description": "SSO frontend.",
                "create_registration": True,
                "llm_models": ["gpt-5-mini"],
                "mcp_servers": ["echo"],
                "sso_redirect_uris": ["http://localhost:8400/", "http://localhost:8500/auth/callback"],
                "sso_groups": ["SSO"],
            },
        },
        "retired_roles": ["LLM.Invoke.All", "MCP.Invoke.All"],
    }


def reconciler_dict() -> dict[str, Any]:
    """The gateway stack's `reconciler` output."""
    return {
        "subscription_id": "00000000-0000-0000-0000-000000000001",
        "tenant_id": TENANT,
        "environment": "dev",
        "resource_group": "rg-aiplat-dev-eus",
        "apim": {
            "id": (
                "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus"
                "/providers/Microsoft.ApiManagement/service/apim-aiplat-dev-eus"
            ),
            "name": "apim-aiplat-dev-eus",
            "gateway_url": "https://apim-aiplat-dev-eus.azure-api.net",
            "principal_id": "00000000-0000-0000-0000-0000000000b1",
            "token_exchange_identity": {
                "client_id": "00000000-0000-0000-0000-0000000000f1",
                "principal_id": "00000000-0000-0000-0000-0000000000f2",
            },
        },
        "mcp_gateway_url": "http://10.20.0.251",
        "event_hubs_namespace": "evhns-aiplat-dev-eus",
        "event_hubs_endpoint": "evhns-aiplat-dev-eus.servicebus.windows.net",
        "event_hubs": {"llm": "evh-llm-requests", "mcp": "evh-mcp-exchanges"},
        "openai_endpoint": "https://oai-aiplat-dev-eus.openai.azure.com",
        "entra_names": {
            "platform_api": "aiplat-platform-api-dev",
            "platform_api_uri": "api://aiplat-platform-api-dev",
            "vdi_client": "aiplat-vdi-client-dev",
            "mcp_gateway_api": "aiplat-mcp-gateway-dev",
            "mcp_gateway_api_uri": "api://aiplat-mcp-gateway-dev",
            "token_exchange_credential": "apim-token-exchange",
            "res_group_prefix": "RES-AIPLAT-DEV",
        },
    }
