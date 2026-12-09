"""Guardrails for policy XML written by hand in the portal (Advanced mode).

APIM validates syntax and semantics itself when a policy is saved; these checks
stop what APIM would accept but the platform must not: entity tricks, oversized
documents, and calls to hosts that are not approved (data leaving through a
policy, SSRF). C# expressions run in APIM's sandbox and are allowed, except as
the URL of an outbound call, where the host could no longer be checked.
"""

from urllib.parse import urlsplit
from xml.etree.ElementTree import Element

import defusedxml.ElementTree as SafeET
from defusedxml import DefusedXmlException

MAX_BYTES = 64 * 1024
# Entra's token endpoint: the platform policies exchange tokens there.
ALWAYS_APPROVED = ("https://login.microsoftonline.com",)
OUTBOUND = ("send-request", "send-one-way-request")


class PolicyRejected(ValueError):
    """The policy is not saved; the message says why."""


def _origin(url: str) -> str:
    parts = urlsplit(url.strip())
    return f"{parts.scheme}://{parts.netloc}" if parts.scheme and parts.netloc else ""


def _check_url(url: str, approved: set[str], where: str) -> None:
    text = url.strip()
    if text.startswith("@") or "{{" in text:
        raise PolicyRejected(f"{where}: the URL must be a fixed address, not an expression or named value")
    origin = _origin(text)
    if origin not in approved:
        raise PolicyRejected(f"{where}: {origin or text!r} is not an approved host ({', '.join(sorted(approved))})")


def _walk(root: Element, approved: set[str], fragments: set[str]) -> None:
    for element in root.iter():
        tag = element.tag
        if tag in OUTBOUND:
            url = element.find("set-url")
            if url is None or not (url.text or "").strip():
                raise PolicyRejected(f"<{tag}> needs a fixed <set-url>")
            _check_url(url.text or "", approved, f"<{tag}>")
        elif tag == "set-backend-service" and element.get("base-url") is not None:
            _check_url(element.get("base-url", ""), approved, "<set-backend-service base-url>")
        elif tag == "include-fragment" and element.get("fragment-id") not in fragments:
            raise PolicyRejected(f"<include-fragment>: no fragment {element.get('fragment-id')!r} in this APIM")


def check_policy(xml: str, *, root: str, approved: list[str], fragments: set[str]) -> None:
    """Raises PolicyRejected unless the XML may be saved."""
    if len(xml.encode()) > MAX_BYTES:
        raise PolicyRejected("The policy is larger than 64 KB")
    try:
        document = SafeET.fromstring(xml, forbid_dtd=True)
    except DefusedXmlException as error:
        raise PolicyRejected("DTDs and entities are not allowed in policies") from error
    except SafeET.ParseError as error:
        raise PolicyRejected(f"The policy is not well-formed XML: {error}") from error
    if document.tag != root:
        raise PolicyRejected(f"The root element must be <{root}>, not <{document.tag}>")
    _walk(document, {*(_origin(a) for a in approved), *ALWAYS_APPROVED}, fragments)
