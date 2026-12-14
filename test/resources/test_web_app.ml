open Azf
open Azf_resources

let plan ?(os = Server_farm.Os.Windows) ?(sku = Server_farm.Sku.F1) () =
  Server_farm.build
    [ Server_farm.name "myplan"; Server_farm.os os; Server_farm.sku sku ]
  |> Result.get_ok

let print_result = function
  | Ok app ->
      List.iter
        (fun r -> print_endline (Arm_resource.to_string r))
        (Web_app.to_arm_resources app)
  | Error e -> print_endline (Error.to_string e)

let%expect_test "defaults depend on the service plan" =
  print_result Web_app.(build [ name "myapp"; service_plan (plan ()) ]);
  [%expect
    {|
    {
      "type": "Microsoft.Web/sites",
      "apiVersion": "2022-09-01",
      "name": "myapp",
      "location": "[resourceGroup().location]",
      "kind": "app",
      "properties": {
        "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', 'myplan')]",
        "httpsOnly": true,
        "siteConfig": { "alwaysOn": false, "minTlsVersion": "1.2" }
      }
    }
    |}]

let%expect_test "linux app with settings" =
  let storage = Storage_account.(build [ name "mystorage" ]) |> Result.get_ok in
  print_result
    Web_app.(
      build
        [
          name "myapp";
          service_plan (plan ~os:Linux ());
          always_on true;
          https_only false;
          add_setting "ENV" (String "dev");
          add_setting "STORAGE" (Storage_account.connection_string storage);
          add_setting "ENV" (String "prod");
          add_tag "team" "core";
          depends_on (Storage_account.resource_id storage);
          depends_on (Server_farm.resource_id (plan ()));
        ]);
  [%expect
    {|
    {
      "type": "Microsoft.Web/sites",
      "apiVersion": "2022-09-01",
      "name": "myapp",
      "location": "[resourceGroup().location]",
      "tags": { "team": "core" },
      "kind": "app,linux",
      "dependsOn": [
        "[resourceId('Microsoft.Storage/storageAccounts', 'mystorage')]",
        "[resourceId('Microsoft.Web/serverfarms', 'myplan')]"
      ],
      "properties": {
        "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', 'myplan')]",
        "httpsOnly": false,
        "siteConfig": {
          "alwaysOn": true,
          "minTlsVersion": "1.2",
          "appSettings": [
            {
              "name": "STORAGE",
              "value": "[concat('DefaultEndpointsProtocol=https;AccountName=', 'mystorage', ';AccountKey=', listKeys(resourceId('Microsoft.Storage/storageAccounts', 'mystorage'), '2023-01-01').keys[0].value, ';EndpointSuffix=', environment().suffixes.storage)]"
            },
            { "name": "ENV", "value": "prod" }
          ]
        }
      }
    }
    |}]

let%expect_test "validation" =
  [
    Web_app.build [ Web_app.service_plan (plan ()) ];
    Web_app.(build [ name "a"; service_plan (plan ()) ]);
    Web_app.(build [ name "-myapp"; service_plan (plan ()) ]);
    Web_app.(build [ name "myapp-"; service_plan (plan ()) ]);
    Web_app.(build [ name "my.app"; service_plan (plan ()) ]);
    Web_app.(build [ name (String.make 61 'a'); service_plan (plan ()) ]);
    Web_app.(build [ name "myapp" ]);
    Web_app.(build [ name "My-App-01"; service_plan (plan ()) ]);
  ]
  |> List.iter (function
    | Ok app ->
        print_endline
          ("ok "
          ^ Arm_expression.name_to_string
              (Resource_id.name (Web_app.resource_id app)))
    | Error e -> print_endline (Error.to_string e));
  [%expect
    {|
    Web app name is required
    Invalid web app name "a": must be 2-60 characters, letters, digits and hyphens only, not starting or ending with a hyphen
    Invalid web app name "-myapp": must be 2-60 characters, letters, digits and hyphens only, not starting or ending with a hyphen
    Invalid web app name "myapp-": must be 2-60 characters, letters, digits and hyphens only, not starting or ending with a hyphen
    Invalid web app name "my.app": must be 2-60 characters, letters, digits and hyphens only, not starting or ending with a hyphen
    Invalid web app name "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa": must be 2-60 characters, letters, digits and hyphens only, not starting or ending with a hyphen
    Web app service plan is required
    ok My-App-01
    |}]

let%expect_test "default host name" =
  Web_app.(build [ name "myapp"; service_plan (plan ()) ])
  |> Result.get_ok |> Web_app.default_host_name |> Arm_expression.to_string
  |> print_endline;
  [%expect
    {| [reference(resourceId('Microsoft.Web/sites', 'myapp')).defaultHostName] |}]

let%expect_test "deployment infers dependsOn within the deployment" =
  let storage = Storage_account.(build [ name "mystorage" ]) |> Result.get_ok in
  let deployed_plan = plan () in
  let external_plan =
    Server_farm.(build [ name "sharedplan" ]) |> Result.get_ok
  in
  let app plan settings =
    Web_app.build (Web_app.name "myapp" :: Web_app.service_plan plan :: settings)
    |> Result.get_ok |> Web_app.to_arm_resources |> List.hd
  in
  let deps resources =
    Deployment.(build [ add_resources resources ])
    |> Deployment.to_string |> print_endline
  in
  deps
    [
      app deployed_plan
        Web_app.
          [
            add_setting "A" (Storage_account.connection_string storage);
            add_setting "B" (Storage_account.connection_string storage);
            depends_on (Server_farm.resource_id deployed_plan);
          ];
      Server_farm.to_arm_resource deployed_plan;
      Storage_account.to_arm_resource storage;
    ];
  deps [ app external_plan [] ];
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {},
      "resources": [
        {
          "type": "Microsoft.Web/sites",
          "apiVersion": "2022-09-01",
          "name": "myapp",
          "location": "[resourceGroup().location]",
          "kind": "app",
          "dependsOn": [
            "[resourceId('Microsoft.Web/serverfarms', 'myplan')]",
            "[resourceId('Microsoft.Storage/storageAccounts', 'mystorage')]"
          ],
          "properties": {
            "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', 'myplan')]",
            "httpsOnly": true,
            "siteConfig": {
              "alwaysOn": false,
              "minTlsVersion": "1.2",
              "appSettings": [
                {
                  "name": "A",
                  "value": "[concat('DefaultEndpointsProtocol=https;AccountName=', 'mystorage', ';AccountKey=', listKeys(resourceId('Microsoft.Storage/storageAccounts', 'mystorage'), '2023-01-01').keys[0].value, ';EndpointSuffix=', environment().suffixes.storage)]"
                },
                {
                  "name": "B",
                  "value": "[concat('DefaultEndpointsProtocol=https;AccountName=', 'mystorage', ';AccountKey=', listKeys(resourceId('Microsoft.Storage/storageAccounts', 'mystorage'), '2023-01-01').keys[0].value, ';EndpointSuffix=', environment().suffixes.storage)]"
                }
              ]
            }
          }
        },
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
          "type": "Microsoft.Storage/storageAccounts",
          "apiVersion": "2023-01-01",
          "name": "mystorage",
          "location": "[resourceGroup().location]",
          "sku": { "name": "Standard_LRS" },
          "kind": "StorageV2",
          "properties": {
            "accessTier": "Hot",
            "supportsHttpsTrafficOnly": true,
            "minimumTlsVersion": "TLS1_2"
          }
        }
      ],
      "outputs": {}
    }
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {},
      "resources": [
        {
          "type": "Microsoft.Web/sites",
          "apiVersion": "2022-09-01",
          "name": "myapp",
          "location": "[resourceGroup().location]",
          "kind": "app",
          "properties": {
            "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', 'sharedplan')]",
            "httpsOnly": true,
            "siteConfig": { "alwaysOn": false, "minTlsVersion": "1.2" }
          }
        }
      ],
      "outputs": {}
    }
    |}]

let%expect_test "runtime" =
  let build os set_runtime =
    print_result
      Web_app.(build [ name "myapp"; service_plan (plan ~os ()); set_runtime ])
  in
  build Linux (Web_app.runtime (Dotnet "8.0"));
  build Windows (Web_app.runtime (Java "17"));
  build Windows (Web_app.runtime (Python "3.12"));
  [%expect
    {|
    {
      "type": "Microsoft.Web/sites",
      "apiVersion": "2022-09-01",
      "name": "myapp",
      "location": "[resourceGroup().location]",
      "kind": "app,linux",
      "properties": {
        "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', 'myplan')]",
        "httpsOnly": true,
        "siteConfig": {
          "alwaysOn": false,
          "linuxFxVersion": "DOTNETCORE|8.0",
          "minTlsVersion": "1.2"
        }
      }
    }
    {
      "type": "Microsoft.Web/sites",
      "apiVersion": "2022-09-01",
      "name": "myapp",
      "location": "[resourceGroup().location]",
      "kind": "app",
      "properties": {
        "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', 'myplan')]",
        "httpsOnly": true,
        "siteConfig": {
          "alwaysOn": false,
          "javaVersion": "17",
          "javaContainer": "JAVA",
          "javaContainerVersion": "SE",
          "minTlsVersion": "1.2"
        }
      }
    }
    Python 3.12 requires a Linux service plan
    |}]

let%expect_test "secret settings and parameters become template parameters" =
  let region = Parameter.string ~default:"westeurope" "location" in
  let app =
    Web_app.(
      build
        [
          name "myapp";
          service_plan (plan ());
          location (Parameter region);
          add_secret_setting "DB_PASSWORD";
          add_setting "REGION" (Parameter region);
        ])
    |> Result.get_ok
  in
  Deployment.(build [ add_resources (Web_app.to_arm_resources app) ])
  |> Deployment.to_string |> print_endline;
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {
        "location": { "type": "string", "defaultValue": "westeurope" },
        "DB_PASSWORD": { "type": "securestring" }
      },
      "resources": [
        {
          "type": "Microsoft.Web/sites",
          "apiVersion": "2022-09-01",
          "name": "myapp",
          "location": "[parameters('location')]",
          "kind": "app",
          "properties": {
            "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', 'myplan')]",
            "httpsOnly": true,
            "siteConfig": {
              "alwaysOn": false,
              "minTlsVersion": "1.2",
              "appSettings": [
                { "name": "DB_PASSWORD", "value": "[parameters('DB_PASSWORD')]" },
                { "name": "REGION", "value": "[parameters('location')]" }
              ]
            }
          }
        }
      ],
      "outputs": {}
    }
    |}]

let%expect_test "expression names skip validation and keep dependencies" =
  let plan_name = Parameter.string "planName" in
  let site_name = Parameter.string "siteName" in
  let result =
    let ( let* ) = Result.bind in
    let* plan = Server_farm.(build [ name_of (Parameter plan_name) ]) in
    let* app =
      Web_app.(
        build
          [
            name_of (Concat [ Parameter site_name; Literal "-web" ]);
            service_plan plan;
          ])
    in
    Arm.(build [ add_resource plan; add_resource app ])
  in
  print_endline (Deployment.to_string (Result.get_ok result));
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {
        "planName": { "type": "string" },
        "siteName": { "type": "string" }
      },
      "resources": [
        {
          "type": "Microsoft.Web/serverfarms",
          "apiVersion": "2022-09-01",
          "name": "[parameters('planName')]",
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
          "name": "[concat(parameters('siteName'), '-web')]",
          "location": "[resourceGroup().location]",
          "kind": "app",
          "dependsOn": [
            "[resourceId('Microsoft.Web/serverfarms', parameters('planName'))]"
          ],
          "properties": {
            "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', parameters('planName'))]",
            "httpsOnly": true,
            "siteConfig": { "alwaysOn": false, "minTlsVersion": "1.2" }
          }
        }
      ],
      "outputs": {}
    }
    |}]

let%expect_test "literal names are still validated" =
  (match Web_app.(build [ name_of (Literal "-bad-") ]) with
  | Ok _ -> print_endline "ok"
  | Error e -> print_endline (Error.to_string e));
  [%expect
    {| Invalid web app name "-bad-": must be 2-60 characters, letters, digits and hyphens only, not starting or ending with a hyphen |}]

let%expect_test "variables in names and settings are declared" =
  let env = Parameter.string "env" in
  let base : Name.variable =
    { name = "base"; value = Concat [ Literal "shop-"; Parameter env ] }
  in
  let result =
    let ( let* ) = Result.bind in
    let* plan =
      Server_farm.(
        build [ name_of (Concat [ Variable base; Literal "-plan" ]) ])
    in
    let* app =
      Web_app.(
        build
          [
            name_of (Variable base);
            service_plan plan;
            add_setting "BASE" (Variable (Variable.of_name base));
          ])
    in
    Arm.(build [ add_resource plan; add_resource app ])
  in
  print_endline (Deployment.to_string (Result.get_ok result));
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": { "env": { "type": "string" } },
      "variables": { "base": "[concat('shop-', parameters('env'))]" },
      "resources": [
        {
          "type": "Microsoft.Web/serverfarms",
          "apiVersion": "2022-09-01",
          "name": "[concat(variables('base'), '-plan')]",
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
          "name": "[variables('base')]",
          "location": "[resourceGroup().location]",
          "kind": "app",
          "dependsOn": [
            "[resourceId('Microsoft.Web/serverfarms', concat(variables('base'), '-plan'))]"
          ],
          "properties": {
            "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', concat(variables('base'), '-plan'))]",
            "httpsOnly": true,
            "siteConfig": {
              "alwaysOn": false,
              "minTlsVersion": "1.2",
              "appSettings": [
                { "name": "BASE", "value": "[variables('base')]" }
              ]
            }
          }
        }
      ],
      "outputs": {}
    }
    |}]

let%expect_test "container app with vnet integration" =
  let subnet =
    Resource_id.child
      (Resource_id.in_group ~resource_group:(Literal "hub")
         ~type_name:"Microsoft.Network/virtualNetworks" (Literal "hub-vnet"))
      ~type_name:"Microsoft.Network/virtualNetworks/subnets" (Literal "apps")
  in
  print_result
    Web_app.(
      build
        [
          name "myapp";
          service_plan (plan ~os:Linux ~sku:P1v3 ());
          runtime (Docker { image = "myacr.azurecr.io/api"; tag = "1.2.3" });
          docker_registry "https://myacr.azurecr.io";
          acr_use_managed_identity true;
          identity System_assigned;
          vnet_integration subnet;
          vnet_route_all true;
          vnet_image_pull true;
          vnet_content_share false;
          public_network_access Disabled;
        ]);
  [%expect
    {|
    {
      "type": "Microsoft.Web/sites",
      "apiVersion": "2022-09-01",
      "name": "myapp",
      "location": "[resourceGroup().location]",
      "kind": "app,linux,container",
      "identity": { "type": "SystemAssigned" },
      "properties": {
        "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', 'myplan')]",
        "httpsOnly": true,
        "publicNetworkAccess": "Disabled",
        "virtualNetworkSubnetId": "[resourceId('hub', 'Microsoft.Network/virtualNetworks/subnets', 'hub-vnet', 'apps')]",
        "vnetImagePullEnabled": true,
        "vnetContentShareEnabled": false,
        "siteConfig": {
          "alwaysOn": false,
          "linuxFxVersion": "DOCKER|myacr.azurecr.io/api:1.2.3",
          "minTlsVersion": "1.2",
          "acrUseManagedIdentityCreds": true,
          "vnetRouteAllEnabled": true,
          "appSettings": [
            {
              "name": "DOCKER_REGISTRY_SERVER_URL",
              "value": "https://myacr.azurecr.io"
            }
          ]
        }
      }
    }
    |}]

let%expect_test "docker registry credentials" =
  print_result
    Web_app.(
      build
        [
          name "myapp";
          service_plan (plan ~os:Linux ());
          runtime (Docker { image = "nginx"; tag = "latest" });
          docker_registry ~username:(String "user")
            ~password:(Parameter (Parameter.secure_string "registryPassword"))
            "https://index.docker.io";
        ]);
  [%expect
    {|
    {
      "type": "Microsoft.Web/sites",
      "apiVersion": "2022-09-01",
      "name": "myapp",
      "location": "[resourceGroup().location]",
      "kind": "app,linux,container",
      "properties": {
        "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', 'myplan')]",
        "httpsOnly": true,
        "siteConfig": {
          "alwaysOn": false,
          "linuxFxVersion": "DOCKER|nginx:latest",
          "minTlsVersion": "1.2",
          "appSettings": [
            {
              "name": "DOCKER_REGISTRY_SERVER_URL",
              "value": "https://index.docker.io"
            },
            { "name": "DOCKER_REGISTRY_SERVER_USERNAME", "value": "user" },
            {
              "name": "DOCKER_REGISTRY_SERVER_PASSWORD",
              "value": "[parameters('registryPassword')]"
            }
          ]
        }
      }
    }
    |}]

let%expect_test "docker requires a linux plan" =
  print_result
    Web_app.(
      build
        [
          name "myapp";
          service_plan (plan ());
          runtime (Docker { image = "nginx"; tag = "latest" });
        ]);
  [%expect {| Docker image nginx:latest requires a Linux service plan |}]

let%expect_test "vnet integration requires a basic plan" =
  print_result
    Web_app.(
      build
        [
          name "myapp";
          service_plan (plan ());
          vnet_integration
            (Resource_id.make
               ~type_name:"Microsoft.Network/virtualNetworks/subnets"
               "vnet/apps");
        ]);
  [%expect
    {| VNet integration requires a Basic or higher service plan, not F1 |}]

let%expect_test "site config" =
  let uai =
    Resource_id.make
      ~type_name:"Microsoft.ManagedIdentity/userAssignedIdentities" "app-id"
  in
  let subnet =
    Resource_id.in_group ~resource_group:(Literal "hub")
      ~type_name:"Microsoft.Network/virtualNetworks/subnets"
      (Literal "hub-vnet/agents")
  in
  print_result
    Web_app.(
      build
        [
          name "myapp";
          service_plan (plan ~os:Linux ());
          cors ~support_credentials:true [ "https://portal.azure.com" ];
          ftps_state Disabled;
          min_tls_version Tls_1_3;
          http20_enabled true;
          health_check_path "/health";
          client_affinity false;
          client_cert_mode Optional_interactive_user;
          add_ip_restriction
            {
              name = "front-door";
              priority = 100;
              action = Allow;
              source = Service_tag "AzureFrontDoor.Backend";
            };
          add_ip_restriction
            {
              name = "office";
              priority = 200;
              action = Allow;
              source = Ip_address "203.0.113.0/24";
            };
          add_scm_ip_restriction
            {
              name = "agents";
              priority = 100;
              action = Allow;
              source = Subnet subnet;
            };
          add_virtual_application
            {
              virtual_path = "/";
              physical_path = "site\\wwwroot";
              preload = true;
            };
          identity (User_assigned [ uai ]);
          key_vault_reference_identity uai;
        ]);
  [%expect
    {|
    {
      "type": "Microsoft.Web/sites",
      "apiVersion": "2022-09-01",
      "name": "myapp",
      "location": "[resourceGroup().location]",
      "kind": "app,linux",
      "identity": {
        "type": "UserAssigned",
        "userAssignedIdentities": {
          "[resourceId('Microsoft.ManagedIdentity/userAssignedIdentities', 'app-id')]": {}
        }
      },
      "properties": {
        "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', 'myplan')]",
        "httpsOnly": true,
        "clientAffinityEnabled": false,
        "clientCertEnabled": true,
        "clientCertMode": "OptionalInteractiveUser",
        "keyVaultReferenceIdentity": "[resourceId('Microsoft.ManagedIdentity/userAssignedIdentities', 'app-id')]",
        "siteConfig": {
          "alwaysOn": false,
          "minTlsVersion": "1.3",
          "ftpsState": "Disabled",
          "http20Enabled": true,
          "healthCheckPath": "/health",
          "cors": {
            "allowedOrigins": [ "https://portal.azure.com" ],
            "supportCredentials": true
          },
          "ipSecurityRestrictions": [
            {
              "ipAddress": "AzureFrontDoor.Backend",
              "tag": "ServiceTag",
              "action": "Allow",
              "priority": 100,
              "name": "front-door"
            },
            {
              "ipAddress": "203.0.113.0/24",
              "action": "Allow",
              "priority": 200,
              "name": "office"
            }
          ],
          "scmIpSecurityRestrictions": [
            {
              "vnetSubnetResourceId": "[resourceId('hub', 'Microsoft.Network/virtualNetworks/subnets', 'hub-vnet', 'agents')]",
              "action": "Allow",
              "priority": 100,
              "name": "agents"
            }
          ],
          "virtualApplications": [
            {
              "virtualPath": "/",
              "physicalPath": "site\\wwwroot",
              "preloadEnabled": true
            }
          ]
        }
      }
    }
    |}]

let%expect_test "virtual applications without root rejected" =
  print_result
    Web_app.(
      build
        [
          name "myapp";
          service_plan (plan ());
          add_virtual_application
            {
              virtual_path = "/api";
              physical_path = "site\\api";
              preload = false;
            };
        ]);
  [%expect {| Virtual applications must include the root path "/" |}]

let%expect_test "child resources" =
  let enable_auth = Parameter.bool "enableAuthentication" in
  print_result
    Web_app.(
      build
        [
          name "myapp";
          service_plan (plan ~sku:B1 ());
          condition (Parameter (Parameter.bool "deployApp"));
          add_secret_setting "MICROSOFT_PROVIDER_AUTHENTICATION_SECRET";
          auth
            (Auth.azure_ad
               ~client_secret_setting_name:
                 "MICROSOFT_PROVIDER_AUTHENTICATION_SECRET"
               ~allowed_audiences:[ String "api://myapp" ]
               ~unauthenticated_action:Return_401
               (Parameter (Parameter.string "clientId")));
          auth_condition (Parameter enable_auth);
          basic_publishing_credentials ~ftp:false ~scm:false;
          add_custom_domain "www.example.com";
          add_custom_domain ~ssl:(Sni (String "ABC123")) "api.example.com";
        ]);
  [%expect
    {|
    {
      "condition": "[parameters('deployApp')]",
      "type": "Microsoft.Web/sites",
      "apiVersion": "2022-09-01",
      "name": "myapp",
      "location": "[resourceGroup().location]",
      "kind": "app",
      "properties": {
        "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', 'myplan')]",
        "httpsOnly": true,
        "siteConfig": {
          "alwaysOn": false,
          "minTlsVersion": "1.2",
          "appSettings": [
            {
              "name": "MICROSOFT_PROVIDER_AUTHENTICATION_SECRET",
              "value": "[parameters('MICROSOFT_PROVIDER_AUTHENTICATION_SECRET')]"
            }
          ]
        }
      }
    }
    {
      "condition": "[and(parameters('deployApp'), parameters('enableAuthentication'))]",
      "type": "Microsoft.Web/sites/config",
      "apiVersion": "2022-09-01",
      "name": "myapp/authsettingsV2",
      "properties": {
        "platform": { "enabled": true },
        "globalValidation": {
          "requireAuthentication": true,
          "unauthenticatedClientAction": "Return401"
        },
        "identityProviders": {
          "azureActiveDirectory": {
            "enabled": true,
            "registration": {
              "openIdIssuer": "[concat('https://sts.windows.net/', tenant().tenantId, '/v2.0')]",
              "clientId": "[parameters('clientId')]",
              "clientSecretSettingName": "MICROSOFT_PROVIDER_AUTHENTICATION_SECRET"
            },
            "validation": { "allowedAudiences": [ "api://myapp" ] }
          }
        },
        "login": { "tokenStore": { "enabled": true } },
        "httpSettings": { "requireHttps": true }
      }
    }
    {
      "condition": "[parameters('deployApp')]",
      "type": "Microsoft.Web/sites/basicPublishingCredentialsPolicies",
      "apiVersion": "2022-09-01",
      "name": "myapp/ftp",
      "properties": { "allow": false }
    }
    {
      "condition": "[parameters('deployApp')]",
      "type": "Microsoft.Web/sites/basicPublishingCredentialsPolicies",
      "apiVersion": "2022-09-01",
      "name": "myapp/scm",
      "properties": { "allow": false }
    }
    {
      "condition": "[parameters('deployApp')]",
      "type": "Microsoft.Web/sites/hostNameBindings",
      "apiVersion": "2022-09-01",
      "name": "myapp/www.example.com",
      "properties": { "hostNameType": "Verified", "sslState": "Disabled" }
    }
    {
      "condition": "[parameters('deployApp')]",
      "type": "Microsoft.Web/sites/hostNameBindings",
      "apiVersion": "2022-09-01",
      "name": "myapp/api.example.com",
      "dependsOn": [
        "[resourceId('Microsoft.Web/sites/hostNameBindings', 'myapp', 'www.example.com')]"
      ],
      "properties": {
        "hostNameType": "Verified",
        "sslState": "SniEnabled",
        "thumbprint": "ABC123"
      }
    }
    |}]

let%expect_test "auth secret setting must be an app setting" =
  print_result
    Web_app.(
      build
        [
          name "myapp";
          service_plan (plan ());
          auth
            (Auth.azure_ad ~client_secret_setting_name:"MISSING"
               (String "client"));
        ]);
  [%expect
    {| Auth client secret setting "MISSING" is not one of the app settings |}]

let%expect_test "custom domains are validated" =
  let try_domains ?(sku = Server_farm.Sku.B1) ?ssl domains =
    match
      Web_app.(
        build
          (name "myapp"
          :: service_plan (plan ~sku ())
          :: List.map (fun d -> add_custom_domain ?ssl d) domains))
    with
    | Ok _ -> print_endline ("ok: " ^ String.concat ", " domains)
    | Error e -> print_endline (Error.to_string e)
  in
  try_domains [ "www.example.com"; "api.example.com" ];
  try_domains ~ssl:(Sni (String "ABC")) [ "*.my-app.example.co.uk" ];
  try_domains ~sku:D1 [ "example.com" ];
  try_domains [ "localhost" ];
  try_domains [ "https://www.example.com/" ];
  try_domains [ "www..example.com" ];
  try_domains [ "-www.example.com" ];
  try_domains [ "www.example.com"; "WWW.example.com" ];
  try_domains ~sku:F1 [ "www.example.com" ];
  try_domains ~sku:D1 ~ssl:(Sni (String "ABC")) [ "www.example.com" ];
  [%expect
    {|
    ok: www.example.com, api.example.com
    ok: *.my-app.example.co.uk
    ok: example.com
    Invalid custom domain "localhost": must be a host name
    Invalid custom domain "https://www.example.com/": must be a host name
    Invalid custom domain "www..example.com": must be a host name
    Invalid custom domain "-www.example.com": must be a host name
    Custom domain "WWW.example.com" is added more than once
    Custom domains require a Shared or higher service plan, not F1
    SNI SSL bindings require a Basic or higher service plan, not D1
    |}]

let%expect_test "auth ~condition and Auth.azure_ad ~secret_setting" =
  let app =
    Web_app.(
      build
        [
          name "myapp";
          service_plan (plan ~sku:B1 ());
          auth
            ~condition:(Arm_expression.bool_param "enableAuth")
            (Auth.azure_ad ~secret_setting:"AUTH_SECRET"
               (Arm_expression.string_param "clientId"));
        ])
  in
  print_result app;
  [%expect
    {|
    {
      "type": "Microsoft.Web/sites",
      "apiVersion": "2022-09-01",
      "name": "myapp",
      "location": "[resourceGroup().location]",
      "kind": "app",
      "properties": {
        "serverFarmId": "[resourceId('Microsoft.Web/serverfarms', 'myplan')]",
        "httpsOnly": true,
        "siteConfig": {
          "alwaysOn": false,
          "minTlsVersion": "1.2",
          "appSettings": [
            { "name": "AUTH_SECRET", "value": "[parameters('AUTH_SECRET')]" }
          ]
        }
      }
    }
    {
      "condition": "[parameters('enableAuth')]",
      "type": "Microsoft.Web/sites/config",
      "apiVersion": "2022-09-01",
      "name": "myapp/authsettingsV2",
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
              "clientId": "[parameters('clientId')]",
              "clientSecretSettingName": "AUTH_SECRET"
            },
            "validation": {}
          }
        },
        "login": { "tokenStore": { "enabled": true } },
        "httpSettings": { "requireHttps": true }
      }
    }
    |}]
