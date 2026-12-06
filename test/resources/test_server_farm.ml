open Azf
open Azf_resources

let print_result = function
  | Ok farm ->
      print_endline (Arm_resource.to_string (Server_farm.to_arm_resource farm))
  | Error e -> print_endline (Error.to_string e)

let%expect_test "defaults" =
  print_result Server_farm.(build [ name "myplan" ]);
  [%expect
    {|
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
    }
    |}]

let%expect_test "linux premium with tags and dependency" =
  let other =
    Resource_id.make ~type_name:"Microsoft.Network/virtualNetworks" "vnet"
  in
  print_result
    Server_farm.(
      build
        [
          name "my-plan";
          sku P1v3;
          os Linux;
          capacity 3;
          location West_europe;
          add_tag "env" "prod";
          depends_on other;
        ]);
  [%expect
    {|
    {
      "type": "Microsoft.Web/serverfarms",
      "apiVersion": "2022-09-01",
      "name": "my-plan",
      "location": "westeurope",
      "tags": { "env": "prod" },
      "sku": {
        "name": "P1v3",
        "tier": "PremiumV3",
        "size": "P1v3",
        "family": "Pv3",
        "capacity": 3
      },
      "kind": "linux",
      "dependsOn": [
        "[resourceId('Microsoft.Network/virtualNetworks', 'vnet')]"
      ],
      "properties": { "reserved": true }
    }
    |}]

let%expect_test "validation" =
  [
    Server_farm.build [];
    Server_farm.(build [ name "" ]);
    Server_farm.(build [ name "a" ]);
    Server_farm.(build [ name (String.make 60 'a') ]);
    Server_farm.(build [ name (String.make 61 'a') ]);
    Server_farm.(build [ name "my_plan" ]);
    Server_farm.(build [ name "My-Plan-01" ]);
    Server_farm.(build [ name "myplan"; capacity 0 ]);
    Server_farm.(
      build [ name "myplan"; sku S1; capacity 3; zone_redundant true ]);
    Server_farm.(build [ name "myplan"; sku P1v3; zone_redundant true ]);
    Server_farm.(
      build [ name "myplan"; sku P1v3; capacity 2; zone_redundant true ]);
    Server_farm.(
      build [ name "myplan"; sku P1v3; capacity 3; zone_redundant true ]);
    Server_farm.(build [ name "myplan"; sku B1; zone_redundant false ]);
    Server_farm.(build [ name "myplan"; sku B1; per_site_scaling true ]);
    Server_farm.(build [ name "myplan"; sku B1; per_site_scaling false ]);
    Server_farm.(build [ name "myplan"; sku S1; per_site_scaling true ]);
    Server_farm.(build [ name "myplan"; sku S1; elastic_scale true ]);
    Server_farm.(
      build
        [ name "myplan"; sku P1v2; capacity 3; maximum_elastic_worker_count 2 ]);
    Server_farm.(
      build
        [
          name "myplan";
          sku P1v3;
          elastic_scale true;
          maximum_elastic_worker_count 31;
        ]);
    Server_farm.(
      build
        [
          name "myplan";
          sku P1v3;
          elastic_scale true;
          maximum_elastic_worker_count 30;
        ]);
    Server_farm.(build [ name "myplan"; target_worker_count (-1) ]);
  ]
  |> List.iter (function
    | Ok farm ->
        print_endline
          ("ok "
          ^ Arm_expression.name_to_string
              (Resource_id.name (Server_farm.resource_id farm)))
    | Error e -> print_endline (Error.to_string e));
  [%expect
    {|
    Server farm name is required
    Invalid server farm name "": must be 1-60 characters, letters, digits and hyphens only
    ok a
    ok aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
    Invalid server farm name "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa": must be 1-60 characters, letters, digits and hyphens only
    Invalid server farm name "my_plan": must be 1-60 characters, letters, digits and hyphens only
    ok My-Plan-01
    Invalid server farm capacity 0: must be at least 1
    Server farm SKU S1 does not support zone redundancy: use a Premium SKU
    Zone-redundant server farm capacity 1: must be at least 2
    ok myplan
    ok myplan
    ok myplan
    Server farm SKU B1 does not support per-site scaling: use a Standard or Premium SKU
    ok myplan
    ok myplan
    Server farm SKU S1 does not support elastic scale: use a Premium SKU
    Server farm maximum elastic worker count 2: must be at least the capacity 3
    Server farm maximum elastic worker count 31: automatic scaling allows at most 30
    ok myplan
    Invalid server farm target worker count -1: must be at least 0
    |}]

let%expect_test "scaling" =
  print_result
    Server_farm.(
      build
        [
          name "myplan";
          sku P1v3;
          os Linux;
          capacity 3;
          zone_redundant true;
          per_site_scaling false;
          elastic_scale true;
          maximum_elastic_worker_count 10;
          target_worker_count 0;
          target_worker_size Small;
        ]);
  [%expect
    {|
    {
      "type": "Microsoft.Web/serverfarms",
      "apiVersion": "2022-09-01",
      "name": "myplan",
      "location": "[resourceGroup().location]",
      "sku": {
        "name": "P1v3",
        "tier": "PremiumV3",
        "size": "P1v3",
        "family": "Pv3",
        "capacity": 3
      },
      "kind": "linux",
      "properties": {
        "reserved": true,
        "zoneRedundant": true,
        "perSiteScaling": false,
        "elasticScaleEnabled": true,
        "maximumElasticWorkerCount": 10,
        "targetWorkerCount": 0,
        "targetWorkerSizeId": 0
      }
    }
    |}]

let%expect_test "premium skus" =
  Server_farm.Sku.[ P0v3; P1mv3; P5mv3; P0v4; P2v4; P1mv4; P5mv4 ]
  |> List.iter (fun sku ->
      Printf.printf "%s %s %s %b\n"
        (Server_farm.Sku.to_string sku)
        (Server_farm.Sku.tier sku)
        (Server_farm.Sku.family sku)
        (Server_farm.Sku.is_premium sku));
  [%expect
    {|
    P0v3 Premium0V3 Pv3 true
    P1mv3 PremiumMV3 Pmv3 true
    P5mv3 PremiumMV3 Pmv3 true
    P0v4 Premium0V4 Pv4 true
    P2v4 PremiumV4 Pv4 true
    P1mv4 PremiumMV4 Pmv4 true
    P5mv4 PremiumMV4 Pmv4 true
    |}]
