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
  let cosmos_id = Cosmos_db.resource_id cosmos in
  let insights_id = App_insights.resource_id insights in
  let site_id = Web_app.resource_id site in
  let workspace = Arm_expression.Resource_id (Log_analytics.resource_id logs) in
  (* These three legacy/less-common child types have no dedicated builders. *)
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
  let diagnostics =
    child ~parent:site_id
      ~type_name:"Microsoft.Web/sites/providers/diagnosticSettings"
      ~name:"microsoft.insights/sample-diagnostics"
      ~api_version:"2021-05-01-preview" ~expressions:[ workspace ]
      (`Assoc
         [
           ("workspaceId", Arm_expression.yojson_of_t workspace);
           ( "logs",
             `List
               [
                 `Assoc
                   [
                     ("category", `String "AppServiceHTTPLogs");
                     ("enabled", `Bool true);
                   ];
               ] );
           ( "metrics",
             `List
               [
                 `Assoc
                   [
                     ("category", `String "AllMetrics"); ("enabled", `Bool true);
                   ];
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
        add_arm_resource diagnostics;
        add_resource endpoint;
      ])

let member key json = Yojson.Safe.Util.member key json
let as_list json = Yojson.Safe.Util.to_list json
let as_string json = Yojson.Safe.Util.to_string json

let find_resource resources type_name =
  List.find
    (fun resource -> member "type" resource = `String type_name)
    resources

let%expect_test
    "representative landing zone emits every reference resource type" =
  let deployment = Result.get_ok template in
  let json = Yojson.Safe.from_string (Deployment.to_string deployment) in
  let resources = as_list (member "resources" json) in
  let types =
    List.map (fun r -> as_string (member "type" r)) resources
    |> List.sort_uniq String.compare
  in
  List.iter print_endline types;
  [%expect
    {|
    Microsoft.DocumentDB/databaseAccounts
    Microsoft.DocumentDB/databaseAccounts/sqlRoleDefinitions
    Microsoft.Insights/components
    Microsoft.Insights/components/ProactiveDetectionConfigs
    Microsoft.Network/privateEndpoints
    Microsoft.Network/privateEndpoints/privateDnsZoneGroups
    Microsoft.OperationalInsights/workspaces
    Microsoft.Web/serverfarms
    Microsoft.Web/sites
    Microsoft.Web/sites/basicPublishingCredentialsPolicies
    Microsoft.Web/sites/config
    Microsoft.Web/sites/hostNameBindings
    Microsoft.Web/sites/providers/diagnosticSettings
    |}];
  let check_dependency type_name dependency =
    let resource = find_resource resources type_name in
    let dependencies = as_list (member "dependsOn" resource) in
    assert (List.mem (`String dependency) dependencies)
  in
  check_dependency "Microsoft.DocumentDB/databaseAccounts/sqlRoleDefinitions"
    "[resourceId('Microsoft.DocumentDB/databaseAccounts', 'sample-cosmos')]";
  check_dependency "Microsoft.Insights/components/ProactiveDetectionConfigs"
    "[resourceId('Microsoft.Insights/components', 'sample-insights')]";
  check_dependency "Microsoft.Web/sites/providers/diagnosticSettings"
    "[resourceId('Microsoft.OperationalInsights/workspaces', \
     'sample-workspace')]";
  check_dependency "Microsoft.Network/privateEndpoints/privateDnsZoneGroups"
    "[resourceId('Microsoft.Network/privateEndpoints', 'sample-endpoint')]";
  assert (
    member "type" (member "AUTH_SECRET" (member "parameters" json))
    = `String "securestring");
  assert (member "endpointSubnetId" (member "parameters" json) <> `Null);
  assert (member "privateDnsZoneId" (member "parameters" json) <> `Null);
  assert (
    List.length
      (List.filter
         (fun r ->
           member "type" r
           = `String "Microsoft.Web/sites/basicPublishingCredentialsPolicies")
         resources)
    = 2)
