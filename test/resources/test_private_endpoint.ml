open Azf
open Azf_resources

let hub_rg = Parameter.string "hubResourceGroup"

let subnet_id =
  Resource_id.in_group ~resource_group:(Parameter hub_rg)
    ~type_name:"Microsoft.Network/virtualNetworks/subnets"
    (Literal "hub-vnet/endpoints")

let zone_id =
  Resource_id.of_expression ~type_name:"Microsoft.Network/privateDnsZones"
    (Parameter (Parameter.string "webZoneId"))

let print = function
  | Ok d -> print_endline (Deployment.to_string d)
  | Error e -> print_endline (Error.to_string e)

let%expect_test "web app endpoint with a DNS zone" =
  let site_name = Parameter.string "siteName" in
  print
    (let ( let* ) = Result.bind in
     let* plan = Server_farm.(build [ name "myplan" ]) in
     let* app =
       Web_app.(build [ name_of (Parameter site_name); service_plan plan ])
     in
     let* pe =
       Private_endpoint.(
         build
           [
             name_of (Concat [ Parameter site_name; Literal "-pe" ]);
             target (Web_app.resource_id app) Sites;
             subnet subnet_id;
             add_dns_zone "privatelink-azurewebsites-net" zone_id;
           ])
     in
     Arm.(build [ add_resource plan; add_resource app; add_resource pe ]));
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {
        "siteName": { "type": "string" },
        "hubResourceGroup": { "type": "string" },
        "webZoneId": { "type": "string" }
      },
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
          "type": "Microsoft.Network/privateEndpoints",
          "apiVersion": "2023-11-01",
          "name": "[concat(parameters('siteName'), '-pe')]",
          "location": "[resourceGroup().location]",
          "dependsOn": [
            "[resourceId('Microsoft.Web/sites', parameters('siteName'))]"
          ],
          "properties": {
            "subnet": {
              "id": "[resourceId(parameters('hubResourceGroup'), 'Microsoft.Network/virtualNetworks/subnets', 'hub-vnet', 'endpoints')]"
            },
            "privateLinkServiceConnections": [
              {
                "name": "[concat(parameters('siteName'), '-pe')]",
                "properties": {
                  "privateLinkServiceId": "[resourceId('Microsoft.Web/sites', parameters('siteName'))]",
                  "groupIds": [ "sites" ]
                }
              }
            ]
          }
        },
        {
          "type": "Microsoft.Network/privateEndpoints/privateDnsZoneGroups",
          "apiVersion": "2023-11-01",
          "name": "[concat(parameters('siteName'), '-pe/default')]",
          "dependsOn": [
            "[resourceId('Microsoft.Network/privateEndpoints', concat(parameters('siteName'), '-pe'))]"
          ],
          "properties": {
            "privateDnsZoneConfigs": [
              {
                "name": "privatelink-azurewebsites-net",
                "properties": { "privateDnsZoneId": "[parameters('webZoneId')]" }
              }
            ]
          }
        }
      ],
      "outputs": {}
    }
    |}]

let%expect_test "without DNS zones, in another subscription" =
  let hub_subnet =
    Resource_id.in_group ~subscription:(Literal "0000-hub")
      ~resource_group:(Literal "hub-rg")
      ~type_name:"Microsoft.Network/virtualNetworks/subnets" (Literal "vnet/pe")
  in
  Private_endpoint.(
    build
      [
        name "cosmos-pe";
        target
          (Resource_id.make ~type_name:"Microsoft.DocumentDB/databaseAccounts"
             "mycosmos")
          Sql;
        subnet hub_subnet;
        condition (Parameter (Parameter.bool "usePrivateEndpoints"));
      ])
  |> Result.get_ok |> Private_endpoint.to_arm_resources
  |> List.iter (fun r -> print_endline (Arm_resource.to_string r));
  [%expect
    {|
    {
      "condition": "[parameters('usePrivateEndpoints')]",
      "type": "Microsoft.Network/privateEndpoints",
      "apiVersion": "2023-11-01",
      "name": "cosmos-pe",
      "location": "[resourceGroup().location]",
      "properties": {
        "subnet": {
          "id": "[resourceId('0000-hub', 'hub-rg', 'Microsoft.Network/virtualNetworks/subnets', 'vnet', 'pe')]"
        },
        "privateLinkServiceConnections": [
          {
            "name": "cosmos-pe",
            "properties": {
              "privateLinkServiceId": "[resourceId('Microsoft.DocumentDB/databaseAccounts', 'mycosmos')]",
              "groupIds": [ "Sql" ]
            }
          }
        ]
      }
    }
    |}]

let%expect_test "validation" =
  let check transformers =
    match Private_endpoint.build transformers with
    | Ok _ -> print_endline "ok"
    | Error e -> print_endline (Error.to_string e)
  in
  let to_app =
    Private_endpoint.target
      (Resource_id.make ~type_name:"Microsoft.Web/sites" "myapp")
      Sites
  in
  check [];
  check Private_endpoint.[ name "pe" ];
  check Private_endpoint.[ name "pe"; to_app ];
  check Private_endpoint.[ name "-pe"; to_app; subnet subnet_id ];
  check Private_endpoint.[ name "pe_"; to_app; subnet subnet_id ];
  [%expect
    {|
    Private endpoint name is required
    Private endpoint target is required
    Private endpoint subnet is required
    Invalid private endpoint name "-pe": must be 2-64 characters, letters, digits, underscores, periods and hyphens only, starting with a letter or digit and ending with a letter, digit or underscore
    ok
    |}]
