open Azf
open Azf_resources

let ( let* ) = Result.bind

let endpoint_subnet =
  Resource_id.of_expression
    ~type_name:"Microsoft.Network/virtualNetworks/subnets"
    (Parameter (Parameter.string "endpointSubnetId"))

let dns_zone =
  Resource_id.of_expression ~type_name:"Microsoft.Network/privateDnsZones"
    (Parameter (Parameter.string "privateDnsZoneId"))

let child ~parent ~type_name ~name ~api_version ?(expressions = []) properties =
  Child.make ~parent ~api_version ~expressions
    (Resource_id.child parent ~type_name (Literal name))
    properties

let template =
  let* cosmos =
    Cosmos_db.(
      build
        [
          name "sample-cosmos";
          capacity_mode Serverless;
          public_network_access Disabled;
        ])
  in
  let* logs = Log_analytics.(build [ name "sample-workspace" ]) in
  let* insights =
    App_insights.(build [ name "sample-insights"; workspace logs ])
  in
  let* plan = Server_farm.(build [ name "sample-plan"; sku B1; os Linux ]) in
  let* site =
    Web_app.(
      build
        [
          name "sample-site";
          service_plan plan;
          runtime (Docker { image = "registry.example.test/sample"; tag = "1" });
          app_insights insights;
          add_secret_setting "AUTH_SECRET";
          auth
            (Auth.azure_ad ~client_secret_setting_name:"AUTH_SECRET"
               (Parameter (Parameter.string "authClientId")));
          auth_condition (Parameter (Parameter.bool "enableAuth"));
          basic_publishing_credentials ~ftp:false ~scm:false;
          add_custom_domain "app.example.test";
          vnet_integration endpoint_subnet;
          public_network_access Disabled;
        ])
  in
  let* endpoint =
    Private_endpoint.(
      build
        [
          name "sample-endpoint";
          target (Web_app.resource_id site) Sites;
          subnet endpoint_subnet;
          add_dns_zone "site-zone" dns_zone;
        ])
  in
  let* diagnostics =
    Diagnostic_settings.(
      build
        [
          name "sample-diagnostics";
          target (Web_app.resource_id site);
          workspace logs;
          add_log (Category "AppServiceHTTPLogs");
          add_metric All_metrics;
        ])
  in
  let cosmos_id = Cosmos_db.resource_id cosmos in
  let insights_id = App_insights.resource_id insights in
  (* These two legacy/less-common child types have no dedicated builders. *)
  let role =
    child ~parent:cosmos_id
      ~type_name:"Microsoft.DocumentDB/databaseAccounts/sqlRoleDefinitions"
      ~name:"11111111-1111-1111-1111-111111111111" ~api_version:"2022-11-15"
      ~expressions:[ Arm_expression.Resource_id cosmos_id ]
      (`Assoc
         [
           ("roleName", `String "Sample reader");
           ("type", `String "CustomRole");
           ("assignableScopes", `List [ `String "/" ]);
           ( "permissions",
             `List
               [
                 `Assoc
                   [
                     ( "dataActions",
                       `List
                         [
                           `String
                             "Microsoft.DocumentDB/databaseAccounts/readMetadata";
                         ] );
                     ("notDataActions", `List []);
                   ];
               ] );
         ])
  in
  let detection =
    child ~parent:insights_id
      ~type_name:"Microsoft.Insights/components/ProactiveDetectionConfigs"
      ~name:"sample-detection" ~api_version:"2018-05-01-preview"
      (`Assoc
         [
           ("enabled", `Bool true);
           ("customEmails", `List []);
           ("sendEmailsToSubscriptionOwners", `Bool false);
           ( "ruleDefinitions",
             `Assoc
               [
                 ("Name", `String "sample-detection");
                 ("DisplayName", `String "Sample detection");
                 ("Description", `String "Sample anomaly rule");
                 ("IsEnabledByDefault", `Bool true);
                 ("IsHidden", `Bool false);
                 ("IsInPreview", `Bool false);
                 ("SupportsEmailNotifications", `Bool true);
               ] );
         ])
  in
  Arm.(
    build
      [
        add_resource cosmos;
        add_arm_resource role;
        add_resource logs;
        add_resource insights;
        add_arm_resource detection;
        add_resource plan;
        add_resource site;
        add_resource diagnostics;
        add_resource endpoint;
      ])

let%expect_test "representative landing zone" =
  (match template with
  | Ok d -> print_endline (Deployment.to_string d)
  | Error e -> print_endline (Error.to_string e));
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {
        "endpointSubnetId": { "type": "string" },
        "AUTH_SECRET": { "type": "securestring" },
        "enableAuth": { "type": "bool" },
        "authClientId": { "type": "string" },
        "privateDnsZoneId": { "type": "string" }
      },
      "resources": [
        {
          "type": "Microsoft.DocumentDB/databaseAccounts",
          "apiVersion": "2025-04-15",
          "name": "sample-cosmos",
          "location": "[resourceGroup().location]",
          "kind": "GlobalDocumentDB",
          "properties": {
            "databaseAccountOfferType": "Standard",
            "consistencyPolicy": { "defaultConsistencyLevel": "Session" },
            "locations": [
              {
                "locationName": "[resourceGroup().location]",
                "failoverPriority": 0,
                "isZoneRedundant": false
              }
            ],
            "capabilities": [ { "name": "EnableServerless" } ],
            "enableFreeTier": false,
            "publicNetworkAccess": "Disabled"
          }
        },
        {
          "type": "Microsoft.DocumentDB/databaseAccounts/sqlRoleDefinitions",
          "apiVersion": "2022-11-15",
          "name": "sample-cosmos/11111111-1111-1111-1111-111111111111",
          "dependsOn": [
            "[resourceId('Microsoft.DocumentDB/databaseAccounts', 'sample-cosmos')]"
          ],
          "properties": {
            "roleName": "Sample reader",
            "type": "CustomRole",
            "assignableScopes": [ "/" ],
            "permissions": [
              {
                "dataActions": [
                  "Microsoft.DocumentDB/databaseAccounts/readMetadata"
                ],
                "notDataActions": []
              }
            ]
          }
        },
        {
          "type": "Microsoft.OperationalInsights/workspaces",
          "apiVersion": "2023-09-01",
          "name": "sample-workspace",
          "location": "[resourceGroup().location]",
          "properties": { "sku": { "name": "PerGB2018" }, "retentionInDays": 30 }
        },
        {
          "type": "Microsoft.Insights/components",
          "apiVersion": "2020-02-02",
          "name": "sample-insights",
          "location": "[resourceGroup().location]",
          "kind": "web",
          "dependsOn": [
            "[resourceId('Microsoft.OperationalInsights/workspaces', 'sample-workspace')]"
          ],
          "properties": {
            "Application_Type": "web",
            "WorkspaceResourceId": "[resourceId('Microsoft.OperationalInsights/workspaces', 'sample-workspace')]",
            "IngestionMode": "LogAnalytics",
            "DisableIpMasking": false
          }
        },
        {
          "type": "Microsoft.Insights/components/ProactiveDetectionConfigs",
          "apiVersion": "2018-05-01-preview",
          "name": "sample-insights/sample-detection",
          "dependsOn": [
            "[resourceId('Microsoft.Insights/components', 'sample-insights')]"
          ],
          "properties": {
            "enabled": true,
            "customEmails": [],
            "sendEmailsToSubscriptionOwners": false,
            "ruleDefinitions": {
              "Name": "sample-detection",
              "DisplayName": "Sample detection",
              "Description": "Sample anomaly rule",
              "IsEnabledByDefault": true,
              "IsHidden": false,
              "IsInPreview": false,
              "SupportsEmailNotifications": true
            }
          }
        },
        {
          "type": "Microsoft.Web/serverfarms",
          "apiVersion": "2022-09-01",
          "name": "sample-plan",
          "location": "[resourceGroup().location]",
          "sku": {
            "name": "B1",
            "tier": "Basic",
            "size": "B1",
            "family": "B",
            "capacity": 1
          },
          "kind": "linux",
          "properties": { "reserved": true }
        },
        {
          "type": "Microsoft.Web/sites",
          "apiVersion": "2022-09-01",
          "name": "sample-site",
          "location": "[resourceGroup().location]",
          "kind": "app,linux,container",
          "dependsOn": [
            "[resourceId('Microsoft.Web/serverfarms', 'sample-plan')]",
            "[resourceId('Microsoft.Insights/components', 'sample-insights')]"
          ],
          "properties": {
            "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', 'sample-plan')]",
            "httpsOnly": true,
            "publicNetworkAccess": "Disabled",
            "virtualNetworkSubnetId": "[parameters('endpointSubnetId')]",
            "siteConfig": {
              "alwaysOn": false,
              "linuxFxVersion": "DOCKER|registry.example.test/sample:1",
              "minTlsVersion": "1.2",
              "appSettings": [
                {
                  "name": "APPLICATIONINSIGHTS_CONNECTION_STRING",
                  "value": "[reference(resourceId('Microsoft.Insights/components', 'sample-insights')).ConnectionString]"
                },
                { "name": "AUTH_SECRET", "value": "[parameters('AUTH_SECRET')]" }
              ]
            }
          }
        },
        {
          "condition": "[parameters('enableAuth')]",
          "type": "Microsoft.Web/sites/config",
          "apiVersion": "2022-09-01",
          "name": "sample-site/authsettingsV2",
          "dependsOn": [ "[resourceId('Microsoft.Web/sites', 'sample-site')]" ],
          "properties": {
            "platform": { "enabled": true },
            "globalValidation": {
              "requireAuthentication": true,
              "unauthenticatedClientAction": "RedirectToLoginPage",
              "redirectToProvider": "azureactivedirectory"
            },
            "identityProviders": {
              "azureActiveDirectory": {
                "enabled": true,
                "registration": {
                  "openIdIssuer": "[concat('https://sts.windows.net/', tenant().tenantId, '/v2.0')]",
                  "clientId": "[parameters('authClientId')]",
                  "clientSecretSettingName": "AUTH_SECRET"
                },
                "validation": {}
              }
            },
            "login": { "tokenStore": { "enabled": true } },
            "httpSettings": { "requireHttps": true }
          }
        },
        {
          "type": "Microsoft.Web/sites/basicPublishingCredentialsPolicies",
          "apiVersion": "2022-09-01",
          "name": "sample-site/ftp",
          "dependsOn": [ "[resourceId('Microsoft.Web/sites', 'sample-site')]" ],
          "properties": { "allow": false }
        },
        {
          "type": "Microsoft.Web/sites/basicPublishingCredentialsPolicies",
          "apiVersion": "2022-09-01",
          "name": "sample-site/scm",
          "dependsOn": [ "[resourceId('Microsoft.Web/sites', 'sample-site')]" ],
          "properties": { "allow": false }
        },
        {
          "type": "Microsoft.Web/sites/hostNameBindings",
          "apiVersion": "2022-09-01",
          "name": "sample-site/app.example.test",
          "dependsOn": [ "[resourceId('Microsoft.Web/sites', 'sample-site')]" ],
          "properties": { "hostNameType": "Verified", "sslState": "Disabled" }
        },
        {
          "type": "Microsoft.Insights/diagnosticSettings",
          "apiVersion": "2021-05-01-preview",
          "name": "sample-diagnostics",
          "scope": "Microsoft.Web/sites/sample-site",
          "dependsOn": [
            "[resourceId('Microsoft.OperationalInsights/workspaces', 'sample-workspace')]",
            "[resourceId('Microsoft.Web/sites', 'sample-site')]"
          ],
          "properties": {
            "workspaceId": "[resourceId('Microsoft.OperationalInsights/workspaces', 'sample-workspace')]",
            "logs": [ { "category": "AppServiceHTTPLogs", "enabled": true } ],
            "metrics": [ { "category": "AllMetrics", "enabled": true } ]
          }
        },
        {
          "type": "Microsoft.Network/privateEndpoints",
          "apiVersion": "2023-11-01",
          "name": "sample-endpoint",
          "location": "[resourceGroup().location]",
          "dependsOn": [ "[resourceId('Microsoft.Web/sites', 'sample-site')]" ],
          "properties": {
            "subnet": { "id": "[parameters('endpointSubnetId')]" },
            "privateLinkServiceConnections": [
              {
                "name": "sample-endpoint",
                "properties": {
                  "privateLinkServiceId": "[resourceId('Microsoft.Web/sites', 'sample-site')]",
                  "groupIds": [ "sites" ]
                }
              }
            ]
          }
        },
        {
          "type": "Microsoft.Network/privateEndpoints/privateDnsZoneGroups",
          "apiVersion": "2023-11-01",
          "name": "sample-endpoint/default",
          "dependsOn": [
            "[resourceId('Microsoft.Network/privateEndpoints', 'sample-endpoint')]"
          ],
          "properties": {
            "privateDnsZoneConfigs": [
              {
                "name": "site-zone",
                "properties": {
                  "privateDnsZoneId": "[parameters('privateDnsZoneId')]"
                }
              }
            ]
          }
        }
      ],
      "outputs": {}
    }
    |}]
