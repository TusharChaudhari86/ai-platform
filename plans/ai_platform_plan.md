# AI Platform | Terraform Infrastructure Plan

**Revision:** 3.5 · cluster platform changed from ARO to AKS (D3); aligned to the MCP Flow Architecture diagram; design review fixes and implementation findings applied; supersedes 2.1  
**Status:** Build plan. The decisions in §2 are made. The gates in §12 must pass before the affected root is coded. M0 can start now.  
**Scope:** Terraform for Azure resources, Entra objects and APIM configuration. Service code, Helm, Argo CD applications, Jenkins job definitions and VDI client configuration stay out of scope. §4 still fixes the runtime shape, because it determines the identities, network paths and audit resources Terraform has to create.

## 1. What the platform must do

One governed entry point for every AI workload in the organisation, so that application teams do not build authentication, quota, audit or policy themselves. All MCP tool calls from any client use the platform's MCP pipeline.

| Path | Traffic | Governed by |
|---|---|---|
| MCP, private | VDI developer tools (Claude Code CLI, IDE extensions) and enterprise apps calling tools | APIM, then the MCP gateway on AKS |
| MCP, public | Claude Enterprise custom connector calling the gateway from Anthropic's cloud | Front Door WAF, Private Link, APIM, then the same gateway |
| Claude first-party | Claude Desktop and Web transcripts and usage, Microsoft 365 connector activity, which do not pass through the gateway | First-party ingestors into the event stream via Purview |
| LLM | Apps and agents calling models | APIM AI gateway policies in front of Azure OpenAI / Foundry. Not on the MCP diagram; added because chatbots and agents need governed model access. |

**Onboarding contract.** An application team registers its app in Entra ID, adds one manifest file by merge request, and is onboarded when the merge request is applied. Onboarding an app to existing models and existing MCP servers needs no network change, no APIM change and no cluster change.

## 2. Decisions

| ID | Decision | Consequence |
|---|---|---|
| D1 | LLM access goes through APIM AI gateway policies to Azure OpenAI / Foundry. No custom LLM gateway service. | LLM path works without the cluster and fails independently of it. |
| D2 | Onboarding is a Git manifest. The pipeline grants access in Entra; the same file feeds the runtime catalogue. | Entra holds the access record. One source of truth. |
| D3 | AKS is created new: private API server, Entra-only access with Azure RBAC, Azure CNI Overlay with Cilium network policy, egress only through the firewall, workload identity. Replaces ARO (revision 3.5). | No stored cluster credentials, no pull secret, no OpenShift licence. Natively supported by azurerm. The central private DNS zone and UDR egress must be proven first (G2). |
| D4 | Existing APIM is referenced, never owned. Non-production and production are separate instances. | The platform owns only `aiplat-` prefixed child objects. A shared instance also shares its managed identity with every other API on it; see §5 and G1. |
| D5 | Two trust zones follow the APIM split: **nonprod** (DEV and UAT) and **prod**. | DEV and UAT share one cluster and are separated by namespace, identity and data resources. |
| D6 | Production runs in East US (primary) with West US as secondary, as the diagram states. Non-production is East US only. | Network, cluster, vault, audit and model resources exist in both production regions. Topology is warm standby until RTO/RPO say otherwise (G8). |
| D7 | Every MCP exchange is captured in full: request, response, policy verdict and usage. The request is recorded before any check runs; the response is recorded on the way back. | Evidence storage is sized for payloads. Credentials and tokens are stripped before capture. Retention period and redaction rules come from Compliance. |
| D8 | The MCP pipeline is **one service**. Capture and Kill Switch, Server Access, Policy and Server Credentials are stages inside `mcp-gateway`, run in the diagram's order. | One deployable, one workload identity, no network hops between stages. The gateway identity can read the credential vault; see §5. |
| D9 | Public ingress is in v1 for the Claude Enterprise custom connector: Front Door Premium with WAF and a private origin. | The exact path depends on the APIM tier and is a fork, not a detail (§9.5). |
| D10 | First-party transcripts and usage are ingested into Event Hubs via Purview. | One ingestor workload. Purview is referenced, not created. Mechanism is confirmed at G7. |
| D11 | Event Hubs is Premium in every environment. | Matches the diagram. Customer-managed keys are available without a tier change. |
| D12 | On a Varonis timeout, read tools fail open and write tools fail closed. A tool not classified in the server catalogue is treated as write. A deny verdict or an error is never fail-open. | Every timeout is recorded with the verdict that was applied. Risk sign-off is still required because the earlier project guide said fail closed for both. |
| D13 | The kill switch lives in APIM as two named values: a global flag and a short list of client IDs and server names. APIM stamps both on the request; the gateway records the call and then refuses it. | A refused call still appears in evidence. One mechanism covers global, per-app and per-server stops. For the LLM path, which has no gateway, APIM refuses directly. |
| D14 | Each MCP server has its own path on the gateway, `/ai/mcp/<server>`. There is no aggregated endpoint. | Sessions, entitlement, kill switch and evidence are all per server. APIM uses one wildcard API, so a new server adds no APIM object. |
| D15 | Delegated (user) tokens carry permission and quota tier in scopes. App-only tokens carry them in app roles. | APIM and the gateway read `scp` when a user is present and `roles` otherwise. App-only clients can use vendor-token servers only, because on-behalf-of needs a user. |

## 3. Target architecture

```mermaid
flowchart TB
    subgraph Corp[Corporate network]
        VDI[VDI developer tools - Claude Code CLI, IDE extensions, managed settings, token helper]
        APP[Enterprise AI apps and agents]
        DESK[Claude Desktop and Web]
    end
    subgraph Anthropic[Internet - Anthropic]
        CE[Claude Enterprise custom connector]
        M365[Microsoft 365 connectors]
    end
    ID[Entra ID with SailPoint RES groups] -. SSO via WAM broker .-> Corp
    DESK <--> CE
    VDI --> APIM[Existing APIM - auth, request ID, kill switch flags]
    APP --> APIM
    CE --> FD[Front Door Premium + WAF]
    FD -->|private origin, see 9.5| APIM
    APIM -. validate-jwt .-> ID
    APIM -->|LLM API| AOAI[Azure OpenAI / Foundry]
    APIM -->|MCP API, one path per server| GW
    subgraph AKS[Private AKS]
        GW[mcp-gateway - 1 capture and kill switch, 2 server access, 3 policy, 4 server credentials]
        ING[first-party-ingest]
    end
    GW <--> VAR[Varonis Atlas SaaS]
    GW --> KV[Azure Key Vault]
    GW --> FORT[Fortinet egress]
    FORT -->|east-west| SPOKE[MCP servers in spoke VNets]
    FORT --> EXT[External MCP servers]
    FORT --> AFW[Azure Firewall]
    AFW -->|ExpressRoute| DC[Internal MCP servers in the data centre]
    GW -->|captured exchanges| EH[Event Hubs Premium]
    GW -. fallback .-> OB[Blob outbox]
    OB --> EH
    CE --> ING
    M365 --> ING
    ING -->|via Purview| EH
    EH -->|Capture| BLOB[Blob long-term storage]
    BLOB --> EV[Evidence - WORM, legal hold]
    EH --> USE[Usage and cost]
    EH --> FUT[Future subscribers - DLP, security, evals]
```

## 4. Runtime shape (reference, not Terraform scope)

| Workload | Responsibility | Azure identity needs |
|---|---|---|
| `mcp-gateway` | The whole MCP pipeline in one process, in diagram order. **1 Capture and kill switch:** record the request, refuse if a kill switch applies, record the response on the way back, retry the event stream then fall back to the outbox, otherwise error. **2 Server access:** for API-key servers, check the caller's entitlement. **3 Policy:** Varonis Atlas check on tool arguments and tool results. **4 Server credentials:** per server type, either an on-behalf-of exchange for the user or a vendor token from Key Vault. Then proxy through the egress path. | Event Hubs sender; blob writer on the outbox and evidence containers; Key Vault Secrets User; trusted by the platform API for the on-behalf-of exchange |
| `first-party-ingest` | Pulls Claude transcripts, usage and Microsoft 365 connector activity and publishes them to the event stream via Purview. | Key Vault Secrets User on its own secrets; Event Hubs sender on the first-party hub |

Egress is network configuration (Cilium network policy, route table to Fortinet, node pools and subnets the firewall can tell apart), not a service.

The gateway re-validates the Entra token that APIM forwards and does not trust identity headers. The only headers it trusts from APIM are the kill switch values, which APIM always overwrites. Cluster ingress accepts traffic only from APIM. The client's token is never forwarded to an MCP server.

**Server access rule.** Entitlement checks apply to API-key servers only, because a shared key carries no user identity. For a user, the entitlement is an app role on the platform API that SailPoint grants through a RES group. For an app-only client, it is the server list in the app's manifest. Servers reached on behalf of the user enforce their own authorisation with the user's token.

**On-behalf-of without a secret.** The platform API application trusts the gateway's managed identity through a federated credential, so the gateway exchanges the user's token for a downstream token without a client secret. This combination is proven at M3. If Entra refuses it, the fallback is a federated credential that trusts the cluster's issuer and the gateway's service account directly. Each downstream API needs a delegated permission and administrator consent from the identity team.

**Sessions.** The session ID given to the client is an encrypted, signed token binding the user, the client and one server path. Any replica accepts it. Sessions towards the MCP server are a per-replica cache that is rebuilt on a miss, never required state. An MCP server that needs durable session state across calls is not supported in v1.

**Large exchanges.** An exchange above the Event Hubs message size limit is written as a blob to the evidence container and referenced from the event by path and hash. The threshold is set in UAT.

## 5. Failure modes and choke points

| Component | When it fails | Design response |
|---|---|---|
| APIM | Every path is down. There is no bypass by design. | Platform availability cannot exceed APIM's. Confirm capacity, zone redundancy and secondary-region layout with the APIM owner (G1). |
| Shared APIM identity | Every API on a shared APIM instance can use that instance's managed identity. Another team's policy could call the model backend or write to the audit hub, skipping quota and audit. | Recommended: a dedicated APIM instance for the platform in production. If the shared instance stays, the APIM owner signs the risk, policy changes on that instance are reviewed, and an alert compares model calls seen by the backend with calls recorded by the platform. Decided at G1. |
| `mcp-gateway` | The whole MCP path is down, because every stage is in one service. LLM path unaffected. | Three or more replicas spread across zones, disruption budget, autoscaling. A slow stage must not exhaust the process: per-stage timeouts and separate connection pools for Varonis, Key Vault and upstream servers. |
| One identity for the whole pipeline | A compromised gateway can read every upstream credential it is allowed to fetch. | Accepted with D8. Limit with one secret per server, vault access alerts, no interactive access to the pods, and network policy that allows only the listed egress. |
| Varonis Atlas | Two external calls per MCP call. Largest latency and availability risk. | D12 on timeout. Hard timeout per direction (§5.3) and a circuit breaker. Alert on timeout rate, because sustained fail-open on reads is a control gap. |
| Event Hubs | Capture cannot write. | Retry, then write to the blob outbox and replay. If both are unavailable the call errors. |
| Public edge | Public connector path down. Private clients unaffected. | Health probe on the MCP API. WAF tuned for JSON-RPC and streaming; test idle and response timeouts end to end. |
| Key Vault | Calls to servers that need a vendor token fail once the cache expires. | Secrets are cached in memory for five minutes (§5.2). Alert on vault errors, throttling and secret expiry. |
| Firewall rule per MCP server | Each new server waits for a network change. | Server onboarding is separate and slower (§6). App onboarding never needs a firewall change. |
| Primary region | Production MCP and LLM paths down. | Fail over to West US. Each region has its own cluster, vault, audit stack and model deployments. Failover needs no Terraform run and no Jenkins: the standby is already provisioned and scales by its own autoscaler. State storage is geo-redundant and an agent pool exists in both regions, so infrastructure changes stay possible during an outage. |
| APIM audit events (LLM path) | `log-to-eventhub` is buffered and best-effort. | Accepted for the LLM path until Compliance sets its evidence depth. If guaranteed or full-payload LLM evidence is required, LLM traffic must also route through the gateway. |
| Shared APIM service-level objects | Named values, backends and loggers are instance-wide. | `aiplat-` prefix, custom role, plan check that rejects any APIM address without the prefix. |
| APIM policy change | A bad policy hits all traffic at once. | Changes reach nonprod first by the same commit. In production a new API revision is created, smoke-tested on its revision URL, then made current. |
| Tenant-wide Graph permission for onboarding | `AppRoleAssignment.ReadWrite.All` can be used to escalate to Global Administrator. | Mechanism decided at G3. |
| One broken manifest | A client app deleted by its owner makes the whole environment's onboarding plan fail. | The pipeline validates every manifest before each plan. A manifest whose client Entra confirms as deleted is reported to its owner and excluded, so it cannot block others. |
| Pipeline on the cluster it creates | Terraform cannot run on a cluster that does not exist yet, and a nonprod cluster must not hold production apply identities. | Private VM scale set agent pool per zone (G6). Cluster-hosted agents only for post-apply tests. |
| Azure OpenAI throttling | 429 responses to apps. | Per-app token limits below the deployment quota. Backend pool across regions with a circuit breaker. |

**Kill switch operation.** Named values `aiplat-<env>-kill-switch` (global) and `aiplat-<env>-kill-list` (client IDs and server names), one pair per environment because DEV and UAT share an APIM instance. Terraform creates them and ignores later changes to their values. A custom role scoped to those two named values is assigned to the on-call group. Entries in the list are copied into Git afterwards by disabling the manifest, then removed from the list. Measure propagation time in UAT and run a drill before production. If the capture path itself is unavailable, calls already fail; the network block remains the separate emergency control.

### 5.1 Load targets

Planning figures. The user counts are given. Everything else is a derived assumption and is replaced by UAT measurements.

| Figure | Value | Basis |
|---|---|---|
| Claude Code seats on VDI, all configured for the gateway | 60,000 | Given |
| Users who actively call MCP tools | under 10,000 | Given |
| MCP servers in each client's managed configuration | 5 | Assumption. Each one is a separate session (D14). |
| Session starts, morning ramp | 85 per second average, 400 per second peak | 300,000 sessions starting within about an hour |
| Requests during the ramp | about 1,200 per second at peak | Three requests per session start |
| Tool calls, sustained | 100 per second | 30% of 10,000 users active, two calls a minute each |
| Tool calls, design peak | 300 per second | Three times sustained |
| Varonis checks, design peak | 600 per second | Two per call |
| Capture events, design peak | 600 per second | Request and response per call |
| Exchange size | 20 KB average, several MB maximum | Assumption |
| Evidence growth | 15 to 20 GB a day before compression | About 30 calls per second averaged over a working day |

The cheapest way to lower the ramp is a short server list in the managed configuration. First-party transcripts and usage for 60,000 users go to their own hub and are likely to exceed the MCP evidence volume; they are sized at G7. LLM load from enterprise apps is not yet known.

### 5.2 Scaling design

| Concern | Design |
|---|---|
| Sessions across replicas | Stateless session token and rebuildable upstream cache (§4). No sticky routing and no shared session store. The token key is held in Key Vault and rotated with an overlap period. |
| Idle connections | The gateway does not offer the standalone server-to-client stream and answers that request with 405, which the MCP specification allows. Responses to tool calls still stream. Server-initiated messages outside a call are not supported in v1. This removes several hundred thousand standing connections through APIM. |
| Morning session ramp | Session start and tool list are answered from cached server metadata, filtered by the caller's entitlement. No upstream call and no Varonis call. |
| One client ID for all VDI users | Rate limits are keyed on the user for delegated tokens and on the client ID for app-only tokens. The per-user limit must allow the burst of a client starting all its sessions. |
| Secrets and tokens | Vendor secrets are cached in memory for five minutes with jitter and refetched at once when the upstream server answers 401. On-behalf-of tokens are cached per user and audience until near expiry. |
| Capture latency | Exchanges under the size threshold are written in one batched Event Hubs send before the checks run. Larger exchanges upload to blob in parallel with the policy check; both must finish before the upstream call. Payloads are compressed. |
| Catalogue size | One Kubernetes object per manifest; the gateway watches them and keeps an in-memory index. No single-object size limit and no database. |
| Gateway capacity | Three replicas minimum across zones, autoscaling on in-flight requests to about ten. Worker nodes autoscale. Starting point, confirmed in UAT. |
| Event Hubs | Two processing units in production as a starting point for the peak above. |
| Egress | Egress through the firewall from the user node pool, SNAT capacity sized for the gateway, and keep-alive connection reuse to upstream servers. |
| APIM | The platform needs committed headroom of about 1,500 requests per second for MCP, plus the LLM load once known (G1). |
| Varonis | 600 checks per second at peak must sit inside the vendor's committed limit (G9). |

### 5.3 Service targets

Proposed. Confirmed or changed after the UAT load test.

| Target | Value |
|---|---|
| MCP path availability, excluding the MCP server itself | 99.9% a month. Cannot exceed what the APIM owner commits. |
| Latency added by the platform to a tool call, 95th percentile | 300 ms: APIM 20, capture of request 20, Varonis on arguments 100, credentials 10, Varonis on result 100, capture of response 20, margin 30 |
| Varonis timeout per direction | 500 ms |
| Session start, 95th percentile | 200 ms |
| Latency added to an LLM call, 95th percentile | 50 ms |
| Kill switch propagation | 60 seconds |
| Evidence delivery | In the evidence container within five minutes of the call |

## 6. Onboarding

**Application manifest** (one file per app per environment, in a small `ai-platform-onboarding` repository that app teams can open merge requests against):

```yaml
# apps/prod/mizassist.yaml
app_key: mizassist                 # immutable
owner_group_id: <entra-group-object-id>
client_id: <client-id-registered-by-the-app-team>
token_type: delegated              # delegated (users sign in) | app_only
access:
  llm: standard                    # none | standard | high
  mcp: true
mcp_servers: [servicenow, confluence]
enabled: true
```

| Consumer | What it does with the manifest |
|---|---|
| Merge request pipeline | Validates against a JSON schema, checks the client ID exists and referenced servers exist. Rejects an `app_only` app that lists an on-behalf-of server. |
| Terraform `onboarding` root | For `app_only`: assigns the app roles `Mcp.Invoke` and `Llm.Invoke.Standard` or `Llm.Invoke.High` to the client's service principal. For `delegated`: pre-authorises the client for exactly the scopes it is granted (`mcp.invoke`, `llm.invoke.standard` or `llm.invoke.high`), so users see no consent prompt and cannot obtain a scope the manifest does not grant. |
| Argo CD | Publishes each file as its own Kubernetes object, to both production clusters. The gateway watches them and enforces `mcp_servers` and `enabled` per call using the client ID in the token. |

Nothing per-app is created in APIM. The APIM policy is static.

**Who can get a token.** The platform API requires assignment, so Entra refuses tokens to apps and users that were never onboarded. Users receive the base role `Platform.User` through one RES group. User entitlement to API-key servers is an app role per server or server bundle, granted through RES groups. App roles assigned to a group apply to direct members only, so these RES groups must not rely on nesting. The `roles` claim is not subject to the 200-group token limit, so there is no group overage and no runtime Graph lookup. Pre-authorisation as an access control relies on user consent being blocked in the tenant; the identity team confirms this.

The `onboarding` root lives in the infrastructure repository. A merge in the manifest repository triggers its pipeline, which checks out the manifests at the merged commit and passes them as input. It uses one state per environment with `for_each` over the manifest files. Offboarding is deleting the file.

Approval of the merge request by the code owners is the approval. The pipeline applies without a second hold when the plan only adds or removes role assignments and pre-authorisations for the changed manifests; any other change holds for review. Without this rule every onboarding would wait for a platform engineer.

**MCP server manifest** (`servers/<env>/<server>.yaml`), done once per server:

| Field | Purpose |
|---|---|
| Name | Becomes the path `/ai/mcp/<name>` |
| URL and location | Spoke VNet, data centre or external; decides the egress path |
| Credential type | `on_behalf_of` with the downstream audience, or `vendor_token` with a Key Vault secret name |
| Entitlement role | Required for `vendor_token` servers only: the app role, held through RES groups, that a user needs |
| Tools with read or write class | Drives D12; unclassified tools are write |
| Data class | Input to the Varonis policy |

The `onboarding` root creates the entitlement role for a `vendor_token` server, with a role ID derived from the server name so it never changes, and declares the downstream API permission for an `on_behalf_of` server. Server onboarding carries the slow steps: a network change for the server's address, a credential seeded into Key Vault in each production region by the server owner, RES group assignment by SailPoint, and consent by the identity team. Terraform never reads or writes secret values.

DEV and UAT connect to non-production MCP servers and synthetic data. Evidence in those environments holds full payloads in an unlocked container, so pointing them at production data needs explicit approval.

**Clients.**

- **VDI developer tools.** Claude Code does not call the WAM broker itself. A small token helper on the VDI image obtains the user's token silently through the broker and supplies it to Claude Code as a request header, configured in managed settings. The platform registers one public client per environment with the broker redirect URI and specifies the helper; the device management team packages and deploys it with Intune and Group Policy. Managed settings also restrict MCP to the gateway.
- **Claude Enterprise custom connector.** Entra does not support dynamic client registration, so the connector is configured with one pre-registered client ID. Redirect URIs are `https://claude.ai/api/mcp/auth_callback` and `https://claude.com/api/mcp/auth_callback`. The connector discovers how to sign in from unauthenticated metadata endpoints, so those paths are exempt from token validation in APIM and served by the gateway. Each server path is added as its own connector.
- **Known risk.** Public reports describe Entra rejecting the `resource` value that MCP clients send when it does not match the requested scopes, and Claude clients still asking for dynamic registration. The result may force the platform API's identifier URI to be the public gateway URL on a verified domain. Scope names are built on that URI and are expensive to change once clients are onboarded, so this is proven with a stub server at M0 (G7), before the identifier URI is fixed.

## 7. Repository, roots and modules

A state is split only where the owner, the credentials or the blast radius differ, or where the build order needs it.

```text
ai-platform-infra/
  modules/
    network_spoke/        # VNet, subnets, NSGs, route tables, DNS zone links
    aks_cluster/          # cluster, kubelet identity, node pools
    key_vault/
    audit/                # Event Hubs namespace, hubs, consumer groups, Capture, audit storage
    model_backend/        # Azure OpenAI / Foundry account, deployments
    workload_identity/    # user-assigned identity, federated credential, role assignments
    platform_api/         # Entra application, scopes, base roles, clients, on-behalf-of trust
    apim_ai_gateway/      # MCP and LLM APIs, policy fragment, policies, named values, logger
    public_edge/          # Front Door Premium, WAF policy, private origin, optional Application Gateway
    app_onboarding/       # per-app grants and per-server roles from manifests
  environments/
    bootstrap/            # operations VNet, agent pool, state storage, pipeline identities; once per zone
    nonprod/landing/      # spoke network, ACR, Log Analytics, Application Insights
    nonprod/cluster/      # AKS, workload identities for dev and uat
    nonprod/edge/         # one Front Door for dev and uat
    dev/core/             # Key Vault, audit, model backend
    dev/gateway/          # Entra platform API, APIM configuration
    dev/onboarding/
    uat/{core,gateway,onboarding}/
    prod/landing/         # applied once per region: eastus, westus
    prod/core/            # applied once per region
    prod/cluster/         # applied once per region
    prod/{gateway,edge,onboarding}/
  policy/                 # plan checks
  Jenkinsfile
```

Twenty states replace roughly forty. As implemented: eleven modules (the ten above plus `naming`, the single source of resource names, and `ops_region` for bootstrap's agent regions) and six stacks under `stacks/` that compose them; each root under `environments/` is a thin wrapper (providers, backend, inputs) generated from its stack by `scripts/dev/generate_roots.py`, with a CI check that fails on drift. Regional roots are applied once per region with a regional input file and a regional state key; the code is not copied. Private endpoints, diagnostic settings and role assignments are declared inside the module that owns the target resource.

Apply order is linear: `bootstrap` → `landing` → `core` → `cluster` → `gateway` → `edge` → `onboarding`. In production, each regional root runs for East US first, then West US. One exception: in DEV, `gateway` and a first `onboarding` with one test app are applied before the cluster exists, with the MCP inputs unset, to deliver the LLM slice at M2. `gateway` is applied again after `cluster`.

The `cluster` root creates the workload identities for each environment it hosts and grants them roles on that environment's `core` resources. Adding an environment to a zone means extending that root's environment list.

Roots find each other's resources with data sources and a deterministic naming convention, not remote state.

**One Entra application, two states.** The `platform_api` module uses the application registration resource with separate child resources, so two states can own different parts without overwriting each other. `gateway` owns the application, scopes, base roles, client registrations and the on-behalf-of trust. `onboarding` owns app role assignments, pre-authorisations, per-server entitlement roles and downstream API permissions.

Kept from 2.1 unchanged: HashiCorp module file layout, lowercase underscore naming, committed lock files, typed and validated inputs, no credentials or environment values in modules, explicit `import` blocks with a no-change plan before and after adoption.

## 8. State, identities and pipeline

**Bootstrap.** `bootstrap` creates, per zone, an operations VNet in each region holding the state account's private endpoint and two agent pools: a plan pool carrying only the plan identity, for merge request jobs, and an apply pool carrying the apply identities. Pipeline identities exist in each region so West US can run Terraform without East US. `bootstrap` also creates the resource groups of the later roots, so apply identities never need subscription-wide rights. It is applied by members of a PIM-eligible bootstrap admin group, first with local state from a machine on the corporate network; the state is then migrated into the new backend and every local copy deleted. The admin group keeps write access to the bootstrap container only. Every later root runs on the agent pools.

**State.** One private, geo-redundant storage account per zone, Entra authentication only, versioning and soft delete, one container per root with access granted at container scope.

**Pipeline identities** (user-assigned managed identities on the zone's agent pools; production has a pool in each region):

| Identity | Azure access | Graph access |
|---|---|---|
| plan (per zone) | Reader, state read | Application.Read.All |
| apply `landing`, `core` and `cluster` | Contributor on platform resource groups; role assignment rights limited by condition to the roles in §4 plus Network Contributor and AcrPull (landing) and Managed Identity Operator (cluster groups only) | none. Private DNS Zone Contributor on the central AKS zone is granted by the network team, not by the pipeline. |
| apply `gateway` | Custom role on the APIM instance for APIs, policy fragments, named values, backends, loggers; Reader on platform resource groups for lookups | Application.ReadWrite.OwnedBy |
| apply `edge` | Contributor on the edge resource group | none |
| apply `onboarding` | none | Application.ReadWrite.OwnedBy as an owner of the platform API, plus the assignment mechanism from G3 |

**Workflow per root.**

1. Merge request: `fmt`, `validate`, module tests with mocked providers, static scan, speculative plan with the plan identity. No apply credentials are present.
2. After merge to the protected branch: plan, run plan checks, hold for approval of that plan, apply that same plan file. The post-merge plan is the plan of record.
3. Follow-up plan must show no changes. A smoke test runs against the changed path.
4. Nightly read-only drift plan per root. The kill switch values are the only intentional drift.

Plan checks are a small rule set over plan JSON: no delete or replace of a cluster, vault, Event Hubs namespace or audit storage; no public network access outside the `edge` roots; required tags present; every APIM address carries the `aiplat-` prefix. The same resources carry an Azure delete lock in UAT and PROD, set by input. `prevent_destroy` is not used because it cannot vary by environment and would block DEV teardown.

## 9. Resource configuration by root

### 9.1 `landing` (per zone; per region in production)

- **Network.** Spoke VNet peered to the existing hub. Subnets for the AKS system pool, the AKS user pool and private endpoints. Pods use the overlay range, so node subnets hold node addresses only; the user subnet is sized for autoscaling, surge nodes, a separate UAT pool and the ingress controller's internal load balancer IP. Route table to the approved Fortinet next hop, applied only after the endpoints AKS requires are allowed. The AKS control-plane identity is created here, with Network Contributor on the spoke VNet (AKS links the central DNS zone to it) and the route table, so the network team can grant it Private DNS Zone Contributor on the central zone before the cluster is created. Three egress paths are verified separately: east-west to spoke VNets, internet for external servers and Varonis, and Azure Firewall with ExpressRoute to the data centre. Links to existing central private DNS zones; never a duplicate zone.
- **ACR.** One Premium registry per zone, private endpoint, admin user disabled. The production registry is geo-replicated to West US rather than duplicated.
- **Log Analytics and Application Insights.** Created, or referenced if the SOC provides a workspace.

### 9.2 `core` (per environment; per region in production)

- **Key Vault.** RBAC mode, purge protection, private endpoint. Holds vendor tokens, API keys and the gateway's session key. Secrets are seeded outside Terraform, in each production region.
- **Audit.** Event Hubs Premium namespace with Entra-only authentication. Hubs for MCP exchanges, LLM audit and first-party activity. Consumer groups for usage and cost and one reserved for future subscribers (DLP, security, evals). The APIM managed identity is granted sender on the LLM audit hub only. Event Hubs Capture writes every hub to the evidence container using a managed identity. One geo-redundant storage account with shared key disabled and two containers: `outbox` with a lifecycle rule, and `evidence` for long-term storage with a time-based retention policy and legal hold enabled. A lifecycle rule moves evidence to the cool tier and then the archive tier.
  - Capture writes one file per time window, not one per exchange. A legal hold therefore covers whole files or the container; Compliance must accept that granularity.
  - Legal holds are set and cleared by Compliance through a role scoped to the container, not by Terraform.
  - The retention policy stays unlocked in DEV and UAT and is locked in production only after G4 passes and Compliance sets the period, because locking cannot be undone.
  - Processing units are an input: one in DEV, two in production, and UAT raised to the production value for the load test.
  - Each production region has its own audit stack; consumers read both. No zero-loss claim is made without a measured failover.
- **Model backend.** Azure OpenAI or Foundry account with key authentication and public access disabled, private endpoint, deployments from an input map. The APIM managed identity is granted the invoke role.
- **Monitoring.** Diagnostic settings with their resources. Alerts: capture send failures, outbox not draining, Capture lag, Varonis timeout rate and fail-open count, authorisation failure spike, kill switch change, APIM capacity and 5xx, WAF blocks, token-limit rejections, model calls without a matching platform record, first-party ingest lag, vault errors, secret expiry, budget threshold.

### 9.3 `cluster` (per zone; per region in production)

- **AKS.** Private API server resolved through the central `privatelink.<region>.azmk8s.io` zone. Entra sign-in with Azure RBAC; local accounts and run command disabled. Standard tier. Azure CNI Overlay with Cilium; outbound type `userDefinedRouting`. System pool for add-ons only and a user pool for platform workloads, both zonal, autoscaled with a minimum of three, Azure Linux, FIPS and host encryption. Kubelet identity with AcrPull on the zone registry. Patch upgrade channel and node image OS channel. Pod and service CIDRs, FIPS and the DNS zone are fixed at creation. No secret is passed to Terraform.
- **Requirements handed to GitOps.** Namespaces, Cilium network policies, the internal ingress controller with a fixed IP in the user subnet, and a tainted UAT node pool are cluster manifests, not Terraform. UAT gateway pods run on their own nodes so a load test is not distorted by DEV and does not disturb it. If the firewall must tell DEV from UAT egress, the UAT pool moves to its own subnet (decided in G5).
- **Workload identities.** Two per hosted environment (§4), each federated to one service account in that environment's namespace, with roles on that environment's `core` resources.

### 9.4 `gateway` (per environment)

- **Entra platform API.** One application per environment, version 2 access tokens, assignment required, no groups claim, no client secrets. The identifier URI is fixed after G7: `api://<tenant-id>/ai-platform-<env>` by default, or the public gateway URL if the connector requires it.
  - Delegated scopes: `mcp.invoke`, `llm.invoke.standard`, `llm.invoke.high`.
  - App roles for applications: `Mcp.Invoke`, `Llm.Invoke.Standard`, `Llm.Invoke.High`. App role for users: `Platform.User`. Role IDs are fixed in code.
  - A federated credential per region trusts the gateway's managed identity for the on-behalf-of exchange. Unset until the cluster exists.
- **Client registrations.** The VDI public client with the WAM broker redirect URI, and the Claude Enterprise connector client with Anthropic's two callback URLs. Both are pre-authorised for `mcp.invoke`.
- **APIM.** Every object is named `aiplat-<env>-…`. Where one instance hosts more than one environment, the path also carries the environment (`/<env>/ai/…`). Two APIs with `subscription_required = false`. A shared policy fragment validates the Entra token, assigns the request ID, strips inbound identity headers and reads the kill switch named values.
  - MCP API: one wildcard API under `/ai/mcp/`, so servers are not APIM objects. Stamps the kill switch values on the request, plain HTTP passthrough to the cluster ingress, call rate limit keyed on the user for delegated tokens and on the client ID for app-only tokens, response buffering disabled, no request or response body logging (body logging breaks streaming), no automatic retries. The sign-in metadata paths are exempt from token validation.
  - LLM API: refuses when a kill switch applies, quota tier from `scp` for delegated tokens and from `roles` for app-only tokens, token limit keyed on client ID, token metrics with client ID as a dimension, managed-identity authentication to the model backend, audit event to the LLM hub.
  - APIM's built-in MCP server feature is not used, because capture, policy inspection and credential handling live in the gateway.

### 9.5 `edge` (per zone)

One Front Door Premium profile per zone with a WAF policy, custom domains and managed certificates. Only the MCP API path is routed. The WAF allows only Anthropic's published source ranges. In production the origin group lists both regions by priority. Direct public access to APIM stays closed. Approval of the private connection on the origin side is done by the origin's owner.

The origin depends on the APIM tier. This is a fork decided at G1, and it changes the code of this root.

| APIM | How private clients and APIM's backends connect | Public path |
|---|---|---|
| v2 tier | Inbound private endpoint for clients; outbound VNet integration to the cluster and model endpoint | Front Door → Private Link → APIM, as the diagram shows |
| Classic tier in internal VNet mode | VNet injection gives both directions | Front Door → Private Link → internal Application Gateway → APIM. Classic tiers cannot combine an inbound private endpoint with VNet injection. Private Link from Front Door to Application Gateway is confirmed at G1. |
| Classic tier without VNet injection | Cannot reach the private cluster ingress or model endpoint | Not usable for this platform |

### 9.6 `onboarding` (per environment)

As §6. Contains Entra role assignments, pre-authorisations, per-server entitlement roles and downstream API permissions. No Azure resources.

## 10. Ownership

| Resource | Disposition | Owner |
|---|---|---|
| Entra tenant, Conditional Access, consent policy, SailPoint RES groups | Reference | Identity, SailPoint |
| APIM instances | Reference; platform configures `aiplat-` child objects | APIM owner |
| Hub VNet, Azure Firewall, ExpressRoute, Fortinet, central DNS zones | Reference; changes by request | Network |
| Subscriptions, management groups, baseline Azure Policy | Reference | Cloud |
| Purview, Sentinel | Reference | Compliance, SOC |
| Intune, Group Policy, managed settings, deployment of the token helper | Reference | Device management |
| Token helper for VDI | Specified and built by the platform, outside Terraform | Platform |
| Front Door, Application Gateway if needed | Create, or reference if the edge team supplies them | Platform or edge |
| Everything else in §9 | Create | Platform |
| Varonis, Anthropic, ServiceNow | External; endpoints and secret names only | Respective owners |

Default to reference when ownership is unclear. Never import a shared parent to configure its children.

## 11. Milestones

| Milestone | Deliverable | Acceptance |
|---|---|---|
| M0 | Gates G1–G9 closed, inventory inputs recorded, sign-in spike with a stub MCP server, cost estimate | Each gate has a written result or its fallback is chosen. Claude Code with the token helper and the Claude Enterprise connector both complete sign-in against Entra. |
| M1 | `bootstrap`, nonprod `landing`, DEV `core` | Private state works, no local state copy remains and bootstrap access is only through the PIM group; private DNS resolves from APIM and the agent pool |
| M2 | DEV `gateway` without MCP inputs and a first DEV `onboarding` with one test app: LLM slice, test client → APIM → model | The test client gets access only through its manifest. Valid token succeeds, unassigned client is refused by Entra, delegated and app-only clients get the right quota tier, token metric and audit event arrive. Needs no cluster. |
| M3 | Nonprod `cluster`, DEV `gateway` re-applied, server manifests added to `onboarding`, MCP slice with one vendor-token server and one on-behalf-of server | Full exchange captured before and after and present in the evidence container, on-behalf-of works without a secret, kill switch refusal is recorded, calls that bypass APIM are blocked |
| M4 | Nonprod `edge` and the Claude Enterprise custom connector | Connector completes a tool call through Front Door; direct access to APIM is refused |
| M5 | Two pilot apps through `onboarding`; first-party ingest | Onboarding needs one merge request, no platform-team code change and no second approval; transcripts and usage arrive in the event stream |
| M6 | UAT | Load test at the §5.1 peak figures including the morning ramp, on production-sized Event Hubs and an APIM tier that represents production. Failure injection for Varonis, Event Hubs and Key Vault. §5.3 targets confirmed or revised. |
| M7 | PROD East US, then West US | Change approval, failover drill to West US before go-live with no Terraform run, evidence retention locked, compliance sign-off |

## 12. Gates before code

| Gate | Question | If the answer is no |
|---|---|---|
| G1 | APIM. Which tier and network mode, per instance: this selects the row in §9.5. Does it support streaming passthrough and the LLM token policies for the chosen model API? Is the non-production tier representative enough for a load test? How is production laid out across East US and West US? Will the owner commit 1,500 requests per second of headroom? Shared instance with signed risk, or dedicated instance (§5)? | Headroom or isolation: a dedicated APIM instance for the platform in production. Token policies: a supported model schema, or route LLM through the gateway. Load test: run it against the production instance before go-live. |
| G2 | Can the pipeline create the private AKS cluster with the central private DNS zone, UDR egress through the firewall, FIPS and host-encrypted zonal pools, and workload identity? azurerm 5.15 supports every setting natively; prove with a throwaway cluster. Prerequisites (host encryption feature, DNS forwarding, firewall FQDNs) are listed in `modules/aks_cluster`. | `System` private DNS zone linked to the hub, or API server VNet integration |
| G3 | How does the onboarding identity create app role assignments on the platform API without a tenant-wide escalation path? In order of preference: an owner-scoped or delegated mechanism confirmed by the identity team; identity-team automation that consumes the manifest; an isolated identity holding `AppRoleAssignment.ReadWrite.All` with explicit risk acceptance. Needed by M2. | The identity team applies assignments by request from the manifest until automation is agreed. Assignment stays required. |
| G4 | Does the evidence container accept Event Hubs Capture and the gateway's direct writes under a time-based retention policy with legal hold, through the storage firewall, using managed identities? Test unlocked in DEV. | Capture to a plain container and add an evidence writer that copies into the immutable container |
| G5 | Network: CIDRs per region for the spoke and the operations VNet, hub IDs, Fortinet next hop, Azure Firewall and ExpressRoute path, DNS zone IDs, and a private path from each APIM instance to the cluster ingress and model endpoint. | `landing` cannot be applied |
| G6 | Approval for a private agent pool per zone, created by `bootstrap` and separate from the clusters this plan creates, with a pool in each production region. Who runs the one-time bootstrap, and from where? Where does the Jenkins controller run, and does it survive the loss of East US? | An existing operations cluster that this plan does not create |
| G7 | Claude integration, proven with a stub server at M0 (`spike/m0-signin`). Spike research: Anthropic and Microsoft guidance say Entra needs the full MCP server URL, path included, as an identifier URI; if confirmed, D14's one path per server needs one identifier URI per server (an Entra change per server) or a single aggregated MCP path, and the test matrix decides which. Entra's client ID metadata document (CIMD) preview may replace pre-registered clients. Anthropic publishes `160.79.104.0/21` as its egress range. Does Claude Code accept a token from the helper? Does the connector complete sign-in against Entra with a pre-registered client and per-server paths? Which identifier URI does that require? What are Anthropic's source ranges? Which mechanism carries first-party transcripts and usage through Purview into Event Hubs, and who owns it? | Connector: keep the public path closed until it works. Ingest: write directly to Event Hubs and let Purview consume from there. |
| G8 | Secondary region. Is AKS with the chosen VM sizes available in West US, are the model quotas available, and is the lack of availability zones there acceptable? What are RTO and RPO? | Use West US 3 as secondary, or reduce the secondary to cold standby |
| G9 | Varonis. What rate limit and response time does the vendor commit to, against 600 checks per second at peak and a 500 ms timeout? | Lower the peak with per-user rate limits, or agree with Risk which tools skip the result check |

## 13. Inputs still needed

Tenant ID. Subscription IDs for nonprod and prod. APIM names, resource groups, tiers and subnets. Naming and tag standard. AKS version (1.32 or later), node sizes, FIPS requirement, central AKS private DNS zone ID per region, cluster admin group IDs. Approved models, regions and quotas. RES group IDs, including the all-users group. Log Analytics workspace decision. Customer-managed key requirement. Evidence retention period and redaction rules. Varonis endpoint. Purview account. Public hostname and verified domain for the connector. Number of MCP servers in the managed client configuration. Measured payload sizes. LLM tokens per minute for enterprise apps. First-party transcript volume. Pilot apps and MCP servers with their credential type.

**Cost estimate, due at M0.** First list-price estimate (`docs/cost-estimate.md`, Azure retail prices, 2026-11-29): about 11,210 USD a month in month 1, excluding Azure OpenAI and APIM (13,450 with ARO, revision 3.4). Main drivers: three AKS clusters (nonprod, production East US, production West US standby); four Event Hubs Premium namespaces; two Front Door Premium profiles; model capacity in two regions; evidence storage growing by the §5.1 figure for the full retention period; a dedicated APIM instance if G1 selects one.

## 14. Alignment with the architecture diagram

| Diagram element | Where it is in this plan |
|---|---|
| Entra ID, SailPoint RES groups, SSO via WAM broker, validate-jwt | §6 clients and tokens, §9.4 |
| Developer tools on VDI, managed settings, device management | §6 clients, §10 |
| Ingress (API Management): auth, request ID, kill switch named value | §9.4, D13 |
| 1 Capture and kill switch, 2 Server access, 3 Policy, 4 Server credentials | Stages of `mcp-gateway`, §4. One service instead of four, by decision D8. |
| Varonis verdict: fail open for read, fail closed for write, on timeout | D12 |
| Key Vault: on-behalf-of, vendor token, per server type | §4, §6 server manifest |
| Network egress: Fortinet, east-west to spokes, Azure Firewall and ExpressRoute, external | §9.1, §9.3 |
| Claude Enterprise custom connector, Front Door WAF, Private Link | D9, §9.5. As drawn on a v2 APIM tier; with an Application Gateway on a classic tier. |
| First-party ingestors, via Purview, Microsoft 365 connectors | D10, §4 |
| Event Hubs Premium, Blob outbox and long-term storage | D11, §9.2 |
| Subscribers: evidence with WORM and legal hold, usage and cost, future | §9.2. The boards themselves are application scope. |
| Primary East US, secondary West US | D6, G8 |

Not on the diagram and added by this plan: the LLM path through APIM (D1), manifest-based onboarding (D2), two trust zones (D5), one path per server (D14), a second kill switch value for per-app and per-server stops (D13).

## 15. Changes from 2.1

| 2.1 | 3.3 | Reason |
|---|---|---|
| LLM governance optional | LLM path is mandatory and served by APIM | The goal covers chatbots and agents, not only MCP |
| Onboarding as a Terraform map plus a separate runtime catalogue, delivered last | One manifest feeding both | Onboarding is the product; two sources of truth drift |
| About forty states, twenty-six modules, a second observability pass | Twenty states, ten modules, diagnostics with their resources | Fewer cross-state contracts and no hand-built dependency graph in Jenkins |
| Six chained services on the cluster | One `mcp-gateway` service | Each hop multiplied latency and failure probability |
| Front Door, then Application Gateway, then APIM | Depends on the APIM tier | Classic tiers cannot combine a private endpoint with VNet injection |
| Varonis timeout: both closed proposed | Read open, write closed, as drawn | Diagram is the agreed behaviour; Risk sign-off recorded as outstanding |
| Three logical audit stores, two accounts | One account, two containers | Staging is added only if G4 fails |
| Terraform on cluster-hosted agents | Private VM scale set agents | Bootstrap circularity and production credentials on a nonprod cluster |
| Replan after merge, apply the reviewed plan | Post-merge plan is the one approved and applied | The two statements conflicted |
| Eighteen open questions | Fifteen decisions, nine gates, one input list | Open questions blocked every root |
| ARO (3.4) | AKS (3.5) | Native Terraform support, no pull secret or OpenShift licence, about 2,240 USD a month less at list price |
| Three environments as peers | Two trust zones | Matches the APIM split and removes one cluster |
| No load or service targets | §5.1 and §5.3 | Sizing and acceptance need numbers |

No Azure resources have been provisioned and no Terraform has been run for this revision. Provider and service behaviour named in the gates has not been verified against the tenant.
