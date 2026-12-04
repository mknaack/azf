# Gap analysis: generating a landing-zone ARM template with azf

The reference ARM template describes a real-world landing zone: Cosmos DB
(serverless), three Linux container web apps, App Service plans, Application
Insights, Log Analytics, private endpoints, and diagnostic settings. This
document lists what azf is missing in order to emit a template like it.

## Resource types in the template vs. azf

| ARM type in the template | azf support |
| --- | --- |
| `Microsoft.DocumentDB/databaseAccounts` | `Cosmos_db` — exists, missing features (below) |
| `Microsoft.Web/serverfarms` | `Server_farm` — exists |
| `Microsoft.Insights/components` | `App_insights` — exists |
| `Microsoft.OperationalInsights/workspaces` | `Log_analytics` — exists |
| `Microsoft.Web/sites` | `Web_app` — exists, missing features (below) |
| `microsoft.insights/components/ProactiveDetectionConfigs` | **Missing** (12 child resources in the template) |
| `Microsoft.Web/sites/config` (`web`, `authsettingsV2`) | **Missing** — no Easy Auth (`authsettingsV2`) or standalone `web` config resource |
| `Microsoft.Web/sites/basicPublishingCredentialsPolicies` | **Missing** (ftp + scm policies) |
| `Microsoft.Web/sites/hostNameBindings` | **Missing** |
| `Microsoft.Web/sites/providers/diagnosticSettings` | **Missing** — no `Diagnostic_settings` module |
| `Microsoft.Network/privateEndpoints` + `/privateDnsZoneGroups` | **Missing** (8 resources in the template) |

## Missing builder features on existing modules

- **`Web_app`** (`src/resources/web_app.ml`):
  - Docker/container apps: `kind: "app,linux,container"` and
    `linuxFxVersion = "DOCKER|image:tag"` — no `Docker` runtime variant.
  - `virtualNetworkSubnetId` (VNet integration), `publicNetworkAccess`,
    `vnetRouteAllEnabled`, `vnetImagePullEnabled`, `vnetContentShareEnabled`.
  - Most of the `web` siteConfig surface: `cors`, `ftpsState`,
    `ipSecurityRestrictions`, `scmIpSecurityRestrictions`,
    `virtualApplications`, `healthCheckPath`, `clientAffinityEnabled`,
    `clientCertEnabled`/`clientCertMode`, `hostNameSslStates`,
    `keyVaultReferenceIdentity`, etc.
  - Child `config`/`appsettings` resources: azf folds app settings into
    `siteConfig`, while the template applies a separate `appsettings` config
    resource that `authsettingsV2` then `dependsOn`. The `child` helper pattern
    used by `Cosmos_db` is not wired into `Web_app`.
- **`Cosmos_db`** (`src/resources/cosmos_db.ml`):
  - `publicNetworkAccess: Disabled`, `disableLocalAuth`,
    `disableKeyBasedMetadataWriteAccess`.
  - `backupPolicy` (periodic/continuous), `minimalTlsVersion`.
  - `ipRules`, `virtualNetworkRules`, `networkAclBypass`,
    `networkAclBypassResourceIds`, `cors`.
  - `identity`, `analyticalStorageConfiguration`, `enableAnalyticalStorage`,
    `keysMetadata`.
- **`Server_farm`** (`src/resources/server_farm.ml`): only emits `reserved` in
  properties; the template also sets `zoneRedundant`, `perSiteScaling`,
  `maximumElasticWorkerCount`, `elasticScaleEnabled`, `isSpot`,
  `targetWorkerCount`, `targetWorkerSizeId`. The template's SKU block includes
  `size` and `family` — `Sku.make` already accepts these, `Server_farm` just
  doesn't pass them. Minor.
- **`Log_analytics`**: covered — `retentionInDays` and `PerGB2018` SKU already
  supported.

## Missing core-engine features

These apply to *every* resource in the template and are the real blockers.

1. **Expression-valued names.** Every resource in the template is named by
   `parameters(...)`/`concat(...)`/`variables(...)`. `Arm_resource.t.name` is a
   plain `string` (`src/core/arm_resource.ml`), and `Resource_id.t` holds a
   literal name that `resource_id_call` splits on `/` and **quotes**
   (`src/core/arm_expression.ml`). So azf cannot emit
   `resourceId('Microsoft.Web/sites', parameters('siteName'))`, a resource
   `name` of `[parameters('...')]`, or a `dependsOn` like
   `resourceId('Microsoft.Network/privateEndpoints/privateDnsZoneGroups',
   concat(x,'-pe'), 'default')`. `Resource_id` needs `Arm_expression.t` name
   segments.
2. **`variables` section.** `Arm_expression.Variables` exists, but
   `Deployment.t` has no `variables` field (`src/core/deployment.ml`) — you can
   reference a variable but never declare one.
3. **`condition` on resources.** The template gates `authsettingsV2` on
   `"condition": "[parameters('enableAuthentication')]"`; `Arm_resource.t`
   has no `condition` field.
4. **`identity` on resources.** Cosmos DB carries `identity: { type: "None" }`;
   managed identity (`SystemAssigned`/`UserAssigned`) needs an `Arm_resource`
   field.
5. **Function helpers.** `tenant().tenantId` (used for the Easy Auth
   `openIdIssuer`) and `reference(concat(...)).InstrumentationKey` —
   `Reference` only accepts a `Resource_id.t`, emitting
   `reference(resourceId(...))`; a `reference : t -> t` / generic `Call`-based
   helper would cover the dynamic-id form. `listKeys(id, version).prop`
   already works via `Call`/`Property` (cosmos_db does this).

Parameter coverage is sufficient: `string`, `secureString`, `int`, `bool`,
`defaultValue`, `allowedValues`, `metadata.description`, and min/max
constraints are all supported.

## Suggested order of work

1. **Expression names in `Resource_id`/`Arm_resource`** — the fundamental
   blocker; without it nothing in this template can be emitted.
2. **`variables` section and `condition`/`identity` fields** on resources.
3. **`Private_endpoint` module** (`privateEndpoints` +
   `privateDnsZoneGroups`) and **`Diagnostic_settings` module** — the largest
   missing resource types.
4. **`Web_app` extensions**: `Docker` runtime variant, VNet integration,
   `publicNetworkAccess`, child `config` resources (`web`, `appsettings`,
   `authsettingsV2` / Easy Auth), `basicPublishingCredentialsPolicies`,
   `hostNameBindings`.
5. **`Cosmos_db` hardening flags**: `publicNetworkAccess`, `backupPolicy`,
   `disableLocalAuth`, network ACLs, `minimalTlsVersion`.
6. **`Proactive_detection_config`** (App Insights) — repetitive but simple
   child resources.
