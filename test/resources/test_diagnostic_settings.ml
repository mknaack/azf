open Azf
open Azf_resources

let ( let* ) = Result.bind

let print = function
  | Ok d -> print_endline (Deployment.to_string d)
  | Error e -> print_endline (Error.to_string e)

let%expect_test "web app logs to a workspace" =
  let site_name = Parameter.string "siteName" in
  print
    (let* plan = Server_farm.(build [ name "myplan" ]) in
     let* app =
       Web_app.(build [ name_of (Parameter site_name); service_plan plan ])
     in
     let* logs = Log_analytics.(build [ name "my-logs" ]) in
     let* diagnostics =
       Diagnostic_settings.(
         build
           [
             name "default";
             target (Web_app.resource_id app);
             workspace logs;
             add_log (Category "AppServiceHTTPLogs");
             add_log (Category "AppServiceConsoleLogs");
             add_metric All_metrics;
           ])
     in
     let* plan_diagnostics =
       Diagnostic_settings.(
         build
           [
             name "default";
             target (Server_farm.resource_id plan);
             workspace logs;
             add_metric All_metrics;
           ])
     in
     let after =
       Arm_resource.
         {
           (Server_farm.to_arm_resource
              (Result.get_ok Server_farm.(build [ name "otherplan" ])))
           with
           depends_on = [ Diagnostic_settings.resource_id diagnostics ];
         }
     in
     Arm.(
       build
         [
           add_resource plan;
           add_resource app;
           add_resource logs;
           add_resource diagnostics;
           add_resource plan_diagnostics;
           add_arm_resource after;
         ]));
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": { "siteName": { "type": "string" } },
      "resources": [
        {
          "type": "Microsoft.Web/serverfarms",
          "apiVersion": "2022-09-01",
          "name": "myplan",
          "location": "[resourceGroup().location]",
          "sku": {
            "name": "F1",
            "tier": "Free",
            "size": "F1",
            "family": "F",
            "capacity": 1
          },
          "kind": "app",
          "properties": { "reserved": false }
        },
        {
          "type": "Microsoft.Web/sites",
          "apiVersion": "2022-09-01",
          "name": "[parameters('siteName')]",
          "location": "[resourceGroup().location]",
          "kind": "app",
          "dependsOn": [ "[resourceId('Microsoft.Web/serverfarms', 'myplan')]" ],
          "properties": {
            "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', 'myplan')]",
            "httpsOnly": true,
            "siteConfig": { "alwaysOn": false, "minTlsVersion": "1.2" }
          }
        },
        {
          "type": "Microsoft.OperationalInsights/workspaces",
          "apiVersion": "2023-09-01",
          "name": "my-logs",
          "location": "[resourceGroup().location]",
          "properties": { "sku": { "name": "PerGB2018" }, "retentionInDays": 30 }
        },
        {
          "type": "Microsoft.Insights/diagnosticSettings",
          "apiVersion": "2021-05-01-preview",
          "name": "default",
          "scope": "[concat('Microsoft.Web/sites/', parameters('siteName'))]",
          "dependsOn": [
            "[resourceId('Microsoft.OperationalInsights/workspaces', 'my-logs')]",
            "[resourceId('Microsoft.Web/sites', parameters('siteName'))]"
          ],
          "properties": {
            "workspaceId": "[resourceId('Microsoft.OperationalInsights/workspaces', 'my-logs')]",
            "logs": [
              { "category": "AppServiceHTTPLogs", "enabled": true },
              { "category": "AppServiceConsoleLogs", "enabled": true }
            ],
            "metrics": [ { "category": "AllMetrics", "enabled": true } ]
          }
        },
        {
          "type": "Microsoft.Insights/diagnosticSettings",
          "apiVersion": "2021-05-01-preview",
          "name": "default",
          "scope": "Microsoft.Web/serverfarms/myplan",
          "dependsOn": [
            "[resourceId('Microsoft.OperationalInsights/workspaces', 'my-logs')]",
            "[resourceId('Microsoft.Web/serverfarms', 'myplan')]"
          ],
          "properties": {
            "workspaceId": "[resourceId('Microsoft.OperationalInsights/workspaces', 'my-logs')]",
            "metrics": [ { "category": "AllMetrics", "enabled": true } ]
          }
        },
        {
          "type": "Microsoft.Web/serverfarms",
          "apiVersion": "2022-09-01",
          "name": "otherplan",
          "location": "[resourceGroup().location]",
          "sku": {
            "name": "F1",
            "tier": "Free",
            "size": "F1",
            "family": "F",
            "capacity": 1
          },
          "kind": "app",
          "dependsOn": [
            "[extensionResourceId(resourceId('Microsoft.Web/sites', parameters('siteName')), 'Microsoft.Insights/diagnosticSettings', 'default')]"
          ],
          "properties": { "reserved": false }
        }
      ],
      "outputs": {}
    }
    |}]

let%expect_test "validation" =
  let check transformers =
    match Diagnostic_settings.build transformers with
    | Ok _ -> print_endline "ok"
    | Error e -> print_endline (Error.to_string e)
  in
  let site = Resource_id.make ~type_name:"Microsoft.Web/sites" "myapp" in
  let ws =
    Resource_id.in_group ~resource_group:(Literal "hub")
      ~type_name:"Microsoft.OperationalInsights/workspaces" (Literal "logs")
  in
  check [];
  check Diagnostic_settings.[ name "d" ];
  check Diagnostic_settings.[ name "d"; target site ];
  check Diagnostic_settings.[ name "d"; target site; workspace_id ws ];
  check
    Diagnostic_settings.
      [ name "d"; target site; workspace_id ws; add_log Audit ];
  check
    Diagnostic_settings.
      [
        name "d";
        target site;
        workspace_id ws;
        add_log (Category "AppServiceHTTPLogs");
        add_log All_logs;
      ];
  check
    Diagnostic_settings.
      [
        name "d";
        target
          (Resource_id.in_group ~resource_group:(Literal "other")
             ~type_name:"Microsoft.Web/sites" (Literal "app"));
        workspace_id ws;
        add_metric All_metrics;
      ];
  [%expect
    {|
    Diagnostic settings name is required
    Diagnostic settings target is required
    Diagnostic settings workspace is required
    Diagnostic settings need at least one log or metric category
    ok
    Diagnostic settings can't mix log categories and category groups
    Diagnostic settings target must be in the deployment's resource group
    |}]

let%expect_test "target_resource uses Resource.resource_id" =
  let logs = Result.get_ok Log_analytics.(build [ name "my-logs" ]) in
  let cosmos = Result.get_ok Cosmos_db.(build [ name "my-cosmos" ]) in
  let diag =
    Result.get_ok
      Diagnostic_settings.(
        build
          [
            name "cosmos-diag";
            target_resource cosmos;
            workspace logs;
            add_metric All_metrics;
          ])
  in
  let deployment =
    Result.get_ok
      Arm.(build [ add_resource logs; add_resource cosmos; add_resource diag ])
  in
  print_endline (Deployment.to_string deployment);
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {},
      "resources": [
        {
          "type": "Microsoft.OperationalInsights/workspaces",
          "apiVersion": "2023-09-01",
          "name": "my-logs",
          "location": "[resourceGroup().location]",
          "properties": { "sku": { "name": "PerGB2018" }, "retentionInDays": 30 }
        },
        {
          "type": "Microsoft.DocumentDB/databaseAccounts",
          "apiVersion": "2025-04-15",
          "name": "my-cosmos",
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
            "enableFreeTier": false
          }
        },
        {
          "type": "Microsoft.Insights/diagnosticSettings",
          "apiVersion": "2021-05-01-preview",
          "name": "cosmos-diag",
          "scope": "Microsoft.DocumentDB/databaseAccounts/my-cosmos",
          "dependsOn": [
            "[resourceId('Microsoft.OperationalInsights/workspaces', 'my-logs')]",
            "[resourceId('Microsoft.DocumentDB/databaseAccounts', 'my-cosmos')]"
          ],
          "properties": {
            "workspaceId": "[resourceId('Microsoft.OperationalInsights/workspaces', 'my-logs')]",
            "metrics": [ { "category": "AllMetrics", "enabled": true } ]
          }
        }
      ],
      "outputs": {}
    }
    |}]
