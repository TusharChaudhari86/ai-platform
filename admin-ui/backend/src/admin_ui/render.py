"""APIM policies from the fixed templates in templates/ (ported unchanged from the
former Terraform modules). Values come only from config files and Terraform
outputs, never from a browser, and each must look like a name, ID, number or
URL: anything that could leave an XML attribute or a C# string is refused.
"""

import hashlib
import re
from functools import cache
from pathlib import Path

from admin_ui.config import PlatformConfig
from admin_ui.inputs import TfInputs

TEMPLATES = Path(__file__).resolve().parent / "templates"
SAFE_VALUE = re.compile(r"^[A-Za-z0-9._:/|,;@=+-]*$")
INTERPOLATION = re.compile(r"\$\{([a-z_]+)\}")
DIRECTIVE = re.compile(r"%\{\s*(if\s+([a-z_]+)|else|endif)\s*(~?)\}")

# Names shared by the policies and the objects the reconciler creates.
FRAGMENT = "aiplat-edge-event"
LOGGERS = {"llm": "llm-audit", "mcp": "mcp-audit"}
KILL_SWITCH = {"global": "kill-switch-global", "blocklist": "kill-switch-blocklist"}
LLM_BACKEND = "openai"
LLM_PATH = "ai/llm"
MCP_PATH_PREFIX = "ai/mcp"


class TemplateError(ValueError):
    """A template or a value cannot be rendered safely."""


Value = str | int | bool


def _text(name: str, value: Value) -> str:
    if isinstance(value, bool):
        return "true" if value else "false"
    text = str(value)
    if not SAFE_VALUE.fullmatch(text):
        raise TemplateError(f"unsafe value for {name}: {text[:40]!r}")
    return text


def _branches(text: str, values: dict[str, Value]) -> str:
    """Resolve %{ if x ~} ... %{ else ~} ... %{ endif ~} (not nested, as in the templates)."""
    out: list[str] = []
    stack: list[bool] = []  # whether the current branch is kept
    pos = 0
    for match in DIRECTIVE.finditer(text):
        if all(stack):
            out.append(text[pos : match.start()])
        word, name, trim = match.group(1), match.group(2), match.group(3)
        if word.startswith("if"):
            if name not in values:
                raise TemplateError(f"missing value {name}")
            stack.append(bool(values[name]))
        elif word == "else":
            if not stack:
                raise TemplateError("else without if")
            stack[-1] = not stack[-1]
        else:
            if not stack:
                raise TemplateError("endif without if")
            stack.pop()
        pos = match.end()
        if trim:
            while pos < len(text) and text[pos] in " \t\r\n":
                pos += 1
    if stack:
        raise TemplateError("if without endif")
    out.append(text[pos:])
    return "".join(out)


def render_tftpl(text: str, values: dict[str, Value]) -> str:
    def interpolate(match: re.Match[str]) -> str:
        name = match.group(1)
        if name not in values:
            raise TemplateError(f"missing value {name}")
        return _text(name, values[name])

    return INTERPOLATION.sub(interpolate, _branches(text, values))


@cache
def _template(name: str) -> str:
    return (TEMPLATES / name).read_text()


def policy_digest(xml: str) -> str:
    """SHA-256 of a policy without insignificant whitespace (APIM reformats what it stores)."""
    compact = re.sub(r">\s+<", "><", xml.strip())
    return hashlib.sha256(compact.encode()).hexdigest()


def _token_exchange(tf: TfInputs, platform_api_client_id: str) -> dict[str, Value]:
    return {
        "forwarder_client_id": platform_api_client_id,
        "token_exchange_identity_client_id": tf.apim.token_exchange_identity.client_id,
        "gateway_identifier_uri": tf.entra_names.mcp_gateway_api_uri,
    }


def _common(tf: TfInputs, platform: PlatformConfig, platform_api_client_id: str) -> dict[str, Value]:
    return {
        "tenant_id": tf.tenant_id,
        "audience_client_id": platform_api_client_id,
        "audience_uri": tf.entra_names.platform_api_uri,
        "kill_switch_global": KILL_SWITCH["global"],
        "kill_switch_blocklist": KILL_SWITCH["blocklist"],
        "token_trace": platform.apim.token_trace,
        "edge_event_fragment": FRAGMENT,
        **_token_exchange(tf, platform_api_client_id),
    }


def mcp_policy(
    tf: TfInputs, platform: PlatformConfig, server: str, *, platform_api_client_id: str, group_ids: list[str]
) -> str:
    return render_tftpl(
        _template("mcp.xml.tftpl"),
        {
            **_common(tf, platform, platform_api_client_id),
            "server": server,
            "backend_id": f"mcp-{server}",
            "calls_per_minute": platform.apim.mcp_calls_per_minute,
            "server_group_ids": ",".join(sorted(group_ids)),
        },
    )


def model_grants(groups_by_model: dict[str, list[str]]) -> str:
    """';<model>|<group id>;...' as the LLM policy matches it."""
    return ";" + "".join(f"{m}|{g};" for m in sorted(groups_by_model) for g in sorted(groups_by_model[m]))


def llm_policy(tf: TfInputs, platform: PlatformConfig, *, platform_api_client_id: str, grants: str) -> str:
    return render_tftpl(
        _template("llm.xml.tftpl"),
        {
            **_common(tf, platform, platform_api_client_id),
            "tokens_per_minute": platform.apim.llm_tokens_per_minute,
            "backend_id": LLM_BACKEND,
            "model_grants": grants,
            "via_gateway": tf.mcp_gateway_url is not None,
        },
    )


def edge_fragment(tf: TfInputs, platform: PlatformConfig) -> str:
    builder = render_tftpl(
        _template("edge_event_builder.cs.tftpl"),
        {
            "environment": tf.environment,
            "log_user_upn": platform.apim.log_user_upn,
            "log_client_ip": platform.apim.log_client_ip,
        },
    )
    fragment = render_tftpl(
        _template("edge_event.xml.tftpl"),
        {"llm_logger": LOGGERS["llm"], "mcp_logger": LOGGERS["mcp"], "builder": "__BUILDER__"},
    )
    # The builder is the template's own (already XML-escaped) C#; it is not a value.
    return fragment.replace("__BUILDER__", builder)


def insert_in_root(xml: str, text: str) -> str:
    """`text` placed just inside the root element, past any leading comments or declarations."""
    pos = 0
    while True:
        pos = len(xml) - len(xml[pos:].lstrip())
        if xml.startswith("<!--", pos):
            pos = xml.index("-->", pos) + 3
        elif xml.startswith("<?", pos):
            pos = xml.index("?>", pos) + 2
        else:
            break
    if not xml.startswith("<", pos):
        raise TemplateError("policy has no root element")
    end = xml.index(">", pos) + 1
    return f"{xml[:end]}{text}{xml[end:]}"
