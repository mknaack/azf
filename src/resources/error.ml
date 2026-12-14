module Storage_account = struct
  type t = Missing_name | Invalid_name of string

  let to_string = function
    | Missing_name -> "Storage account name is required"
    | Invalid_name name ->
        Printf.sprintf
          "Invalid storage account name %S: must be 3-24 characters, lowercase \
           letters and digits only"
          name
end

module Server_farm = struct
  type t =
    | Missing_name
    | Invalid_name of string
    | Invalid_capacity of int
    | Zone_redundancy_unsupported of string
    | Zone_redundancy_capacity of int
    | Per_site_scaling_unsupported of string
    | Elastic_scale_unsupported of string
    | Invalid_maximum_elastic_worker_count of { maximum : int; capacity : int }
    | Maximum_elastic_worker_count_too_high of int
    | Invalid_target_worker_count of int

  let to_string = function
    | Missing_name -> "Server farm name is required"
    | Invalid_name name ->
        Printf.sprintf
          "Invalid server farm name %S: must be 1-60 characters, letters, \
           digits and hyphens only"
          name
    | Invalid_capacity n ->
        Printf.sprintf "Invalid server farm capacity %d: must be at least 1" n
    | Zone_redundancy_unsupported sku ->
        Printf.sprintf
          "Server farm SKU %s does not support zone redundancy: use a Premium \
           SKU"
          sku
    | Zone_redundancy_capacity n ->
        Printf.sprintf
          "Zone-redundant server farm capacity %d: must be at least 2" n
    | Per_site_scaling_unsupported sku ->
        Printf.sprintf
          "Server farm SKU %s does not support per-site scaling: use a \
           Standard or Premium SKU"
          sku
    | Elastic_scale_unsupported sku ->
        Printf.sprintf
          "Server farm SKU %s does not support elastic scale: use a Premium SKU"
          sku
    | Invalid_maximum_elastic_worker_count { maximum; capacity } ->
        Printf.sprintf
          "Server farm maximum elastic worker count %d: must be at least the \
           capacity %d"
          maximum capacity
    | Maximum_elastic_worker_count_too_high n ->
        Printf.sprintf
          "Server farm maximum elastic worker count %d: automatic scaling \
           allows at most 30"
          n
    | Invalid_target_worker_count n ->
        Printf.sprintf
          "Invalid server farm target worker count %d: must be at least 0" n
end

module Web_app = struct
  type t =
    | Missing_name
    | Invalid_name of string
    | Missing_service_plan
    | Python_requires_linux of string
    | Docker_requires_linux of string
    | Vnet_integration_requires_basic of string
    | Missing_root_virtual_application
    | Missing_auth_secret_setting of string
    | Invalid_custom_domain of string
    | Duplicate_custom_domain of string
    | Custom_domain_requires_shared of string
    | Ssl_binding_requires_basic of string

  let to_string = function
    | Missing_name -> "Web app name is required"
    | Invalid_name name ->
        Printf.sprintf
          "Invalid web app name %S: must be 2-60 characters, letters, digits \
           and hyphens only, not starting or ending with a hyphen"
          name
    | Missing_service_plan -> "Web app service plan is required"
    | Python_requires_linux version ->
        Printf.sprintf "Python %s requires a Linux service plan" version
    | Docker_requires_linux image ->
        Printf.sprintf "Docker image %s requires a Linux service plan" image
    | Vnet_integration_requires_basic sku ->
        Printf.sprintf
          "VNet integration requires a Basic or higher service plan, not %s" sku
    | Missing_root_virtual_application ->
        "Virtual applications must include the root path \"/\""
    | Missing_auth_secret_setting name ->
        Printf.sprintf
          "Auth client secret setting %S is not one of the app settings" name
    | Invalid_custom_domain host ->
        Printf.sprintf "Invalid custom domain %S: must be a host name" host
    | Duplicate_custom_domain host ->
        Printf.sprintf "Custom domain %S is added more than once" host
    | Custom_domain_requires_shared sku ->
        Printf.sprintf
          "Custom domains require a Shared or higher service plan, not %s" sku
    | Ssl_binding_requires_basic sku ->
        Printf.sprintf
          "SNI SSL bindings require a Basic or higher service plan, not %s" sku
end

module Arm = struct
  type t = Duplicate_resource of Azf.Resource_id.t

  let to_string = function
    | Duplicate_resource id ->
        Printf.sprintf "Resource %s %S is added more than once"
          (Azf.Resource_id.type_name id)
          (let name = Azf.Resource_id.name id in
           Option.value (Azf.Name.literal name)
             ~default:(Azf.Arm_expression.name_to_string name))
end

module Log_analytics = struct
  type t =
    | Missing_name
    | Invalid_name of string
    | Invalid_retention of int
    | Invalid_daily_cap of float

  let to_string = function
    | Missing_name -> "Log Analytics workspace name is required"
    | Invalid_name name ->
        Printf.sprintf
          "Invalid Log Analytics workspace name %S: must be 4-63 characters, \
           letters, digits and hyphens only, starting and ending with a letter \
           or digit"
          name
    | Invalid_retention days ->
        Printf.sprintf "Invalid Log Analytics retention %d days: must be 30-730"
          days
    | Invalid_daily_cap gb ->
        Printf.sprintf
          "Invalid Log Analytics daily cap %g GB: must be a positive number" gb
end

module App_insights = struct
  type t =
    | Missing_name
    | Invalid_name of string
    | Missing_workspace
    | Invalid_sampling_percentage of float

  let to_string = function
    | Missing_name -> "App Insights name is required"
    | Invalid_name name ->
        Printf.sprintf
          "Invalid App Insights name %S: must be 1-260 characters, without \
           %%&\\?/ or control characters, not ending with a space or period"
          name
    | Missing_workspace -> "App Insights requires a Log Analytics workspace"
    | Invalid_sampling_percentage p ->
        Printf.sprintf
          "Invalid App Insights sampling percentage %g: must be above 0 and at \
           most 100"
          p
end

module Cosmos_db = struct
  type t =
    | Missing_name
    | Invalid_name of string
    | Invalid_bounded_staleness of {
        max_staleness_prefix : int;
        max_interval_seconds : int;
      }
    | Duplicate_database of string
    | Throughput_on_serverless of string
    | Missing_database_name
    | Invalid_database_name of string
    | Invalid_provisioned_throughput of int
    | Invalid_autoscale_throughput of int
    | Duplicate_container of string
    | Missing_container_name
    | Invalid_container_name of string
    | Missing_partition_key of string
    | Invalid_partition_key of string list
    | Invalid_default_ttl of int
    | Invalid_backup_interval of int
    | Invalid_backup_retention of int
    | Backup_retention_too_short of {
        interval_minutes : int;
        retention_hours : int;
      }
    | Missing_role_definition_id
    | Invalid_role_definition_id of string
    | Missing_role_definition_name
    | Missing_role_definition_permissions of string
    | Duplicate_role_definition of string
    | Missing_role_assignment_id
    | Invalid_role_assignment_id of string
    | Missing_role_assignment_role
    | Missing_role_assignment_principal
    | Duplicate_role_assignment of string

  let invalid_id kind id =
    Printf.sprintf
      "Invalid Cosmos DB %s name %S: must be 1-255 characters, without / \\ # \
       ? and not ending with a space"
      kind id

  let to_string = function
    | Missing_name -> "Cosmos DB account name is required"
    | Invalid_name name ->
        Printf.sprintf
          "Invalid Cosmos DB account name %S: must be 3-44 characters, \
           lowercase letters, digits and hyphens only, not starting or ending \
           with a hyphen"
          name
    | Invalid_bounded_staleness { max_staleness_prefix; max_interval_seconds }
      ->
        Printf.sprintf
          "Invalid Cosmos DB bounded staleness (prefix %d, interval %ds): the \
           prefix must be at least 10 and the interval 5-86400 seconds"
          max_staleness_prefix max_interval_seconds
    | Duplicate_database name ->
        Printf.sprintf "Duplicate Cosmos DB database %S" name
    | Throughput_on_serverless name ->
        Printf.sprintf
          "Cosmos DB %S sets throughput, but the account is serverless" name
    | Missing_database_name -> "Cosmos DB database name is required"
    | Invalid_database_name name -> invalid_id "database" name
    | Invalid_provisioned_throughput ru ->
        Printf.sprintf
          "Invalid Cosmos DB throughput %d RU/s: must be at least 400 and a \
           multiple of 100"
          ru
    | Invalid_autoscale_throughput ru ->
        Printf.sprintf
          "Invalid Cosmos DB autoscale max throughput %d RU/s: must be at \
           least 1000 and a multiple of 1000"
          ru
    | Duplicate_container name ->
        Printf.sprintf "Duplicate Cosmos DB container %S" name
    | Missing_container_name -> "Cosmos DB container name is required"
    | Invalid_container_name name -> invalid_id "container" name
    | Missing_partition_key name ->
        Printf.sprintf "Cosmos DB container %S needs a partition key" name
    | Invalid_partition_key paths ->
        Printf.sprintf
          "Invalid Cosmos DB partition key [%s]: must be 1-3 paths, each \
           starting with /"
          (String.concat "; " paths)
    | Invalid_default_ttl ttl ->
        Printf.sprintf
          "Invalid Cosmos DB default TTL %d: must be -1 (no default) or at \
           least 1 second"
          ttl
    | Invalid_backup_interval minutes ->
        Printf.sprintf
          "Invalid Cosmos DB backup interval %d minutes: must be 60-1440"
          minutes
    | Invalid_backup_retention hours ->
        Printf.sprintf
          "Invalid Cosmos DB backup retention %d hours: must be 8-720" hours
    | Backup_retention_too_short { interval_minutes; retention_hours } ->
        Printf.sprintf
          "Cosmos DB backup retention (%d hours) must be at least twice the \
           backup interval (%d minutes)"
          retention_hours interval_minutes
    | Missing_role_definition_id -> "Cosmos DB role definition id is required"
    | Invalid_role_definition_id id ->
        Printf.sprintf "Invalid Cosmos DB role definition id %S: must be a GUID"
          id
    | Missing_role_definition_name ->
        "Cosmos DB role definition name is required"
    | Missing_role_definition_permissions name ->
        Printf.sprintf "Cosmos DB role definition %S needs at least one action"
          name
    | Duplicate_role_definition id ->
        Printf.sprintf "Duplicate Cosmos DB role definition %S" id
    | Missing_role_assignment_id -> "Cosmos DB role assignment id is required"
    | Invalid_role_assignment_id id ->
        Printf.sprintf "Invalid Cosmos DB role assignment id %S: must be a GUID"
          id
    | Missing_role_assignment_role ->
        "Cosmos DB role assignment role definition is required"
    | Missing_role_assignment_principal ->
        "Cosmos DB role assignment principal id is required"
    | Duplicate_role_assignment id ->
        Printf.sprintf "Duplicate Cosmos DB role assignment %S" id
end

module Private_endpoint = struct
  type t =
    | Missing_name
    | Invalid_name of string
    | Missing_target
    | Missing_subnet

  let to_string = function
    | Missing_name -> "Private endpoint name is required"
    | Invalid_name name ->
        Printf.sprintf
          "Invalid private endpoint name %S: must be 2-64 characters, letters, \
           digits, underscores, periods and hyphens only, starting with a \
           letter or digit and ending with a letter, digit or underscore"
          name
    | Missing_target -> "Private endpoint target is required"
    | Missing_subnet -> "Private endpoint subnet is required"
end

module Diagnostic_settings = struct
  type t =
    | Missing_name
    | Missing_target
    | Missing_destination
    | External_target
    | Mixed_log_selection
    | Missing_categories

  let to_string = function
    | Missing_name -> "Diagnostic settings name is required"
    | Missing_target -> "Diagnostic settings target is required"
    | Missing_destination -> "Diagnostic settings workspace is required"
    | External_target ->
        "Diagnostic settings target must be in the deployment's resource group"
    | Mixed_log_selection ->
        "Diagnostic settings can't mix log categories and category groups"
    | Missing_categories ->
        "Diagnostic settings need at least one log or metric category"
end

module Custom_resource = struct
  type t =
    | Missing_type_name
    | Missing_api_version
    | Missing_name
    | Parent_and_scope
    | External_parent
    | External_scope

  let to_string = function
    | Missing_type_name -> "Custom resource type name is required"
    | Missing_api_version -> "Custom resource API version is required"
    | Missing_name -> "Custom resource name is required"
    | Parent_and_scope -> "Custom resource can't set both parent and scope"
    | External_parent ->
        "Custom resource parent must be in the deployment's resource group"
    | External_scope ->
        "Custom resource scope must be in the deployment's resource group"
end

type t =
  | Storage_account of Storage_account.t
  | Server_farm of Server_farm.t
  | Web_app of Web_app.t
  | Arm of Arm.t
  | Log_analytics of Log_analytics.t
  | App_insights of App_insights.t
  | Cosmos_db of Cosmos_db.t
  | Private_endpoint of Private_endpoint.t
  | Diagnostic_settings of Diagnostic_settings.t
  | Custom_resource of Custom_resource.t

let to_string = function
  | Storage_account e -> Storage_account.to_string e
  | Server_farm e -> Server_farm.to_string e
  | Web_app e -> Web_app.to_string e
  | Arm e -> Arm.to_string e
  | Log_analytics e -> Log_analytics.to_string e
  | App_insights e -> App_insights.to_string e
  | Cosmos_db e -> Cosmos_db.to_string e
  | Private_endpoint e -> Private_endpoint.to_string e
  | Diagnostic_settings e -> Diagnostic_settings.to_string e
  | Custom_resource e -> Custom_resource.to_string e
