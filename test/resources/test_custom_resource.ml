open Azf
open Azf_resources

let ( let* ) = Result.bind

let show_deployment r =
  match r with
  | Ok d -> print_endline (Deployment.to_string d)
  | Error e -> print_endline (Error.to_string e)

let%expect_test
    "top-level custom resource collects references, parameters and variables" =
  let prefix = Variable.make "prefix" (Arm_expression.String "app") in
  let deployment =
    let* logs = Log_analytics.(build [ name "my-logs" ]) in
    let* vault =
      Custom_resource.(
        build
          [
            type_name "Microsoft.KeyVault/vaults";
            api_version "2023-07-01";
            name_expr (Name.param "vaultName");
            sku (Sku.make ~tier:"Standard" "standard");
            add_tag "env" "prod";
            properties
              Arm_value.
                [
                  ("tenantId", Expr Arm_expression.tenant_id);
                  ("enabledForDeployment", Bool false);
                  ("softDeleteRetentionInDays", Int 90);
                  ("literalBracket", String "[not-an-expression]");
                  ("workspaceId", resource_id (Log_analytics.resource_id logs));
                  ( "accessPolicies",
                    List
                      [
                        Object
                          [
                            ( "objectId",
                              Expr (Arm_expression.string_param "adminObjectId")
                            );
                            ("tag", Expr (Arm_expression.Variable prefix));
                          ];
                      ] );
                ];
            add_property "enableRbacAuthorization" (Arm_value.Bool true);
          ])
    in
    Arm.(build [ location North_europe; add_resource logs; add_resource vault ])
  in
  show_deployment deployment;
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {
        "vaultName": { "type": "string" },
        "adminObjectId": { "type": "string" }
      },
      "variables": { "prefix": "app" },
      "resources": [
        {
          "type": "Microsoft.OperationalInsights/workspaces",
          "apiVersion": "2023-09-01",
          "name": "my-logs",
          "location": "northeurope",
          "properties": { "sku": { "name": "PerGB2018" }, "retentionInDays": 30 }
        },
        {
          "type": "Microsoft.KeyVault/vaults",
          "apiVersion": "2023-07-01",
          "name": "[parameters('vaultName')]",
          "location": "northeurope",
          "tags": { "env": "prod" },
          "sku": { "name": "standard", "tier": "Standard" },
          "dependsOn": [
            "[resourceId('Microsoft.OperationalInsights/workspaces', 'my-logs')]"
          ],
          "properties": {
            "tenantId": "[tenant().tenantId]",
            "enabledForDeployment": false,
            "softDeleteRetentionInDays": 90,
            "literalBracket": "[[not-an-expression]",
            "workspaceId": "[resourceId('Microsoft.OperationalInsights/workspaces', 'my-logs')]",
            "accessPolicies": [
              {
                "objectId": "[parameters('adminObjectId')]",
                "tag": "[variables('prefix')]"
              }
            ],
            "enableRbacAuthorization": true
          }
        }
      ],
      "outputs": {}
    }
    |}]

let%expect_test
    "child and extension custom resources omit location and track parent/scope"
    =
  let deployment =
    let* storage = Storage_account.(build [ name "mystorage123" ]) in
    let* container =
      Custom_resource.(
        build
          [
            parent storage;
            type_name
              "Microsoft.Storage/storageAccounts/blobServices/containers";
            api_version "2023-05-01";
            name "default/uploads";
            properties Arm_value.[ ("publicAccess", String "None") ];
          ])
    in
    let* lock =
      Custom_resource.(
        build
          [
            scope storage;
            type_name "Microsoft.Authorization/locks";
            api_version "2020-05-01";
            name "prevent-delete";
            properties Arm_value.[ ("level", String "CanNotDelete") ];
          ])
    in
    Arm.(
      build
        [
          location North_europe;
          add_resource storage;
          add_resource container;
          add_resource lock;
        ])
  in
  show_deployment deployment;
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {},
      "resources": [
        {
          "type": "Microsoft.Storage/storageAccounts",
          "apiVersion": "2023-01-01",
          "name": "mystorage123",
          "location": "northeurope",
          "sku": { "name": "Standard_LRS" },
          "kind": "StorageV2",
          "properties": {
            "accessTier": "Hot",
            "supportsHttpsTrafficOnly": true,
            "minimumTlsVersion": "TLS1_2"
          }
        },
        {
          "type": "Microsoft.Storage/storageAccounts/blobServices/containers",
          "apiVersion": "2023-05-01",
          "name": "mystorage123/default/uploads",
          "dependsOn": [
            "[resourceId('Microsoft.Storage/storageAccounts', 'mystorage123')]"
          ],
          "properties": { "publicAccess": "None" }
        },
        {
          "type": "Microsoft.Authorization/locks",
          "apiVersion": "2020-05-01",
          "name": "prevent-delete",
          "scope": "Microsoft.Storage/storageAccounts/mystorage123",
          "dependsOn": [
            "[resourceId('Microsoft.Storage/storageAccounts', 'mystorage123')]"
          ],
          "properties": { "level": "CanNotDelete" }
        }
      ],
      "outputs": {}
    }
    |}]

let%expect_test "parameterized location is declared on custom resource" =
  let loc_param = Parameter.string "deployLocation" in
  let deployment =
    let* res =
      Custom_resource.(
        build
          [
            type_name "Microsoft.KeyVault/vaults";
            api_version "2023-07-01";
            name "my-vault";
            location (Location.Parameter loc_param);
          ])
    in
    Arm.(build [ add_resource res ])
  in
  show_deployment deployment;
  [%expect
    {|
    {
      "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#",
      "contentVersion": "1.0.0.0",
      "parameters": { "deployLocation": { "type": "string" } },
      "resources": [
        {
          "type": "Microsoft.KeyVault/vaults",
          "apiVersion": "2023-07-01",
          "name": "my-vault",
          "location": "[parameters('deployLocation')]",
          "properties": {}
        }
      ],
      "outputs": {}
    }
    |}]

let%expect_test "custom resource validation errors" =
  let show r =
    match r with
    | Ok _ -> print_endline "ok"
    | Error e -> print_endline (Error.to_string e)
  in
  let id = Resource_id.make ~type_name:"Microsoft.Web/sites" "app" in
  let ext = Resource_id.subnet_param "subnetId" in
  show Custom_resource.(build []);
  show Custom_resource.(build [ type_name "Microsoft.Web/sites" ]);
  show
    Custom_resource.(
      build [ type_name "Microsoft.Web/sites"; api_version "2022-09-01" ]);
  show
    Custom_resource.(
      build
        [
          type_name "Microsoft.Web/sites/config";
          api_version "2022-09-01";
          name "web";
          parent_id id;
          scope_id id;
        ]);
  show
    Custom_resource.(
      build
        [
          type_name "Microsoft.Network/virtualNetworks/subnets";
          api_version "2023-11-01";
          name "s1";
          parent_id ext;
        ]);
  show
    Custom_resource.(
      build
        [
          type_name "Microsoft.Authorization/locks";
          api_version "2020-05-01";
          name "lock";
          scope_id ext;
        ]);
  [%expect
    {|
    Custom resource type name is required
    Custom resource API version is required
    Custom resource name is required
    Custom resource can't set both parent and scope
    Custom resource parent must be in the deployment's resource group
    Custom resource scope must be in the deployment's resource group
    |}]
