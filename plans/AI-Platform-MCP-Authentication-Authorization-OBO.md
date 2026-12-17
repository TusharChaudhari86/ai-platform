# AI Platform: MCP Authentication, Authorization and OBO

Technical understanding of Microsoft Entra ID, Azure API Management (APIM), SailPoint RES groups and On-Behalf-Of (OBO) authentication for enterprise MCP servers on Azure Red Hat OpenShift (ARO).

## Document overview

- Part 1: Understanding in simple language
- Part 2: Technical understanding
- Part 3: OBO token exchange
- Part 4: Complete first and subsequent request flow
- Part 5: Recommended architecture for our AI Platform

**Scenario:** VS Code and other AI clients access multiple MCP servers through a centralized, governed gateway. SailPoint manages access requests, Entra issues identity tokens, APIM validates incoming requests, and the ARO platform performs governance and downstream authentication.

---

# Part 1: Understanding in simple language

Consider three MCP servers onboarded onto our AI Platform, with Azure APIM as the API Gateway.

Assume you have raised a SailPoint request and received access to ServiceNow and Jira, but not Workjday.

| MCP Server | RES Group | Your access |
|---|---|---|
| ServiceNow | RES-MCP-SERVICENOW | Granted |
| Jira | RES-MCP-JIRA | Granted |
| Workday | RES-MCP-WORKDAY | Denied |

There are five separate responsibilities in this architecture.

| Component | Responsibility |
|---|---|
| SailPoint | Approves your access |
| Entra ID | Verifies your identity and issues access tokens |
| APIM | Verifies your token and enforces authorization |
| OBO Service | Obtains a new token on your behalf |
| MCP Server | Executes the authorized operation |

## 1. How does Entra know you can access the application?

Think of Entra as the authority that issues an identity card, and APIM as the security guard that verifies it.

When we register our MCP Gateway in Entra, we assign the approved RES groups to its Enterprise Application.

```mermaid
flowchart TD
    U[User raises SailPoint access request] --> S[SailPoint approval and RES group assignment]
    S --> E[Entra Enterprise Application<br/>AI-MCP-Gateway<br/>Assignment required: Yes]
    E --> Q{User is assigned directly<br/>or belongs to an assigned RES group?}
    Q -->|No| D[Access denied]
    Q -->|Yes| A[Authenticate and check permissions]
    A --> J[Issue signed access token with configured group claims]
```

For example, the Enterprise Application has three assigned groups: ServiceNow, Jira and Workday. Tushar is a member of ServiceNow and Jira, so he is eligible to obtain a gateway token, subject to authentication and consent. This does not grant him access to Workday.

Entra checks application assignment when issuing a token. APIM does not need to repeat this directory lookup.

## 2. How does APIM trust the JWT?

Entra digitally signs the JWT using its **private signing key**.

APIM obtains the corresponding **public signing key** from Entra.

```mermaid
flowchart LR
    E[Entra ID private signing key] -->|Signs| J[JWT<br/>Identity, RES groups, permissions, expiry]
    E2[Entra public signing key] --> A[APIM signature verification]
    J --> A
    A -->|Valid| V[Validate claims and authorization]
    A -->|Invalid| D[Reject request]
```

If someone modifies the JWT to add the Workday RES group, the signature verification fails and APIM rejects the request.

APIM can therefore trust the group information without contacting Entra for every request.

## 3. Why do we need OBO?

The original JWT is issued specifically for the MCP Gateway, not for the ServiceNow MCP server.

OBO allows our gateway to exchange that token for a new token specifically intended for ServiceNow, while preserving the user's identity.

```mermaid
flowchart TD
    C[VS Code] -->|Token A: audience MCP Gateway| A[Azure APIM<br/>JWT validation and RES group authorization]
    A --> O[OBO Credentials Service]
    O -->|Token A and gateway credential| E[Entra ID]
    E -->|Token B| O
    O -->|Token B: audience ServiceNow MCP| M[ServiceNow MCP Server]
```

The original Token A is never sent to the downstream MCP server. Token B represents the same user but is intended for a different application.

---

# Part 2: Technical understanding

## 4. What do we configure in Entra ID?

Assuming all downstream MCP servers support Entra authentication:

| App Registration | Purpose |
|---|---|
| `ai-mcp-client` | Client identity, if a custom client registration is needed |
| `ai-mcp-gateway` | Central API and confidential OBO application |
| `mcp-servicenow` | ServiceNow MCP API |
| `mcp-jira` | Jira MCP API |
| `mcp-workday` | Workday MCP API |

For `ai-mcp-gateway`, configure:

| Configuration | Value |
|---|---|
| Assignment required | `Yes` |
| Application ID URI | `api://<gateway-client-id>` |
| Delegated scope | `mcp.invoke` |
| Group claims | Groups assigned to the application |
| Users and groups | SailPoint-managed RES groups |
| API permissions | Downstream MCP delegated permissions |
| Client credential | Certificate or client secret for OBO |
| Access token version | 2 |

Application assignment controls who can access the gateway. Group claims enable granular MCP server authorization.

## 5. What does the user JWT actually contain?

A JWT consists of three parts.

```mermaid
flowchart LR
    H[Header<br/>Signing algorithm and key identifier<br/>eyJhbGciOiJSUzI1NiIs...] --- P[Payload<br/>User identity, groups and permissions<br/>eyJvaWQiOiJ1c2VyLTEyMyIs...]
    P --- S[Signature<br/>Cryptographic proof of authenticity<br/>SflKxwRJSMeKKF2QT4fw...]
```

**Decoded JWT header:**

```json
{
  "alg": "RS256",
  "typ": "JWT",
  "kid": "entra-signing-key-01"
}
```

**Decoded JWT payload:**

```json
{
  "aud": "gateway-client-id",
  "iss": "https://login.microsoftonline.com/tenant-id/v2.0",
  "tid": "tenant-id",
  "oid": "tushar-user-object-id",
  "azp": "vscode-client-id",
  "scp": "mcp.invoke",
  "groups": [
    "servicenow-group-object-id",
    "jira-group-object-id"
  ],
  "iat": 1797500000,
  "nbf": 1797500000,
  "exp": 1797503600
}
```

These are illustrative values. Actual application and group IDs are GUIDs.

| Claim | Meaning |
|---|---|
| `aud` | Application for which the token was issued |
| `iss` | Token issuer |
| `tid` | Entra tenant ID |
| `oid` | User's unique object ID |
| `azp` | Calling client application ID |
| `scp` | Delegated permissions |
| `groups` | User's RES group object IDs |
| `iat` | Token issuance time |
| `nbf` | Token validity start time |
| `exp` | Token expiry time |
| `kid` | Signing key identifier |

## 6. What exactly does APIM retrieve from Entra?

When the signing metadata cache needs to be populated or refreshed, APIM retrieves the following information.

### Request 1: OpenID configuration

```http
GET https://login.microsoftonline.com/<tenant-id>/v2.0/.well-known/openid-configuration
```

Response (simplified):

```json
{
  "issuer": "https://login.microsoftonline.com/<tenant-id>/v2.0",
  "jwks_uri": "https://login.microsoftonline.com/<tenant-id>/discovery/v2.0/keys",
  "id_token_signing_alg_values_supported": [
    "RS256"
  ]
}
```

APIM now knows the trusted issuer and where to obtain the public signing keys.

### Request 2: Public signing keys

```http
GET https://login.microsoftonline.com/<tenant-id>/discovery/v2.0/keys
```

Response (simplified):

```json
{
  "keys": [
    {
      "kid": "entra-signing-key-01",
      "kty": "RSA",
      "use": "sig",
      "n": "sXchJ8...",
      "e": "AQAB"
    },
    {
      "kid": "entra-signing-key-02",
      "kty": "RSA",
      "use": "sig",
      "n": "aB7cD2...",
      "e": "AQAB"
    }
  ]
}
```

The `n` and `e` values are the RSA public key parameters.

APIM caches these keys and the OpenID configuration.

You can inspect Microsoft's actual public endpoints:

[OpenID Configuration](https://login.microsoftonline.com/common/v2.0/.well-known/openid-configuration) | [Public Signing Keys](https://login.microsoftonline.com/common/discovery/v2.0/keys)

## 7. How does APIM validate the JWT cryptographically?

```mermaid
flowchart TD
    J[User JWT from VS Code<br/>kid: key-01<br/>Header, Payload, Signature]
    C[APIM Cache retrieved from Entra<br/>Public key 01: matching key<br/>Public key 02]
    J --> V[RSA-SHA256 Signature Verification<br/>Verify signature against the original encoded header and payload]
    C --> V
    V -->|Signature valid| A[Continue claim validation]
    V -->|Signature invalid| D[401 Unauthorized]
```

After signature verification, APIM validates the following:

| Validation | Expected value |
|---|---|
| Signature | Valid |
| Tenant | Corporate Entra tenant |
| Issuer | Trusted Entra issuer |
| Audience | MCP Gateway client ID |
| Expiry | Token not expired |
| Scope | `mcp.invoke` |
| Calling application | Approved client, if enforced |

Microsoft documents that APIM's `validate-jwt` policy refreshes its OpenID configuration and JWKS cache approximately every hour. An unknown signing key can trigger a refresh, limited to once every five minutes. [Microsoft documentation](https://learn.microsoft.com/en-us/azure/api-management/validate-jwt-policy)

## 8. How is RES group validation performed?

APIM maintains an authorization mapping through policies or configuration.

```json
{
  "servicenow": "servicenow-group-object-id",
  "jira": "jira-group-object-id",
  "workday": "workday-group-object-id"
}
```

When a request arrives:

```http
POST /mcp/servers/servicenow/mcp
Authorization: Bearer <Token-A>
```

APIM extracts the requested server and compares its required group ID against the validated JWT's `groups` claim.

### RES group validation simulator (static Markdown representation)

Groups present in your JWT:

- `servicenow-group-object-id`
- `jira-group-object-id`

| Selected MCP server | Required group for selected MCP | Result |
|---|---|---|
| ServiceNow MCP | `servicenow-group-object-id` | Access Granted. Required group found. Proceed to OBO. |
| Jira MCP | `jira-group-object-id` | Access Granted. Required group found. Proceed to OBO. |
| Workday MCP | `workday-group-object-id` | 403 Forbidden. Required group is missing. Request blocked. |

External Entra membership lookups: 0

This check is performed for every request. No external group membership lookup is required if the JWT contains the necessary claims.

If Entra reports group overage instead of returning the groups, we must securely resolve membership through Microsoft Graph or deny access. [Microsoft documentation](https://learn.microsoft.com/en-us/security/zero-trust/develop/configure-tokens-group-claims-app-roles)

---

# Part 3: OBO token exchange

## 9. What request is sent to Entra for OBO?

After authentication and authorization are successful, our OBO service makes the following request to Entra:

```http
POST https://login.microsoftonline.com/<tenant-id>/oauth2/v2.0/token

Content-Type: application/x-www-form-urlencoded
```

Request parameters:

```text
client_id=<gateway-client-id>

client_secret=<gateway-client-secret>

grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer

assertion=<Token-A>

requested_token_use=on_behalf_of

scope=api://<servicenow-mcp-client-id>/.default
```

For production, prefer certificate-based client authentication rather than a static client secret.

### What does Entra check during OBO?

- Is the original Token A valid?
- Was Token A issued for the MCP Gateway?
- Is the gateway's own client credential valid?
- Does the gateway have consented delegated permissions for ServiceNow?
- Is the user allowed to access the downstream application under applicable identity policies?

If successful, Entra issues Token B. [Microsoft documentation](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-on-behalf-of-flow)

## 10. Token A vs Token B

| | Token A | Token B |
|---|---|---|
| Flow | Client to Gateway | Gateway to MCP Server |
| User (oid) | Tushar | Tushar |
| Audience (aud) | `ai-mcp-gateway` | `mcp-servicenow` |
| Scope (scp) | `mcp.invoke` | `servicenow.invoke` |
| Calling application (azp) | `vscode-client` | `ai-mcp-gateway` |

Notice that the **user remains the same, but the audience and permissions change.**

The gateway replaces the Authorization header before making the downstream call.

```http
POST https://servicenow-mcp.internal/mcp

Authorization: Bearer <Token-B>
```

The MCP server validates Token B independently before executing the tool.

---

# Part 4: Complete first and subsequent request flow

## 11. First request (cold cache)

```mermaid
sequenceDiagram
    participant V as VS Code
    participant A as APIM
    participant O as OBO Credentials Service
    participant E as Entra ID
    participant M as MCP
    V->>E: Authenticate + request Token A
    E-->>V: Token A with RES groups
    V->>A: MCP + Token A
    A->>E: Get public keys (on cache miss)
    E-->>A: JWKS
    Note over A: JWT validation and RES group check
    A->>O: Authorized request + Token A
    O->>E: OBO exchange
    E-->>O: Token B
    O->>M: MCP request + Token B
    M-->>O: MCP response
    O-->>A: MCP response
    A-->>V: MCP response via gateway
```

*OBO exchange is performed through the gateway's credentials service in the recommended design.*

## 12. Second request within five minutes

```mermaid
sequenceDiagram
    participant V as VS Code
    participant A as APIM
    participant O as OBO Credentials Service
    participant E as Entra ID
    participant M as MCP
    Note over V: Cached Token A
    V->>A: MCP + Token A
    Note over A: Validate JWT + RES<br/>Cached public keys
    A->>O: Authorized request + Token A
    Note over O: Reuse OBO token
    Note over E: No calls
    O->>M: MCP + cached Token B
    M-->>O: MCP response
    O-->>A: MCP response
    A-->>V: MCP response via gateway
```

*Assuming a valid OBO token exists in the credentials service's MSAL cache.*

| Operation | First request | Second request |
|---|---|---|
| Entra user authentication | If required | No |
| Application assignment check by Entra | During token issuance | No |
| Token A generation | Yes | Cached |
| Public signing keys retrieval | On cache miss | Cached |
| JWT validation | Yes | Yes |
| RES group authorization | Yes | Yes |
| OBO exchange | Yes | Cached |
| MCP token validation | Yes | Yes |
| MCP execution | Yes | Yes |

## 13. Where is everything cached?

| Component | Cached information |
|---|---|
| VS Code | Token A |
| Azure APIM | Public signing keys and OpenID configuration |
| OBO credentials service | Token B using MSAL |
| Entra ID | Authoritative identity and group directory |
| SailPoint | Access governance and approvals |

MSAL provides OBO token caching. For multiple ARO replicas, a secure distributed token cache can improve cache reuse across pods. [Microsoft documentation](https://learn.microsoft.com/en-us/entra/msal/dotnet/acquiring-tokens/web-apps-apis/on-behalf-of-flow)

---

# Part 5: Recommended architecture for our AI Platform

```mermaid
flowchart TD
    S[SailPoint<br/>Access governance] -->|RES group provisioning| E[Entra ID<br/>Identity and token issuance]
    E <-->|Authentication and Token A| C[VS Code / AI Applications]
    C -->|Token A| A[Azure APIM<br/>JWT validation, scope validation<br/>RES group authorization, rate limiting]
    E -.->|OpenID metadata and public keys| A
    subgraph P[AI Platform on ARO]
        R[Request Capture and Audit] --> K[Server / Tool Access Control]
        K --> L[Policy and Kill Switch]
        L --> O[OBO Credentials Service]
        O <--> T[MSAL Token Cache]
    end
    A --> R
    O <-->|OBO token exchange| E
    O -->|Downstream-specific Token B| M1[ServiceNow MCP Server]
    O -->|Downstream-specific Token B| M2[Jira MCP Server]
    O -->|Downstream-specific Token B| M3[Workday MCP Server]
```

This aligns with our existing AI Platform design, where the server-access, policy and credentials services provide granular governance on ARO. See [Gateway configuration and MCP server onboarding](06-gateway-and-mcp-onboarding.md), Steps 15–16.

## Important architectural considerations

- **APIM does not perform OBO automatically.** We must implement it through a custom APIM policy or the dedicated credentials service, which is recommended.
- **Access revocation is not instantaneous.** A cached JWT may contain outdated RES group information. For banking compliance, implement a separate immediate revocation mechanism.
- **Token A remains inside the trusted gateway boundary.** Only Token B is forwarded to the downstream MCP server.
- **Direct MCP access must be blocked**, preventing users from bypassing our governance platform.

## Implementation boundaries and design decisions

The examples assume delegated user authentication, a single Entra tenant, configured group claims, and downstream MCP APIs that accept Entra access tokens. This is a design guide, not a record of an already configured or tested deployment.

- Keep one gateway API registration per environment. Each independently protected downstream API may require its own resource registration and delegated permissions.
- SailPoint is the access governance system, not a runtime authorization dependency. Entra remains the identity authority.
- APIM validates Token A on every HTTP request. It can enforce server-level group checks if configured. The existing project design places granular server and tool checks in the ARO server-access service, using the MCP catalogue as the source of truth. Decide whether to enforce coarse server-level checks at APIM as well; avoid independently maintained permission mappings. If every denied authenticated invocation must be captured, ensure the capture path runs before the corresponding denial, or provide equivalent audit evidence at APIM.
- An OBO cache hit is not a substitute for validating Token A and checking authorization. The downstream token cache must be isolated by user/assertion, tenant and resource/scope as appropriate to MSAL; refresh or exchange tokens when required.
- Downstream MCP servers must validate Token B, including its signature, issuer, audience, expiry and applicable delegated permissions. A downstream SaaS service that does not support Entra tokens needs its own supported delegated authentication mechanism.
- For group overage, missing claims, unknown servers or failed authorization checks, use fail-closed behavior unless an explicitly approved alternative exists.
- For MCP session and streaming operations, authorize every applicable HTTP request and every tool invocation. Do not treat a session ID as proof of authorization.
- Never include raw access tokens, client secrets or private keys in audit logs. Record request IDs, user object IDs, server and tool names, policy verdicts and other approved metadata.

**The fundamental principle is: Entra issues the identity, APIM verifies the identity, the governance layer authorizes the operation, and OBO securely delegates the identity to the downstream MCP server.**

---

## References and further reading

Microsoft documentation:

- [Restrict an application to a set of users](https://learn.microsoft.com/en-us/entra/identity-platform/howto-restrict-your-app-to-a-set-of-users)
- [Access token claims reference](https://learn.microsoft.com/en-us/entra/identity-platform/access-token-claims-reference)
- [OpenID Connect on the Microsoft identity platform](https://learn.microsoft.com/en-us/entra/identity-platform/v2-protocols-oidc)
- [APIM validate-jwt policy](https://learn.microsoft.com/en-us/azure/api-management/validate-jwt-policy)
- [APIM validate-azure-ad-token policy](https://learn.microsoft.com/en-us/azure/api-management/validate-azure-ad-token-policy)
- [Group claims and app roles](https://learn.microsoft.com/en-us/security/zero-trust/develop/configure-tokens-group-claims-app-roles)
- [Microsoft identity platform OBO flow](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-on-behalf-of-flow)
- [MSAL.NET OBO flow and token caching](https://learn.microsoft.com/en-us/entra/msal/dotnet/acquiring-tokens/web-apps-apis/on-behalf-of-flow)

Existing AI Platform project documentation:

- [Foundations](01-foundations.md)
- [Infrastructure with Terraform](02-infrastructure-terraform.md)
- [Gateway configuration and MCP server onboarding](06-gateway-and-mcp-onboarding.md)
- [Client policy](07-client-policy.md)

