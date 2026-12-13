open Azf

let print_expr e = print_endline (Arm_expression.to_string e)
let site = Resource_id.make ~type_name:"Microsoft.Web/sites" "myapp"

let%expect_test "literal strings" =
  print_expr (String "plain");
  print_expr (String "[not an expression]");
  print_expr (String "");
  [%expect {|
    plain
    [[not an expression]
    |}]

let%expect_test "child resource ids have one argument per name segment" =
  print_expr
    (Resource_id
       (Resource_id.make
          ~type_name:"Microsoft.DocumentDB/databaseAccounts/sqlDatabases"
          "myaccount/mydb"));
  [%expect
    {| [resourceId('Microsoft.DocumentDB/databaseAccounts/sqlDatabases', 'myaccount', 'mydb')] |}]

let%expect_test "expressions" =
  print_expr (Parameter (Parameter.string "appName"));
  print_expr (Variable (Variable.make "prefix" (String "app")));
  print_expr (Resource_id site);
  print_expr (Property (Reference site, "defaultHostName"));
  print_expr
    (Concat [ String "https://"; Parameter (Parameter.string "host"); Int 443 ]);
  print_expr
    (Call ("uniqueString", [ Property (Call ("resourceGroup", []), "id") ]));
  print_expr (Call ("if", [ Bool true; String "it's"; Bool false ]));
  print_expr Arm_expression.resource_group_location;
  [%expect
    {|
    [parameters('appName')]
    [variables('prefix')]
    [resourceId('Microsoft.Web/sites', 'myapp')]
    [reference(resourceId('Microsoft.Web/sites', 'myapp')).defaultHostName]
    [concat('https://', parameters('host'), 443)]
    [uniqueString(resourceGroup().id)]
    [if(true(), 'it''s', false())]
    [resourceGroup().location]
    |}]

let%expect_test "resource id equality" =
  Printf.printf "%b %b %b\n"
    (Resource_id.equal site
       (Resource_id.make ~type_name:"Microsoft.Web/sites" "myapp"))
    (Resource_id.equal site
       (Resource_id.make ~type_name:"Microsoft.Web/sites" "other"))
    (Resource_id.equal site
       (Resource_id.make ~type_name:"Microsoft.Web/serverfarms" "myapp"));
  [%expect {| true false false |}]

let minimal_resource : Arm_resource.t =
  {
    id = Resource_id.make ~type_name:"Microsoft.Web/serverfarms" "myplan";
    condition = None;
    identity = None;
    api_version = "2022-09-01";
    location = None;
    tags = [];
    sku = None;
    kind = None;
    depends_on = [];
    references = [];
    parameters = [];
    variables = [];
    properties = `Assoc [];
  }

let%expect_test "minimal resource omits optional fields" =
  print_endline (Arm_resource.to_string minimal_resource);
  [%expect
    {|
    {
      "type": "Microsoft.Web/serverfarms",
      "apiVersion": "2022-09-01",
      "name": "myplan",
      "properties": {}
    }
    |}]

let%expect_test "full resource" =
  print_endline
    (Arm_resource.to_string
       {
         minimal_resource with
         location = Some (String "westeurope");
         tags = [ ("env", "dev"); ("team", "core") ];
         sku = Some (Sku.make ~tier:"Standard" "S1");
         kind = Some "app";
         depends_on = [ site ];
       });
  [%expect
    {|
    {
      "type": "Microsoft.Web/serverfarms",
      "apiVersion": "2022-09-01",
      "name": "myplan",
      "location": "westeurope",
      "tags": { "env": "dev", "team": "core" },
      "sku": { "name": "S1", "tier": "Standard" },
      "kind": "app",
      "dependsOn": [ "[resourceId('Microsoft.Web/sites', 'myapp')]" ],
      "properties": {}
    }
    |}]

let%expect_test "resource id of resource" =
  let id = Arm_resource.resource_id minimal_resource in
  print_endline
    (Resource_id.type_name id ^ " "
    ^ Arm_expression.name_to_string (Resource_id.name id));
  [%expect {| Microsoft.Web/serverfarms myplan |}]

let%expect_test "empty deployment" =
  print_endline (Deployment.to_string Deployment.empty);
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {},
      "resources": [],
      "outputs": {}
    }
    |}]

let%expect_test "deployment with parameters, resources and outputs" =
  let deployment =
    Deployment.build
      [
        Deployment.add_parameter (Parameter.string ~default:"myapp" "appName");
        Deployment.add_parameter (Parameter.secure_string "adminPassword");
        Deployment.add_parameter (Parameter.int ~default:2 "instances");
        Deployment.add_parameter (Parameter.bool ~default:true "enabled");
        Deployment.add_parameter (Parameter.int "port");
        Deployment.add_resources [ minimal_resource ];
        Deployment.add_resource
          {
            minimal_resource with
            id =
              Resource_id.make ~type_name:"Microsoft.Web/serverfarms" "second";
          };
        Deployment.add_output
          (Output.string "host" (Property (Reference site, "defaultHostName")));
        Deployment.add_output
          (Output.int "count" (Parameter (Parameter.int "instances")));
        Deployment.add_output
          (Output.bool "on" (Parameter (Parameter.bool "enabled")));
      ]
  in
  print_endline (Deployment.to_string deployment);
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {
        "appName": { "type": "string", "defaultValue": "myapp" },
        "adminPassword": { "type": "securestring" },
        "instances": { "type": "int", "defaultValue": 2 },
        "enabled": { "type": "bool", "defaultValue": true },
        "port": { "type": "int" }
      },
      "resources": [
        {
          "type": "Microsoft.Web/serverfarms",
          "apiVersion": "2022-09-01",
          "name": "myplan",
          "properties": {}
        },
        {
          "type": "Microsoft.Web/serverfarms",
          "apiVersion": "2022-09-01",
          "name": "second",
          "properties": {}
        }
      ],
      "outputs": {
        "host": {
          "type": "string",
          "value": "[reference(resourceId('Microsoft.Web/sites', 'myapp')).defaultHostName]"
        },
        "count": { "type": "int", "value": "[parameters('instances')]" },
        "on": { "type": "bool", "value": "[parameters('enabled')]" }
      }
    }
    |}]

let%expect_test "parameter options" =
  let open Parameter in
  print_endline
    (Deployment.to_string
       (Deployment.build
          [
            Deployment.add_parameter
              (string ~default:"B1" ~allowed:[ "B1"; "S1" ]
                 ~description:"Plan size" "size");
            Deployment.add_parameter
              (secure_string ~min_length:12 ~max_length:64 "password");
            Deployment.add_parameter (int ~min_value:1 ~max_value:10 "count");
            Deployment.add_parameter
              (array ~default:[ String "a"; Int 1 ] ~min_length:1 "items");
            Deployment.add_parameter
              (object_
                 ~default:[ ("enabled", Bool true); ("tags", Array []) ]
                 "settings");
            Deployment.add_parameter (secure_object "secrets");
          ]));
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {
        "size": {
          "type": "string",
          "defaultValue": "B1",
          "allowedValues": [ "B1", "S1" ],
          "metadata": { "description": "Plan size" }
        },
        "password": { "type": "securestring", "minLength": 12, "maxLength": 64 },
        "count": { "type": "int", "minValue": 1, "maxValue": 10 },
        "items": { "type": "array", "defaultValue": [ "a", 1 ], "minLength": 1 },
        "settings": {
          "type": "object",
          "defaultValue": { "enabled": true, "tags": [] }
        },
        "secrets": { "type": "secureObject" }
      },
      "resources": [],
      "outputs": {}
    }
    |}]

let%expect_test "parameters used in expressions are added to the template" =
  let location = Parameter.string ~default:"westeurope" "location" in
  let name = Parameter.string "name" in
  let resource =
    {
      minimal_resource with
      location = Some (Parameter location);
      parameters = Arm_expression.parameters (Parameter location);
    }
  in
  print_endline
    (Deployment.to_string
       (Deployment.build
          [
            Deployment.add_parameter (Parameter.string ~default:"first" "name");
            Deployment.add_resource resource;
            Deployment.add_output
              (Output.string "both"
                 (Concat [ Parameter name; Parameter location ]));
            Deployment.add_output
              (Output.array "list" (Call ("array", [ Parameter name ])));
          ]));
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {
        "name": { "type": "string", "defaultValue": "first" },
        "location": { "type": "string", "defaultValue": "westeurope" }
      },
      "resources": [
        {
          "type": "Microsoft.Web/serverfarms",
          "apiVersion": "2022-09-01",
          "name": "myplan",
          "location": "[parameters('location')]",
          "properties": {}
        }
      ],
      "outputs": {
        "both": {
          "type": "string",
          "value": "[concat(parameters('name'), parameters('location'))]"
        },
        "list": { "type": "array", "value": "[array(parameters('name'))]" }
      }
    }
    |}]

let%expect_test "sku omits unset fields" =
  let print_sku sku =
    print_endline
      (Arm_resource.to_string { minimal_resource with sku = Some sku })
  in
  print_sku (Sku.make "Standard_LRS");
  print_sku (Sku.make ~tier:"Standard" ~size:"S1" ~family:"S" ~capacity:2 "S1");
  [%expect
    {|
    {
      "type": "Microsoft.Web/serverfarms",
      "apiVersion": "2022-09-01",
      "name": "myplan",
      "sku": { "name": "Standard_LRS" },
      "properties": {}
    }
    {
      "type": "Microsoft.Web/serverfarms",
      "apiVersion": "2022-09-01",
      "name": "myplan",
      "sku": {
        "name": "S1",
        "tier": "Standard",
        "size": "S1",
        "family": "S",
        "capacity": 2
      },
      "properties": {}
    }
    |}]

let%expect_test "locations" =
  [
    Location.Resource_group;
    West_europe;
    East_us_2;
    Us_dod_central;
    Region "austriaeast";
    Parameter (Parameter.string "location");
  ]
  |> List.iter (fun l -> print_expr (Location.to_expression l));
  [%expect
    {|
    [resourceGroup().location]
    westeurope
    eastus2
    usdodcentral
    austriaeast
    [parameters('location')]
    |}]

let site_name = Parameter.string "siteName"

let%expect_test "expression names in resource ids" =
  let by_param =
    Resource_id.of_name ~type_name:"Microsoft.Web/sites" (Parameter site_name)
  in
  print_expr (Resource_id by_param);
  print_expr
    (Resource_id
       (Resource_id.child
          (Resource_id.of_name ~type_name:"Microsoft.Network/privateEndpoints"
             (Concat [ Parameter site_name; Literal "-pe" ]))
          ~type_name:"Microsoft.Network/privateEndpoints/privateDnsZoneGroups"
          (Literal "default")));
  print_expr (Reference by_param);
  [%expect
    {|
    [resourceId('Microsoft.Web/sites', parameters('siteName'))]
    [resourceId('Microsoft.Network/privateEndpoints/privateDnsZoneGroups', concat(parameters('siteName'), '-pe'), 'default')]
    [reference(resourceId('Microsoft.Web/sites', parameters('siteName')))]
    |}]

let%expect_test "full names join segments with /" =
  let print id =
    print_endline (Arm_expression.name_to_string (Resource_id.name id))
  in
  let account =
    Resource_id.of_name ~type_name:"Microsoft.DocumentDB/databaseAccounts"
      (Parameter (Parameter.string "account"))
  in
  let db =
    Resource_id.child account
      ~type_name:"Microsoft.DocumentDB/databaseAccounts/sqlDatabases"
      (Literal "shop")
  in
  print account;
  print db;
  print
    (Resource_id.child db
       ~type_name:
         "Microsoft.DocumentDB/databaseAccounts/sqlDatabases/containers"
       (Literal "orders"));
  print (Resource_id.make ~type_name:"Microsoft.Web/sites/config" "myapp/web");
  [%expect
    {|
    [parameters('account')]
    [concat(parameters('account'), '/shop')]
    [concat(parameters('account'), '/shop/orders')]
    myapp/web
    |}]

let%expect_test "expression resource id equality" =
  let id name = Resource_id.of_name ~type_name:"Microsoft.Web/sites" name in
  Printf.printf "%b %b %b %b\n"
    (Resource_id.equal (id (Parameter site_name)) (id (Parameter site_name)))
    (Resource_id.equal (id (Parameter site_name))
       (id (Parameter (Parameter.string "other"))))
    (Resource_id.equal (id (Literal "a/b"))
       (Resource_id.make ~type_name:"Microsoft.Web/sites" "a/b"))
    (Resource_id.equal (id (Literal "siteName")) (id (Parameter site_name)));
  [%expect {| true false true false |}]

let%expect_test "parameters in names are added and drive dependsOn" =
  let plan_name = Parameter.string ~description:"Plan name" "planName" in
  let plan_id =
    Resource_id.of_name ~type_name:"Microsoft.Web/serverfarms"
      (Parameter plan_name)
  in
  let plan = { minimal_resource with id = plan_id } in
  let site =
    {
      minimal_resource with
      id =
        Resource_id.of_name ~type_name:"Microsoft.Web/sites"
          (Parameter site_name);
      references = [ plan_id ];
    }
  in
  print_endline
    (Deployment.to_string
       (Deployment.build [ Deployment.add_resources [ plan; site ] ]));
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {
        "planName": {
          "type": "string",
          "metadata": { "description": "Plan name" }
        },
        "siteName": { "type": "string" }
      },
      "resources": [
        {
          "type": "Microsoft.Web/serverfarms",
          "apiVersion": "2022-09-01",
          "name": "[parameters('planName')]",
          "properties": {}
        },
        {
          "type": "Microsoft.Web/sites",
          "apiVersion": "2022-09-01",
          "name": "[parameters('siteName')]",
          "dependsOn": [
            "[resourceId('Microsoft.Web/serverfarms', parameters('planName'))]"
          ],
          "properties": {}
        }
      ],
      "outputs": {}
    }
    |}]

let%expect_test "parameters in explicit dependencies are added" =
  let vnet =
    Resource_id.of_name ~type_name:"Microsoft.Network/virtualNetworks"
      (Parameter (Parameter.string "vnetName"))
  in
  let d =
    Deployment.build
      [
        Deployment.add_resource { minimal_resource with depends_on = [ vnet ] };
      ]
  in
  print_endline (Deployment.to_string d);
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": { "vnetName": { "type": "string" } },
      "resources": [
        {
          "type": "Microsoft.Web/serverfarms",
          "apiVersion": "2022-09-01",
          "name": "myplan",
          "dependsOn": [
            "[resourceId('Microsoft.Network/virtualNetworks', parameters('vnetName'))]"
          ],
          "properties": {}
        }
      ],
      "outputs": {}
    }
    |}]

let%expect_test "variables used anywhere are added to the template" =
  let env = Parameter.string ~default:"dev" "env" in
  let prefix : Name.variable =
    { name = "prefix"; value = Call ("toLower", [ Parameter env ]) }
  in
  let plan_name : Name.variable =
    { name = "planName"; value = Concat [ Variable prefix; Literal "-plan" ] }
  in
  let workspace =
    Variable.make "workspaceId"
      (Resource_id
         (Resource_id.of_name
            ~type_name:"Microsoft.OperationalInsights/workspaces"
            (Variable prefix)))
  in
  let resource =
    {
      minimal_resource with
      id =
        Resource_id.of_name ~type_name:"Microsoft.Web/serverfarms"
          (Variable plan_name);
      variables = Arm_expression.variables (Variable workspace);
    }
  in
  print_endline
    (Deployment.to_string
       (Deployment.build
          [
            Deployment.add_variable (Variable.make "unused" (Int 1));
            Deployment.add_resource resource;
            Deployment.add_output
              (Output.string "prefix"
                 (Variable (Variable.make "prefix" (String "ignored"))));
          ]));
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": { "env": { "type": "string", "defaultValue": "dev" } },
      "variables": {
        "unused": 1,
        "planName": "[concat(variables('prefix'), '-plan')]",
        "prefix": "[toLower(parameters('env'))]",
        "workspaceId": "[resourceId('Microsoft.OperationalInsights/workspaces', variables('prefix'))]"
      },
      "resources": [
        {
          "type": "Microsoft.Web/serverfarms",
          "apiVersion": "2022-09-01",
          "name": "[variables('planName')]",
          "properties": {}
        }
      ],
      "outputs": {
        "prefix": { "type": "string", "value": "[variables('prefix')]" }
      }
    }
    |}]

let%expect_test "only the declared variable definition is used" =
  let unused = Parameter.string "unused" in
  let inner = Variable.make "inner" (Parameter unused) in
  let output name value = Deployment.add_output (Output.string name value) in
  print_endline
    (Deployment.to_string
       (Deployment.build
          [
            Deployment.add_variable (Variable.make "x" (String "kept"));
            output "x" (Variable (Variable.make "x" (Variable inner)));
            output "inner" (Variable (Variable.make "inner" (String "own")));
          ]));
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {},
      "variables": { "x": "kept", "inner": "own" },
      "resources": [],
      "outputs": {
        "x": { "type": "string", "value": "[variables('x')]" },
        "inner": { "type": "string", "value": "[variables('inner')]" }
      }
    }
    |}]

let%expect_test "condition, scope and identity" =
  let enable = Parameter.bool ~default:true "enableAuth" in
  let site_name = Parameter.string "siteName" in
  let site =
    Resource_id.of_name ~type_name:"Microsoft.Web/sites" (Parameter site_name)
  in
  let uai =
    Resource_id.make
      ~type_name:"Microsoft.ManagedIdentity/userAssignedIdentities" "app-id"
  in
  let site_resource =
    {
      minimal_resource with
      id = site;
      identity = Some (System_and_user_assigned [ uai ]);
    }
  in
  let uai_resource = { minimal_resource with id = uai } in
  let diagnostics =
    {
      minimal_resource with
      id =
        Resource_id.extension ~scope:site
          ~type_name:"Microsoft.Insights/diagnosticSettings" (Literal "default");
      condition = Some (Parameter enable);
    }
  in
  print_endline
    (Deployment.to_string
       (Deployment.build
          [
            Deployment.add_resources
              [ diagnostics; site_resource; uai_resource ];
          ]));
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {
        "enableAuth": { "type": "bool", "defaultValue": true },
        "siteName": { "type": "string" }
      },
      "resources": [
        {
          "condition": "[parameters('enableAuth')]",
          "type": "Microsoft.Insights/diagnosticSettings",
          "apiVersion": "2022-09-01",
          "name": "default",
          "scope": "[concat('Microsoft.Web/sites/', parameters('siteName'))]",
          "dependsOn": [
            "[resourceId('Microsoft.Web/sites', parameters('siteName'))]"
          ],
          "properties": {}
        },
        {
          "type": "Microsoft.Web/sites",
          "apiVersion": "2022-09-01",
          "name": "[parameters('siteName')]",
          "identity": {
            "type": "SystemAssigned, UserAssigned",
            "userAssignedIdentities": {
              "[resourceId('Microsoft.ManagedIdentity/userAssignedIdentities', 'app-id')]": {}
            }
          },
          "dependsOn": [
            "[resourceId('Microsoft.ManagedIdentity/userAssignedIdentities', 'app-id')]"
          ],
          "properties": {}
        },
        {
          "type": "Microsoft.ManagedIdentity/userAssignedIdentities",
          "apiVersion": "2022-09-01",
          "name": "app-id",
          "properties": {}
        }
      ],
      "outputs": {}
    }
    |}]

let%expect_test "relative resource ids" =
  let print id =
    print_endline (Arm_expression.name_to_string (Resource_id.relative id))
  in
  print (Resource_id.make ~type_name:"Microsoft.Web/sites" "myapp");
  print
    (Resource_id.child
       (Resource_id.of_name ~type_name:"Microsoft.DocumentDB/databaseAccounts"
          (Parameter (Parameter.string "account")))
       ~type_name:"Microsoft.DocumentDB/databaseAccounts/sqlDatabases"
       (Literal "shop"));
  [%expect
    {|
    Microsoft.Web/sites/myapp
    [concat('Microsoft.DocumentDB/databaseAccounts/', parameters('account'), '/sqlDatabases/shop')]
    |}]

let%expect_test "identities" =
  let print i =
    print_endline
      (Yojson.Safe.to_string
         (Identity.yojson_of_t ~resource_type:"Microsoft.Web/sites" i))
  in
  print None_;
  print System_assigned;
  print
    (User_assigned
       [
         Resource_id.make
           ~type_name:"Microsoft.ManagedIdentity/userAssignedIdentities" "a";
       ]);
  [%expect
    {|
    {"type":"None"}
    {"type":"SystemAssigned"}
    {"type":"UserAssigned","userAssignedIdentities":{"[resourceId('Microsoft.ManagedIdentity/userAssignedIdentities', 'a')]":{}}}
    |}]

let%expect_test "function helpers" =
  let open Arm_expression in
  List.iter
    (fun e -> print_endline (to_string e))
    [
      tenant_id;
      subscription_id;
      resource_group_id;
      resource_group_name;
      format "https://sts.windows.net/{0}/v2.0" [ tenant_id ];
      to_lower (unique_string [ resource_group_id; String "app" ]);
    ];
  print_endline
    (name_to_string
       Name.(
         to_lower
           (format "st{0}"
              [ unique_string [ subscription_id; resource_group_id ] ])));
  [%expect
    {|
    [tenant().tenantId]
    [subscription().subscriptionId]
    [resourceGroup().id]
    [resourceGroup().name]
    [format('https://sts.windows.net/{0}/v2.0', tenant().tenantId)]
    [toLower(uniqueString(resourceGroup().id, 'app'))]
    [toLower(format('st{0}', uniqueString(subscription().subscriptionId, resourceGroup().id)))]
    |}]

let%expect_test "function helpers in resource names" =
  let id =
    Resource_id.of_name ~type_name:"Microsoft.Storage/storageAccounts"
      Name.(format "st{0}" [ unique_string [ resource_group_id ] ])
  in
  print_endline (Arm_expression.to_string (Resource_id id));
  [%expect
    {| [resourceId('Microsoft.Storage/storageAccounts', format('st{0}', uniqueString(resourceGroup().id)))] |}]

let%expect_test "resource ids in other resource groups" =
  let rg = Parameter.string "hubRg" in
  let subnet =
    Resource_id.in_group ~resource_group:(Parameter rg)
      ~type_name:"Microsoft.Network/virtualNetworks/subnets"
      (Literal "vnet/default")
  in
  let other_sub =
    Resource_id.in_group ~subscription:(Literal "sub")
      ~resource_group:(Literal "rg") ~type_name:"Microsoft.Web/sites"
      (Literal "myapp")
  in
  let full =
    Resource_id.of_expression ~type_name:"Microsoft.Network/privateDnsZones"
      (Parameter (Parameter.string "zoneId"))
  in
  List.iter
    (fun id -> print_endline (Arm_expression.to_string (Resource_id id)))
    [ subnet; other_sub; full ];
  let same_name = Resource_id.make ~type_name:"Microsoft.Web/sites" "myapp" in
  Printf.printf "%b %b\n"
    (Resource_id.equal other_sub same_name)
    (Resource_id.is_external other_sub);
  print_endline
    (Deployment.to_string
       (Deployment.build
          [
            Deployment.add_resources
              [
                { minimal_resource with id = same_name };
                {
                  minimal_resource with
                  references = [ subnet; other_sub; full ];
                  depends_on = [];
                };
              ];
          ]));
  [%expect
    {|
    [resourceId(parameters('hubRg'), 'Microsoft.Network/virtualNetworks/subnets', 'vnet', 'default')]
    [resourceId('sub', 'rg', 'Microsoft.Web/sites', 'myapp')]
    [parameters('zoneId')]
    false true
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {},
      "resources": [
        {
          "type": "Microsoft.Web/sites",
          "apiVersion": "2022-09-01",
          "name": "myapp",
          "properties": {}
        },
        {
          "type": "Microsoft.Web/serverfarms",
          "apiVersion": "2022-09-01",
          "name": "myplan",
          "properties": {}
        }
      ],
      "outputs": {}
    }
    |}]

let%expect_test "children of full resource ids" =
  let vnet =
    Resource_id.of_expression ~type_name:"Microsoft.Network/virtualNetworks"
      (Parameter (Parameter.string "vnetId"))
  in
  let subnet =
    Resource_id.child vnet
      ~type_name:"Microsoft.Network/virtualNetworks/subnets" (Literal "pe")
  in
  print_endline (Arm_expression.to_string (Resource_id subnet));
  [%expect {| [concat(parameters('vnetId'), '/subnets/', 'pe')] |}]

let%expect_test "extension on an extension" =
  let site = Resource_id.make ~type_name:"Microsoft.Web/sites" "myapp" in
  let settings =
    Resource_id.extension ~scope:site
      ~type_name:"Microsoft.Insights/diagnosticSettings" (Literal "default")
  in
  let lock =
    Resource_id.extension ~scope:settings
      ~type_name:"Microsoft.Authorization/locks" (Literal "nodelete")
  in
  print_endline
    (Yojson.Safe.to_string
       (Arm_expression.yojson_of_t
          (Arm_expression.of_name (Resource_id.relative lock))));
  print_endline
    (Yojson.Safe.to_string
       (Arm_expression.yojson_of_t (Arm_expression.Resource_id lock)));
  [%expect
    {|
    "Microsoft.Web/sites/myapp/providers/Microsoft.Insights/diagnosticSettings/default/providers/Microsoft.Authorization/locks/nodelete"
    "[extensionResourceId(extensionResourceId(resourceId('Microsoft.Web/sites', 'myapp'), 'Microsoft.Insights/diagnosticSettings', 'default'), 'Microsoft.Authorization/locks', 'nodelete')]"
    |}]

let%expect_test "parameter and external resource id shorthands" =
  let subnet = Resource_id.subnet_param "subnetId" in
  let zone = Resource_id.private_dns_zone_param "dnsZoneId" in
  let custom =
    Resource_id.of_parameter ~type_name:"Microsoft.KeyVault/vaults" "vaultId"
  in
  print_endline (Resource_id.type_name subnet);
  print_endline (Arm_expression.to_string (Resource_id subnet));
  print_endline (Resource_id.type_name zone);
  print_endline (Arm_expression.to_string (Resource_id zone));
  print_endline (Resource_id.type_name custom);
  print_endline
    (Arm_expression.to_string (Arm_expression.string_param "clientId"));
  print_endline (Arm_expression.to_string (Arm_expression.bool_param "enable"));
  print_endline (Arm_expression.to_string (Arm_expression.int_param "count"));
  print_endline
    (Arm_expression.to_string (Arm_expression.secure_string_param "secret"));
  print_endline (Arm_expression.name_to_string (Name.param "siteName"));
  [%expect
    {|
    Microsoft.Network/virtualNetworks/subnets
    [parameters('subnetId')]
    Microsoft.Network/privateDnsZones
    [parameters('dnsZoneId')]
    Microsoft.KeyVault/vaults
    [parameters('clientId')]
    [parameters('enable')]
    [parameters('count')]
    [parameters('secret')]
    [parameters('siteName')]
    |}]
