"""Key Vault secrets, written with the operator's az login (Key Vault Secrets Officer).
Values only go in; this client never reads a secret back."""

from typing import Protocol
from urllib.parse import quote

from admin_ui.http import Rest, azure_cli_token

API_VERSION = "7.4"


class SecretStore(Protocol):
    def set_secret(self, name: str, value: str, tags: dict[str, str]) -> str: ...


class KeyVaultSecrets:
    def __init__(self, vault_uri: str, rest: Rest | None = None) -> None:
        if not vault_uri.startswith("https://") or ".vault.azure.net" not in vault_uri:
            raise ValueError("vault_uri must be a Key Vault URI (https://<name>.vault.azure.net/)")
        self.rest = rest or Rest(vault_uri.rstrip("/"), azure_cli_token("https://vault.azure.net/.default"))

    def set_secret(self, name: str, value: str, tags: dict[str, str]) -> str:
        """Writes a new version; returns the secret's ID (no value)."""
        body = {"value": value, "contentType": "client-secret", "tags": tags}
        result = self.rest.call("PUT", f"/secrets/{quote(name)}", body, params={"api-version": API_VERSION})
        return str((result or {}).get("id", name))
