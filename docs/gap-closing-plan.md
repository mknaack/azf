# Plan: closing the landing-zone gaps

How to close the gaps listed in [gap-analysis.md](gap-analysis.md), as a
sequence of PRs. Each PR is self-contained, keeps existing templates
byte-identical unless stated, and adds expect tests plus a Bicep decompile
check of the affected example.

**Goal:** azf can emit a template that is *semantically* equivalent to the
reference landing zone (same resources, properties, names and dependency
order), not a byte-identical copy of it. That lets azf keep its own shapes,
e.g. `reference(resourceId(...))` instead of `reference(concat(...))`, and
app settings in `siteConfig` instead of a separate `config/appsettings`
resource.

## Phase 0: prerequisites

- **Settle open PR #9** (`Arm` builder, `'state Resource.t`) before Phase 1.
  Both rewrite every builder's `t`/`name`/`location`; landing one first avoids
  a painful rebase of the other.
- **Check the reference template into the repo** (secrets and IDs scrubbed),
  e.g. `test/landing_zone/reference.json`. Phase 4 diffs against it.

## Phase 1: core engine (cross-cutting, one PR each)

### PR 1.1 — Expression-valued names (`Azf.Name`)

The fundamental blocker. ARM requires resource names to be computable at the
start of a deployment, so they may use `parameters`, `variables`, `concat`,
`format`, `uniqueString(resourceGroup().id)` etc., but never `reference`,
`listKeys` or `resourceId`. Model exactly that:

```ocaml
(* src/core/name.ml(i) *)
type t =
  | Literal of string
  | Parameter of Parameter.t
  | Variable of Variable.t          (* added in PR 1.2; Variables of string until then *)
  | Concat of t list
  | Call of string * t list          (* format, toLower, uniqueString, ... *)
  | Property of t * string           (* resourceGroup().id *)
```

- `Resource_id.t = { type_name : string; segments : Name.t list }`.
  `Resource_id.make ~type_name "a/b"` keeps today's behaviour (literal split
  on `/`); new `Resource_id.of_segments ~type_name [ ... ]` and
  `Resource_id.child parent ~type_name segment` build expression ids.
- `Arm_resource.t.name : Name.t`. Emitted as the literal, or as
  `[concat(seg1, '/', seg2)]` / `[parameters('x')]` for expressions.
- `Arm_expression.resource_id_call` emits one argument per segment, quoting
  only literals: `resourceId('Microsoft.Web/sites', parameters('siteName'))`.
- `Arm_expression.Name of Name.t` (or `Arm_expression.of_name`) so names can be
  reused in other expressions; `Arm_expression.parameters` and
  `Deployment.to_string` also collect parameters from names and resource ids,
  so a name parameter is hoisted automatically.
- `Resource_id.equal` compares segments structurally (expression names compare
  exactly, matching the duplicate check in PR #9).
- Builders: `config.name : Name.t option`. `name : string -> config -> config`
  stays and is validated as today; new `name_of : Azf.Name.t -> config -> config`
  skips validation for non-literals (Azure validates at deployment time).
  `Cosmos_db` child names become `Resource_id.child` segments.

Why a restricted `Name.t` rather than `Arm_expression.t` names: it encodes the
ARM rule in the type, and it avoids a module cycle (`Arm_expression` already
depends on `Resource_id`).

### PR 1.2 — `variables` section

- `Azf.Variable.t = { name : string; value : Arm_expression.t }` (or
  `Parameter.Value.t` for literals), declared with `Variable.make`.
- `Arm_expression.Variables of string` becomes `Variable of Variable.t`,
  carrying the definition — the same hoisting design as parameters: any
  variable used by a resource, name or output is added to the template's
  `variables` block (first wins on a name clash), and the parameters used in
  its value are hoisted too. `Deployment.add_variable` for unused ones.
- `Deployment.to_string` emits `variables` after `parameters`, omitted when
  empty.

### PR 1.3 — `condition`, `identity` and `scope` on resources

- `Arm_resource.t` gains `condition : Arm_expression.t option`,
  `identity : Identity.t option`, `scope : Resource_id.t option`.
- `Azf.Identity.t = None_ | System_assigned | User_assigned of Resource_id.t list
  | System_and_user_assigned of Resource_id.t list`, serialized to
  `{ "type": ..., "userAssignedIdentities": { "[resourceId(...)]": {} } }`.
  User-assigned ids are recorded as references.
- `scope` is needed for extension resources (diagnostic settings, Phase 2).
  Emitted in the `Microsoft.Web/sites/<name>` form Bicep uses, and
  recorded as a reference so the target is in `dependsOn`.
- Each builder gets `condition` and `identity` transformers only where Azure
  supports them (identity: `Web_app`, `Cosmos_db`; condition: all).

### PR 1.4 — function helpers

Small additions to `Arm_expression`: `tenant_id` (`tenant().tenantId`),
`subscription_id`, `resource_group_id`, `unique_string`, `format`, `to_lower`.
The `reference(concat(...)).InstrumentationKey` case needs no new constructor:
after PR 1.1, `App_insights.instrumentation_key` emits the equivalent
`reference(resourceId(..., parameters(...))).InstrumentationKey` and keeps the
dependency tracking that a raw `concat` id would lose.

## Phase 2: new resource modules

### PR 2.1 — `Private_endpoint` (`privateEndpoints` + `privateDnsZoneGroups`)

```ocaml
Private_endpoint.(build [
  name_of (Name.Concat [ Parameter site_name; Literal "-pe" ]);
  target (Web_app.resource_id app) Group_id.Sites;
  subnet subnet_id;
  add_dns_zone "privatelink-azurewebsites-net" dns_zone_id;
])
```

- `Group_id.t`: `Sites`, `Sql` (Cosmos NoSQL), `Blob`, `File`, `Queue`,
  `Table`, `Vault`, `Other of string`.
- The subnet and private DNS zones usually live in a hub resource group, so
  they are not built by azf. `Resource_id` needs ids outside the current
  resource group: `Resource_id.external ~subscription ~resource_group
  ~type_name segments` (emits the 3+-argument `resourceId(sub, rg, type, ...)`)
  and `Resource_id.of_expression` for a full id passed as a parameter. These
  ids are never added to `dependsOn`.
- `to_arm_resources` returns the endpoint and, when zones are set, its
  `privateDnsZoneGroups/default` child (via `Resource_id.child`).

### PR 2.2 — `Diagnostic_settings` (`Microsoft.Insights/diagnosticSettings`)

- Emitted as an extension resource with `scope` (PR 1.3) rather than the legacy
  `Microsoft.Web/sites/providers/diagnosticSettings` type; ARM treats both the
  same.
- `build [ name ...; target (Web_app.resource_id app); workspace log_analytics;
  add_log (Category "AppServiceHTTPLogs"); add_log (Category_group All_logs);
  add_metric All_metrics ]`. Requires a target and at least one destination
  (workspace now; storage account / event hub later).

## Phase 3: extend existing modules

### PR 3.1 — `Web_app`: containers and networking

- `Runtime.Docker of { image : string; tag : string }` →
  `linuxFxVersion = "DOCKER|image:tag"` and `kind = "app,linux,container"`;
  error on a Windows plan. Optional `docker_registry` setting
  (`DOCKER_REGISTRY_SERVER_URL`, …) and `acr_use_managed_identity`.
- `vnet_integration subnet_id` (`virtualNetworkSubnetId`) with
  `vnet_route_all`, `vnet_image_pull`, `vnet_content_share` flags.
- `public_network_access : Network_access.t` (`Enabled | Disabled`), a shared
  `Azf_resources.Network_access` module reused by `Cosmos_db`.

### PR 3.2 — `Web_app`: site config surface

Each a typed transformer: `cors`, `ftps_state` (`All_allowed | Ftps_only |
Disabled`), `min_tls_version`, `http20_enabled`, `health_check_path`,
`client_affinity`, `client_cert_mode` (`Required | Optional |
Optional_interactive_user`), `add_ip_restriction` / `add_scm_ip_restriction`
(record: name, priority, action, `Ip_address of string | Service_tag of string
| Subnet of Resource_id.t`), `add_virtual_application`,
`key_vault_reference_identity` (needs PR 1.3 identity).

### PR 3.3 — `Web_app`: child config resources

- `auth` (Easy Auth v2) → `Microsoft.Web/sites/config` named `authsettingsV2`,
  a child via `Resource_id.child`. `Auth.Azure_ad { client_id;
  client_secret_setting_name; tenant_id; allowed_audiences }` builds
  `openIdIssuer = concat('https://sts.windows.net/', tenant().tenantId,
  '/v2.0')` by default; `unauthenticated_action` variant;
  `auth_condition` (e.g. `Parameter enable_authentication`) via PR 1.3.
- `basic_publishing_credentials ~ftp:false ~scm:false` → two
  `basicPublishingCredentialsPolicies` children.
- `add_custom_domain` → `hostNameBindings` children and `hostNameSslStates`.
- App settings stay in `siteConfig` (no separate `config/appsettings`
  resource); the auth child depends on the site, which gives the same
  ordering guarantee.
- `to_arm_resource` becomes `to_arm_resources` (site + children), matching
  `Cosmos_db`. The cosmos `child` helper moves to a shared internal module.

### PR 3.4 — `Cosmos_db` hardening

`public_network_access`, `disable_local_auth`,
`disable_key_based_metadata_write_access`, `min_tls_version`,
`backup_policy` (`Periodic { interval_minutes; retention_hours;
storage_redundancy } | Continuous Tier_7_days | Continuous Tier_30_days`),
`add_ip_rule`, `add_virtual_network_rule`, `network_acl_bypass`
(`None_ | Azure_services` + resource ids), `cors`, `identity` (PR 1.3),
`analytical_storage`. Validate backup ranges; document that
`disable_local_auth` makes `primary_key`/`connection_string` unusable at
runtime.

### PR 3.5 — `Server_farm` scaling options

`zone_redundant`, `per_site_scaling`, `maximum_elastic_worker_count`,
`elastic_scale`, `target_worker_count`, `target_worker_size`, and pass the
SKU's `size`/`family` to `Sku.make`. Validate `zone_redundant` needs capacity
≥ 3 and a Premium/Isolated SKU.

### PR 3.6 — `App_insights` proactive detection (optional)

`add_proactive_detection Rule.Slow_page_load_time ~enabled ~send_emails
~custom_emails` → `components/ProactiveDetectionConfigs` children. Azure
creates these with defaults, so the 12 entries in the reference template are
most likely export noise; implement only if the non-default values matter.

## Phase 4: landing-zone example and regression check

- `examples/landing_zone.ml`: the reference template rebuilt with azf
  (parameters, Cosmos DB, three container apps, plans, App Insights, Log
  Analytics, private endpoints, diagnostic settings, Easy Auth).
- A test that compares it to `reference.json` after normalization: same set of
  `(type, name)` pairs, same properties (ignoring key order and azf's
  equivalent forms), same `dependsOn` closure.
- CI runs Bicep decompile on it like the other examples.

## Order and dependencies

| PR | Depends on | Size |
| --- | --- | --- |
| 1.1 Names | #9 settled | L |
| 1.2 Variables | 1.1 | S |
| 1.3 condition / identity / scope | 1.1 | M |
| 1.4 Function helpers | — | S |
| 2.1 Private_endpoint | 1.1 | M |
| 2.2 Diagnostic_settings | 1.3 | M |
| 3.1 Web_app containers & networking | 1.1 | M |
| 3.2 Web_app site config | 1.3 | M |
| 3.3 Web_app child config | 1.3, 1.4 | L |
| 3.4 Cosmos_db hardening | 1.3, 3.1 (`Network_access`) | M |
| 3.5 Server_farm scaling | — | S |
| 3.6 Proactive detection | 1.1 | S (optional) |
| 4 Landing-zone example | all | M |

After Phase 1, Phases 2 and 3 are independent of each other and can run in
parallel. 1.4 and 3.5 can go any time.

## Open decisions

1. **Name representation (PR 1.1):** restricted `Azf.Name.t` (recommended) vs.
   full `Arm_expression.t` names with `Resource_id` and `Arm_expression` merged
   into one recursive module.
2. **Fidelity:** semantically equivalent template (recommended) vs.
   byte-identical to the reference.
3. **Export noise:** skip proactive detection configs and the default
   `*.azurewebsites.net` host-name binding (recommended); keep
   `basicPublishingCredentialsPolicies` since disabling basic auth matters
   for security.
4. **Diagnostic settings form:** extension resource with `scope` (recommended)
   vs. legacy nested `providers/diagnosticSettings` type.
