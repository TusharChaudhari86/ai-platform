"""Structured APIM policies: a form per template, rendered to XML on the server.

- mcp: the platform's MCP route (token check, MCP.Invoke.<server>, allowed groups,
  token exchange, forward to the backend), from templates/mcp.xml.tftpl;
- llm: the platform's LLM API (model grants per group, token limit), from llm.xml.tftpl;
- custom: common settings (Entra token check, rate limit, quota, IP allow-list,
  CORS, request headers, kill switch), built element by element.

The form is kept in the policy as a marker comment, so the portal can show it
again; policies made before the portal are recognised from their parameters.
Everything else is XML-only (Advanced mode).
"""

import ipaddress
import json
import re
from dataclasses import dataclass
from typing import Annotated, Literal, Self
from xml.etree.ElementTree import Element, SubElement, indent, tostring

from pydantic import AfterValidator, Field, StringConstraints, model_validator

from admin_ui.config import GUID_PATTERN, NAME_PATTERN, PlatformConfig, Strict, origin_only
from admin_ui.inputs import TfInputs
from admin_ui.render import KILL_SWITCH, insert_in_root, llm_policy, mcp_policy, model_grants

MARKER = re.compile(r"<!--\s*admin-portal (.*?) -->", re.S)
Guid = Annotated[str, StringConstraints(pattern=GUID_PATTERN)]
Name = Annotated[str, StringConstraints(pattern=NAME_PATTERN)]
HeaderName = Annotated[str, StringConstraints(pattern=r"^[A-Za-z0-9-]{1,64}$")]
HeaderValue = Annotated[str, StringConstraints(max_length=256, pattern=r"^[^\x00-\x1f]*$")]


def _network(value: str) -> str:
    ipaddress.ip_network(value, strict=False)
    return value


Network = Annotated[str, AfterValidator(_network)]
Origin = Annotated[str, AfterValidator(origin_only)]


class Limit(Strict):
    calls: int = Field(ge=1, le=10_000_000)
    period: int = Field(ge=1, le=31_536_000)  # seconds


class CustomPolicy(Strict):
    auth: Literal["none", "entra"] = "entra"
    required_scope: Name | None = None
    required_role: Annotated[str, StringConstraints(pattern=r"^[A-Za-z0-9._-]{1,120}$")] | None = None
    rate_limit: Limit | None = None
    quota: Limit | None = None
    ip_allow: list[Network] = Field(default_factory=list)
    cors_origins: list[Origin] = Field(default_factory=list)
    set_headers: dict[HeaderName, HeaderValue] = Field(default_factory=dict)
    kill_switch: bool = True

    @model_validator(mode="after")
    def _one_claim(self) -> Self:
        if self.required_scope and self.required_role:
            raise ValueError("require either a scope (users) or a role (apps), not both")
        return self


class McpForm(Strict):
    group_ids: list[Guid] = Field(default_factory=list)
    calls_per_minute: int = Field(default=60, ge=1, le=100_000)


class LlmForm(Strict):
    model_groups: dict[Name, list[Guid]] = Field(default_factory=dict)
    tokens_per_minute: int = Field(default=10_000, ge=1, le=10_000_000)


class PolicyForm(Strict):
    template: Literal["mcp", "llm", "custom"]
    mcp: McpForm | None = None
    llm: LlmForm | None = None
    custom: CustomPolicy | None = None

    @model_validator(mode="after")
    def _matches(self) -> Self:
        given = {k for k in ("mcp", "llm", "custom") if getattr(self, k) is not None}
        if given != {self.template}:
            raise ValueError(f"a {self.template} policy needs exactly its own settings")
        return self


@dataclass(frozen=True)
class FormContext:
    tf: TfInputs
    platform: PlatformConfig
    platform_api_client_id: str


def _marker(form: PolicyForm) -> str:
    data = json.dumps(form.model_dump(mode="json", exclude_none=True), separators=(",", ":"), sort_keys=True)
    safe = data.replace("--", "-\\u002d")  # a comment may not contain "--"; JSON reads \u002d back as "-"
    return f"\n  <!-- admin-portal {safe} -->"


def _custom(policy: CustomPolicy, ctx: FormContext) -> str:
    root = Element("policies")
    inbound = SubElement(root, "inbound")
    SubElement(inbound, "base")
    if policy.kill_switch:
        when = SubElement(SubElement(inbound, "choose"), "when")
        when.set("condition", f'@("{{{{{KILL_SWITCH["global"]}}}}}".Equals("true"))')
        response = SubElement(when, "return-response")
        SubElement(response, "set-status", code="503", reason="Service Unavailable")
    if policy.ip_allow:
        ip_filter = SubElement(inbound, "ip-filter", action="allow")
        for value in policy.ip_allow:
            network = ipaddress.ip_network(value, strict=False)
            if network.num_addresses == 1:
                SubElement(ip_filter, "address").text = str(network.network_address)
            else:
                SubElement(ip_filter, "address-range", {"from": str(network[0]), "to": str(network[-1])})
    if policy.cors_origins:
        cors = SubElement(inbound, "cors", {"allow-credentials": "false"})
        origins = SubElement(cors, "allowed-origins")
        for origin in policy.cors_origins:
            SubElement(origins, "origin").text = origin
        SubElement(SubElement(cors, "allowed-methods"), "method").text = "*"
        SubElement(SubElement(cors, "allowed-headers"), "header").text = "*"
    if policy.auth == "entra":
        token = SubElement(
            inbound,
            "validate-azure-ad-token",
            {"tenant-id": ctx.tf.tenant_id, "header-name": "Authorization", "failed-validation-httpcode": "401"},
        )
        audiences = SubElement(token, "audiences")
        SubElement(audiences, "audience").text = ctx.platform_api_client_id
        SubElement(audiences, "audience").text = ctx.tf.entra_names.platform_api_uri
        claim_name, claim_value = (
            ("scp", policy.required_scope) if policy.required_scope else ("roles", policy.required_role)
        )
        if claim_value:
            claim = SubElement(
                SubElement(token, "required-claims"), "claim", name=claim_name, match="any", separator=" "
            )
            SubElement(claim, "value").text = claim_value
    key = "@(context.Request.IpAddress)"
    if policy.rate_limit:
        limit = policy.rate_limit
        SubElement(
            inbound,
            "rate-limit-by-key",
            {"calls": str(limit.calls), "renewal-period": str(limit.period), "counter-key": key},
        )
    if policy.quota:
        quota = policy.quota
        SubElement(
            inbound,
            "quota-by-key",
            {"calls": str(quota.calls), "renewal-period": str(quota.period), "counter-key": key},
        )
    for name, value in sorted(policy.set_headers.items()):
        header = SubElement(inbound, "set-header", {"name": name, "exists-action": "override"})
        SubElement(header, "value").text = value
    for section in ("backend", "outbound", "on-error"):
        SubElement(SubElement(root, section), "base")
    indent(root, space="  ")
    return tostring(root, encoding="unicode")


def render_form(form: PolicyForm, api: str, ctx: FormContext) -> str:
    """The policy XML for a form, with the form kept as a marker. `api` is the APIM API name."""
    if form.mcp is not None:
        server = api.removeprefix("mcp-")
        platform = ctx.platform.model_copy(
            update={"apim": ctx.platform.apim.model_copy(update={"mcp_calls_per_minute": form.mcp.calls_per_minute})}
        )
        xml = mcp_policy(
            ctx.tf, platform, server, platform_api_client_id=ctx.platform_api_client_id, group_ids=form.mcp.group_ids
        )
    elif form.llm is not None:
        platform = ctx.platform.model_copy(
            update={"apim": ctx.platform.apim.model_copy(update={"llm_tokens_per_minute": form.llm.tokens_per_minute})}
        )
        grants = model_grants(form.llm.model_groups)
        xml = llm_policy(ctx.tf, platform, platform_api_client_id=ctx.platform_api_client_id, grants=grants)
    else:
        assert form.custom is not None
        xml = _custom(form.custom, ctx)
    return insert_in_root(xml, _marker(form))


GROUP_IDS = re.compile(r"(?:&quot;|\")([0-9a-f,-]*)(?:&quot;|\")\.Split\(','\)")
CALLS = re.compile(r'<rate-limit-by-key calls="(\d+)"')
GRANTS = re.compile(r"var grants = (?:&quot;|\")(;[^&\"]*)(?:&quot;|\")")
TOKENS = re.compile(r'tokens-per-minute="(\d+)"')


def _legacy(xml: str) -> tuple[str, PolicyForm | None]:
    ids, calls = GROUP_IDS.search(xml), CALLS.search(xml)
    if "MCP.Invoke." in xml and ids and calls:
        group_ids = sorted(g for g in ids.group(1).split(",") if g)
        return "mcp", PolicyForm(template="mcp", mcp=McpForm(group_ids=group_ids, calls_per_minute=int(calls.group(1))))
    grants, tokens = GRANTS.search(xml), TOKENS.search(xml)
    if grants and tokens:
        models: dict[str, list[str]] = {}
        for pair in filter(None, grants.group(1).split(";")):
            model, group = pair.split("|", 1)
            models = {**models, model: [*models.get(model, []), group]}
        return "llm", PolicyForm(
            template="llm", llm=LlmForm(model_groups=models, tokens_per_minute=int(tokens.group(1)))
        )
    return "xml", None


def parse_policy(xml: str | None, api: str) -> tuple[str, PolicyForm | None]:
    """(mode, form): mode is mcp, llm or custom with its form; xml (hand-written); none (no policy)."""
    del api  # the API name is implied by the form; kept for symmetry with render_form
    if xml is None:
        return "none", None
    marker = MARKER.search(xml)
    if marker:
        form = PolicyForm.model_validate(json.loads(marker.group(1)))
        return form.template, form
    return _legacy(xml)
