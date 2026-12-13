open Ppx_yojson_conv_lib.Yojson_conv.Primitives
open Azf

let ( let* ) = Result.bind
let error e = Error (Error.Cosmos_db e)

let rec find_duplicate = function
  | [] -> None
  | x :: rest -> if List.mem x rest then Some x else find_duplicate rest

let no_duplicates make names =
  match find_duplicate names with None -> Ok () | Some n -> error (make n)

let is_invalid_id_char = function '/' | '\\' | '#' | '?' -> true | _ -> false
let id_length_is_ok id = String.length id >= 1 && String.length id <= 255
let has_no_invalid_id_chars id = not (String.exists is_invalid_id_char id)
let does_not_end_with_space id = not (String.ends_with ~suffix:" " id)

let valid_id id =
  id_length_is_ok id && has_no_invalid_id_chars id && does_not_end_with_space id

let is_hex = function
  | '0' .. '9' | 'a' .. 'f' | 'A' .. 'F' -> true
  | _ -> false

let is_guid s =
  String.length s = 36
  && Seq.for_all
       (fun (i, c) ->
         match i with 8 | 13 | 18 | 23 -> c = '-' | _ -> is_hex c)
       (String.to_seqi s)

let validate_guid make s = if is_guid s then Ok s else error (make s)

module Consistency = struct
  type t =
    | Eventual
    | Consistent_prefix
    | Session
    | Bounded_staleness of {
        max_staleness_prefix : int;
        max_interval_seconds : int;
      }
    | Strong

  let to_string = function
    | Eventual -> "Eventual"
    | Consistent_prefix -> "ConsistentPrefix"
    | Session -> "Session"
    | Bounded_staleness _ -> "BoundedStaleness"
    | Strong -> "Strong"

  let validate = function
    | Bounded_staleness { max_staleness_prefix = p; max_interval_seconds = s }
      when p < 10 || s < 5 || s > 86400 ->
        error
          (Invalid_bounded_staleness
             { max_staleness_prefix = p; max_interval_seconds = s })
    | _ -> Ok ()

  type policy = {
    default_consistency_level : string; [@key "defaultConsistencyLevel"]
    max_staleness_prefix : int option;
        [@key "maxStalenessPrefix"] [@yojson.option]
    max_interval_in_seconds : int option;
        [@key "maxIntervalInSeconds"] [@yojson.option]
  }
  [@@deriving yojson_of]

  let policy t =
    let level = to_string t in
    match t with
    | Bounded_staleness { max_staleness_prefix; max_interval_seconds } ->
        {
          default_consistency_level = level;
          max_staleness_prefix = Some max_staleness_prefix;
          max_interval_in_seconds = Some max_interval_seconds;
        }
    | _ ->
        {
          default_consistency_level = level;
          max_staleness_prefix = None;
          max_interval_in_seconds = None;
        }
end

module Tls_version = struct
  type t = Tls_1_2

  let to_string = function Tls_1_2 -> "Tls12"
end

module Backup_policy = struct
  type storage_redundancy = Geo | Local | Zone
  type continuous_tier = Tier_7_days | Tier_30_days

  type t =
    | Periodic of {
        interval_minutes : int;
        retention_hours : int;
        storage_redundancy : storage_redundancy;
      }
    | Continuous of continuous_tier

  let validate = function
    | Periodic { interval_minutes = i; _ } when i < 60 || i > 1440 ->
        error (Invalid_backup_interval i)
    | Periodic { retention_hours = r; _ } when r < 8 || r > 720 ->
        error (Invalid_backup_retention r)
    | Periodic { interval_minutes; retention_hours; _ }
      when retention_hours * 60 < 2 * interval_minutes ->
        error (Backup_retention_too_short { interval_minutes; retention_hours })
    | _ -> Ok ()

  type periodic_properties = {
    backup_interval_in_minutes : int; [@key "backupIntervalInMinutes"]
    backup_retention_interval_in_hours : int;
        [@key "backupRetentionIntervalInHours"]
    backup_storage_redundancy : string; [@key "backupStorageRedundancy"]
  }
  [@@deriving yojson_of]

  type continuous_properties = { tier : string } [@@deriving yojson_of]

  type json = {
    type_ : string; [@key "type"]
    periodic_mode_properties : periodic_properties option;
        [@key "periodicModeProperties"] [@yojson.option]
    continuous_mode_properties : continuous_properties option;
        [@key "continuousModeProperties"] [@yojson.option]
  }
  [@@deriving yojson_of]

  let json = function
    | Periodic { interval_minutes; retention_hours; storage_redundancy } ->
        {
          type_ = "Periodic";
          periodic_mode_properties =
            Some
              {
                backup_interval_in_minutes = interval_minutes;
                backup_retention_interval_in_hours = retention_hours;
                backup_storage_redundancy =
                  (match storage_redundancy with
                  | Geo -> "Geo"
                  | Local -> "Local"
                  | Zone -> "Zone");
              };
          continuous_mode_properties = None;
        }
    | Continuous tier ->
        {
          type_ = "Continuous";
          periodic_mode_properties = None;
          continuous_mode_properties =
            Some
              {
                tier =
                  (match tier with
                  | Tier_7_days -> "Continuous7Days"
                  | Tier_30_days -> "Continuous30Days");
              };
        }
end

module Network_acl_bypass = struct
  type t = None_ | Azure_services

  let to_string = function None_ -> "None" | Azure_services -> "AzureServices"
end

module Capacity_mode = struct
  type t = Provisioned | Serverless
end

module Throughput = struct
  type t = Provisioned of int | Autoscale of int

  let validate = function
    | Provisioned ru when ru < 400 || ru mod 100 <> 0 ->
        error (Invalid_provisioned_throughput ru)
    | Autoscale ru when ru < 1000 || ru mod 1000 <> 0 ->
        error (Invalid_autoscale_throughput ru)
    | _ -> Ok ()

  type autoscale = { max_throughput : int [@key "maxThroughput"] }
  [@@deriving yojson_of]

  type options = {
    throughput : int option; [@yojson.option]
    autoscale_settings : autoscale option;
        [@key "autoscaleSettings"] [@yojson.option]
  }
  [@@deriving yojson_of]

  let options = function
    | Provisioned ru -> { throughput = Some ru; autoscale_settings = None }
    | Autoscale max_throughput ->
        { throughput = None; autoscale_settings = Some { max_throughput } }
end

module Container = struct
  type config = {
    name : string option;
    partition_key : string list;
    default_ttl : int option;
    throughput : Throughput.t option;
  }

  type t = { container_name : string; config : config }

  let default =
    { name = None; partition_key = []; default_ttl = None; throughput = None }

  let validate_partition_key name paths =
    let valid_path p = String.length p > 1 && p.[0] = '/' in
    match paths with
    | [] -> error (Missing_partition_key name)
    | _ when List.length paths > 3 || not (List.for_all valid_path paths) ->
        error (Invalid_partition_key paths)
    | _ -> Ok ()

  let validate_ttl = function
    | Some ttl when ttl <> -1 && ttl < 1 -> error (Invalid_default_ttl ttl)
    | _ -> Ok ()

  let build transformers =
    let config = List.fold_left (fun c f -> f c) default transformers in
    let* container_name =
      Option.to_result ~none:(Error.Cosmos_db Missing_container_name)
        config.name
    in
    let* () =
      if valid_id container_name then Ok ()
      else error (Invalid_container_name container_name)
    in
    let* () = validate_partition_key container_name config.partition_key in
    let* () = validate_ttl config.default_ttl in
    let* () =
      Option.fold ~none:(Ok ()) ~some:Throughput.validate config.throughput
    in
    Ok { container_name; config }

  let name name c = { c with name = Some name }
  let partition_key paths c = { c with partition_key = paths }
  let default_ttl seconds c = { c with default_ttl = Some seconds }

  let throughput throughput (c : config) =
    { c with throughput = Some throughput }
end

module Database = struct
  type config = {
    name : string option;
    throughput : Throughput.t option;
    containers : Container.t list;
  }

  type t = { database_name : string; config : config }

  let default = { name = None; throughput = None; containers = [] }

  let build transformers =
    let config = List.fold_left (fun c f -> f c) default transformers in
    let* database_name =
      Option.to_result ~none:(Error.Cosmos_db Missing_database_name) config.name
    in
    let* () =
      if valid_id database_name then Ok ()
      else error (Invalid_database_name database_name)
    in
    let* () =
      Option.fold ~none:(Ok ()) ~some:Throughput.validate config.throughput
    in
    let* () =
      no_duplicates
        (fun n -> Error.Cosmos_db.Duplicate_container n)
        (List.map (fun (c : Container.t) -> c.container_name) config.containers)
    in
    Ok { database_name; config }

  let name name c = { c with name = Some name }
  let throughput throughput c = { c with throughput = Some throughput }

  let add_container container c =
    { c with containers = c.containers @ [ container ] }
end

module Role_definition = struct
  type kind = Custom_role | Built_in_role
  type permission = { data_actions : string list }

  type config = {
    id : Name.t option;
    role_name : string option;
    kind : kind;
    assignable_scopes : string list;
    permissions : permission list;
  }

  type t = { role_id : Name.t; role_name : string; config : config }

  let default =
    {
      id = None;
      role_name = None;
      kind = Custom_role;
      assignable_scopes = [];
      permissions = [];
    }

  let kind_to_string = function
    | Custom_role -> "CustomRole"
    | Built_in_role -> "BuiltInRole"

  let build transformers =
    let config = List.fold_left (fun c f -> f c) default transformers in
    let* raw_id =
      Option.to_result ~none:(Error.Cosmos_db Missing_role_definition_id)
        config.id
    in
    let* role_id =
      Name.check_literal
        (validate_guid (fun s -> Error.Cosmos_db.Invalid_role_definition_id s))
        raw_id
    in
    let* role_name =
      Option.to_result ~none:(Error.Cosmos_db Missing_role_definition_name)
        config.role_name
    in
    let has_action =
      List.exists (fun p -> p.data_actions <> []) config.permissions
    in
    let* () =
      if has_action then Ok ()
      else error (Missing_role_definition_permissions role_name)
    in
    Ok { role_id; role_name; config }

  let id s (c : config) = { c with id = Some (Name.Literal s) }
  let id_of name (c : config) = { c with id = Some name }
  let role_name s (c : config) = { c with role_name = Some s }
  let kind k (c : config) = { c with kind = k }

  let add_assignable_scope s (c : config) =
    { c with assignable_scopes = c.assignable_scopes @ [ s ] }

  let add_permission data_actions (c : config) =
    { c with permissions = c.permissions @ [ { data_actions } ] }
end

module Role_assignment = struct
  type role = Definition of Role_definition.t | Id of Arm_expression.t

  type config = {
    id : Name.t option;
    role : role option;
    principal_id : Arm_expression.t option;
    scope : Arm_expression.t option;
  }

  type t = {
    assignment_id : Name.t;
    role : role;
    principal_id : Arm_expression.t;
    scope : Arm_expression.t option;
  }

  let default = { id = None; role = None; principal_id = None; scope = None }

  let build transformers =
    let config = List.fold_left (fun c f -> f c) default transformers in
    let* raw_id =
      Option.to_result ~none:(Error.Cosmos_db Missing_role_assignment_id)
        config.id
    in
    let* assignment_id =
      Name.check_literal
        (validate_guid (fun s -> Error.Cosmos_db.Invalid_role_assignment_id s))
        raw_id
    in
    let* role =
      Option.to_result ~none:(Error.Cosmos_db Missing_role_assignment_role)
        config.role
    in
    let* principal_id =
      Option.to_result ~none:(Error.Cosmos_db Missing_role_assignment_principal)
        config.principal_id
    in
    Ok { assignment_id; role; principal_id; scope = config.scope }

  let id s (c : config) = { c with id = Some (Name.Literal s) }
  let id_of name (c : config) = { c with id = Some name }
  let role_definition d (c : config) = { c with role = Some (Definition d) }
  let role_definition_id e (c : config) = { c with role = Some (Id e) }
  let principal_id e (c : config) = { c with principal_id = Some e }
  let scope e (c : config) = { c with scope = Some e }
end

type config = {
  name : Name.t option;
  consistency : Consistency.t;
  capacity_mode : Capacity_mode.t;
  free_tier : bool;
  databases : Database.t list;
  role_definitions : Role_definition.t list;
  role_assignments : Role_assignment.t list;
  location : Location.t option;
  tags : (string * string) list;
  depends_on : Resource_id.t list;
  condition : Arm_expression.t option;
  identity : Identity.t option;
  public_network_access : Network_access.t option;
  disable_local_auth : bool option;
  disable_key_based_metadata_write_access : bool option;
  min_tls_version : Tls_version.t option;
  backup_policy : Backup_policy.t option;
  ip_rules : string list;
  virtual_network_rules : Resource_id.t list;
  network_acl_bypass : (Network_acl_bypass.t * Resource_id.t list) option;
  cors : string list;
  analytical_storage : bool option;
}

type state = { account_name : Name.t; config : config }
type t = state Resource.t

let type_name = "Microsoft.DocumentDB/databaseAccounts"
let database_type_name = type_name ^ "/sqlDatabases"
let container_type_name = database_type_name ^ "/containers"
let role_definition_type_name = type_name ^ "/sqlRoleDefinitions"
let role_assignment_type_name = type_name ^ "/sqlRoleAssignments"
let api_version = "2025-04-15"

let default =
  {
    name = None;
    consistency = Consistency.Session;
    capacity_mode = Capacity_mode.Provisioned;
    free_tier = false;
    databases = [];
    role_definitions = [];
    role_assignments = [];
    location = None;
    tags = [];
    depends_on = [];
    condition = None;
    identity = None;
    public_network_access = None;
    disable_local_auth = None;
    disable_key_based_metadata_write_access = None;
    min_tls_version = None;
    backup_policy = None;
    ip_rules = [];
    virtual_network_rules = [];
    network_acl_bypass = None;
    cors = [];
    analytical_storage = None;
  }

let is_name_char = function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false
let name_length_is_ok name = String.length name >= 3 && String.length name <= 44
let has_only_name_chars name = String.for_all is_name_char name

let does_not_start_or_end_with_hyphen name =
  not (String.starts_with ~prefix:"-" name || String.ends_with ~suffix:"-" name)

let validate_name name =
  if
    name_length_is_ok name && has_only_name_chars name
    && does_not_start_or_end_with_hyphen name
  then Ok name
  else error (Invalid_name name)

let provisioned_names (db : Database.t) =
  let containers =
    List.filter_map
      (fun (c : Container.t) ->
        Option.map
          (fun _ -> db.database_name ^ "/" ^ c.container_name)
          c.config.throughput)
      db.config.containers
  in
  Option.fold ~none:containers
    ~some:(fun _ -> db.database_name :: containers)
    db.config.throughput

let check_serverless (c : config) =
  match (c.capacity_mode, List.concat_map provisioned_names c.databases) with
  | Serverless, name :: _ -> error (Throughput_on_serverless name)
  | _ -> Ok ()

let name name c = { c with name = Some (Name.Literal name) }
let name_of name c = { c with name = Some name }
let consistency consistency c = { c with consistency }
let capacity_mode capacity_mode c = { c with capacity_mode }
let free_tier free_tier c = { c with free_tier }
let add_database db c = { c with databases = c.databases @ [ db ] }

let add_role_definition role c =
  { c with role_definitions = c.role_definitions @ [ role ] }

let add_role_assignment assignment c =
  { c with role_assignments = c.role_assignments @ [ assignment ] }

let location location c = { c with location = Some location }
let add_tags tags c = { c with tags = c.tags @ tags }
let add_tag key value = add_tags [ (key, value) ]
let depends_on id c = { c with depends_on = c.depends_on @ [ id ] }
let condition e c = { c with condition = Some e }
let identity i c = { c with identity = Some i }
let public_network_access a c = { c with public_network_access = Some a }
let disable_local_auth b c = { c with disable_local_auth = Some b }

let disable_key_based_metadata_write_access b c =
  { c with disable_key_based_metadata_write_access = Some b }

let min_tls_version v c = { c with min_tls_version = Some v }
let backup_policy p c = { c with backup_policy = Some p }
let add_ip_rule ip c = { c with ip_rules = c.ip_rules @ [ ip ] }

let add_virtual_network_rule subnet c =
  { c with virtual_network_rules = c.virtual_network_rules @ [ subnet ] }

let network_acl_bypass ?(resource_ids = []) bypass c =
  { c with network_acl_bypass = Some (bypass, resource_ids) }

let cors origins c = { c with cors = c.cors @ origins }
let analytical_storage b c = { c with analytical_storage = Some b }
let state_resource_id state = Resource_id.of_name ~type_name state.account_name
let resource_id t = state_resource_id (Resource.state t)

let endpoint t =
  Arm_expression.Property (Reference (resource_id t), "documentEndpoint")

let list_call name t =
  Arm_expression.Call (name, [ Resource_id (resource_id t); String api_version ])

let primary_key t =
  Arm_expression.Property (list_call "listKeys" t, "primaryMasterKey")

let connection_string t =
  Arm_expression.Property
    ( list_call "listConnectionStrings" t,
      "connectionStrings[0].connectionString" )

type location = {
  location_name : Arm_expression.t; [@key "locationName"]
  failover_priority : int; [@key "failoverPriority"]
  is_zone_redundant : bool; [@key "isZoneRedundant"]
}
[@@deriving yojson_of]

type capability = { name : string } [@@deriving yojson_of]

type ip_rule = { ip_address_or_range : string [@key "ipAddressOrRange"] }
[@@deriving yojson_of]

type virtual_network_rule = {
  id : Arm_expression.t;
  ignore_missing_vnet_service_endpoint : bool;
      [@key "ignoreMissingVNetServiceEndpoint"]
}
[@@deriving yojson_of]

type cors_rule = { allowed_origins : string [@key "allowedOrigins"] }
[@@deriving yojson_of]

type properties = {
  database_account_offer_type : string; [@key "databaseAccountOfferType"]
  consistency_policy : Consistency.policy; [@key "consistencyPolicy"]
  locations : location list;
  capabilities : capability list; [@yojson_drop_if List.is_empty]
  enable_free_tier : bool; [@key "enableFreeTier"]
  public_network_access : string option;
      [@key "publicNetworkAccess"] [@yojson.option]
  disable_local_auth : bool option; [@key "disableLocalAuth"] [@yojson.option]
  disable_key_based_metadata_write_access : bool option;
      [@key "disableKeyBasedMetadataWriteAccess"] [@yojson.option]
  minimal_tls_version : string option;
      [@key "minimalTlsVersion"] [@yojson.option]
  backup_policy : Backup_policy.json option;
      [@key "backupPolicy"] [@yojson.option]
  ip_rules : ip_rule list; [@key "ipRules"] [@yojson_drop_if List.is_empty]
  is_virtual_network_filter_enabled : bool option;
      [@key "isVirtualNetworkFilterEnabled"] [@yojson.option]
  virtual_network_rules : virtual_network_rule list;
      [@key "virtualNetworkRules"] [@yojson_drop_if List.is_empty]
  network_acl_bypass : string option; [@key "networkAclBypass"] [@yojson.option]
  network_acl_bypass_resource_ids : Arm_expression.t list;
      [@key "networkAclBypassResourceIds"] [@yojson_drop_if List.is_empty]
  cors : cors_rule list; [@yojson_drop_if List.is_empty]
  enable_analytical_storage : bool option;
      [@key "enableAnalyticalStorage"] [@yojson.option]
}
[@@deriving yojson_of]

type id_resource = { id : string } [@@deriving yojson_of]

type database_properties = {
  resource : id_resource;
  options : Throughput.options option; [@yojson.option]
}
[@@deriving yojson_of]

type partition_key = { paths : string list; kind : string; version : int }
[@@deriving yojson_of]

type container_resource = {
  id : string;
  partition_key : partition_key; [@key "partitionKey"]
  default_ttl : int option; [@key "defaultTtl"] [@yojson.option]
}
[@@deriving yojson_of]

type container_properties = {
  resource : container_resource;
  options : Throughput.options option; [@yojson.option]
}
[@@deriving yojson_of]

type role_permission_json = {
  data_actions : string list; [@key "dataActions"]
  not_data_actions : string list; [@key "notDataActions"]
}
[@@deriving yojson_of]

type role_definition_properties = {
  role_name : string; [@key "roleName"]
  type_ : string; [@key "type"]
  assignable_scopes : string list; [@key "assignableScopes"]
  permissions : role_permission_json list;
}
[@@deriving yojson_of]

type role_assignment_properties = {
  role_definition_id : Arm_expression.t; [@key "roleDefinitionId"]
  principal_id : Arm_expression.t; [@key "principalId"]
  scope : Arm_expression.t;
}
[@@deriving yojson_of]

let child ?expressions ~condition ~id ~parent properties =
  Child.make ?condition ?expressions ~api_version ~parent id properties

let role_definition_resource ~condition ~account_id (role : Role_definition.t) =
  let c = role.config in
  let assignable_scopes =
    match c.assignable_scopes with [] -> [ "/" ] | scopes -> scopes
  in
  child ~condition
    ~id:
      (Resource_id.child account_id ~type_name:role_definition_type_name
         role.role_id)
    ~parent:account_id
    (yojson_of_role_definition_properties
       {
         role_name = role.role_name;
         type_ = Role_definition.kind_to_string c.kind;
         assignable_scopes;
         permissions =
           List.map
             (fun (p : Role_definition.permission) ->
               { data_actions = p.data_actions; not_data_actions = [] })
             c.permissions;
       })

let role_assignment_resource ~condition ~account_id
    (assignment : Role_assignment.t) =
  let role_definition_id =
    match assignment.role with
    | Definition def ->
        Arm_expression.Resource_id
          (Resource_id.child account_id ~type_name:role_definition_type_name
             def.role_id)
    | Id expr -> expr
  in
  let scope =
    Option.value assignment.scope
      ~default:(Arm_expression.Resource_id account_id)
  in
  let expressions = [ role_definition_id; assignment.principal_id; scope ] in
  child ~expressions ~condition
    ~id:
      (Resource_id.child account_id ~type_name:role_assignment_type_name
         assignment.assignment_id)
    ~parent:account_id
    (yojson_of_role_assignment_properties
       { role_definition_id; principal_id = assignment.principal_id; scope })

let container_resource ~condition ~database_id (container : Container.t) =
  let c = container.config in
  child ~condition
    ~id:
      (Resource_id.child database_id ~type_name:container_type_name
         (Literal container.container_name))
    ~parent:database_id
    (yojson_of_container_properties
       {
         resource =
           {
             id = container.container_name;
             partition_key =
               {
                 paths = c.partition_key;
                 kind =
                   (if List.length c.partition_key = 1 then "Hash"
                    else "MultiHash");
                 version = 2;
               };
             default_ttl = c.default_ttl;
           };
         options = Option.map Throughput.options c.throughput;
       })

let database_resources ~condition ~account_id (db : Database.t) =
  let database =
    child ~condition
      ~id:
        (Resource_id.child account_id ~type_name:database_type_name
           (Literal db.database_name))
      ~parent:account_id
      (yojson_of_database_properties
         {
           resource = { id = db.database_name };
           options = Option.map Throughput.options db.config.throughput;
         })
  in
  database
  :: List.map
       (container_resource ~condition
          ~database_id:(Arm_resource.resource_id database))
       db.config.containers

let account_resource { account_name; config = c } ~location : Arm_resource.t =
  let location =
    Option.fold ~none:location ~some:Location.to_expression c.location
  in
  let ids = List.map (fun id -> Arm_expression.Resource_id id) in
  let subnets = ids c.virtual_network_rules in
  let bypass, bypass_ids =
    match c.network_acl_bypass with
    | None -> (None, [])
    | Some (bypass, resource_ids) ->
        (Some (Network_acl_bypass.to_string bypass), ids resource_ids)
  in
  let expressions = (location :: subnets) @ bypass_ids in
  {
    id = Resource_id.of_name ~type_name account_name;
    condition = c.condition;
    identity = c.identity;
    api_version;
    location = Some location;
    tags = c.tags;
    sku = None;
    kind = Some "GlobalDocumentDB";
    depends_on = c.depends_on;
    references = List.concat_map Arm_expression.resource_ids expressions;
    parameters = List.concat_map Arm_expression.parameters expressions;
    variables = List.concat_map Arm_expression.variables expressions;
    properties =
      yojson_of_properties
        {
          database_account_offer_type = "Standard";
          consistency_policy = Consistency.policy c.consistency;
          locations =
            [
              {
                location_name = location;
                failover_priority = 0;
                is_zone_redundant = false;
              };
            ];
          capabilities =
            (match c.capacity_mode with
            | Serverless -> [ { name = "EnableServerless" } ]
            | Provisioned -> []);
          enable_free_tier = c.free_tier;
          public_network_access =
            Option.map Network_access.to_string c.public_network_access;
          disable_local_auth = c.disable_local_auth;
          disable_key_based_metadata_write_access =
            c.disable_key_based_metadata_write_access;
          minimal_tls_version =
            Option.map Tls_version.to_string c.min_tls_version;
          backup_policy = Option.map Backup_policy.json c.backup_policy;
          ip_rules =
            List.map
              (fun ip_address_or_range -> { ip_address_or_range })
              c.ip_rules;
          is_virtual_network_filter_enabled =
            (if subnets = [] then None else Some true);
          virtual_network_rules =
            List.map
              (fun id -> { id; ignore_missing_vnet_service_endpoint = false })
              subnets;
          network_acl_bypass = bypass;
          network_acl_bypass_resource_ids = bypass_ids;
          cors =
            (match c.cors with
            | [] -> []
            | origins -> [ { allowed_origins = String.concat "," origins } ]);
          enable_analytical_storage = c.analytical_storage;
        };
  }

let emit state ~location =
  let account_id = state_resource_id state in
  let condition = state.config.condition in
  account_resource state ~location
  :: (List.concat_map
        (database_resources ~condition ~account_id)
        state.config.databases
     @ List.map
         (role_definition_resource ~condition ~account_id)
         state.config.role_definitions
     @ List.map
         (role_assignment_resource ~condition ~account_id)
         state.config.role_assignments)

let build transformers =
  let config = List.fold_left (fun c f -> f c) default transformers in
  let* name =
    Option.to_result ~none:(Error.Cosmos_db Missing_name) config.name
  in
  let* account_name = Name.check_literal validate_name name in
  let* () = Consistency.validate config.consistency in
  let* () =
    no_duplicates
      (fun n -> Error.Cosmos_db.Duplicate_database n)
      (List.map (fun (db : Database.t) -> db.database_name) config.databases)
  in
  let* () =
    no_duplicates
      (fun id -> Error.Cosmos_db.Duplicate_role_definition id)
      (List.filter_map
         (fun (r : Role_definition.t) -> Name.literal r.role_id)
         config.role_definitions)
  in
  let* () =
    no_duplicates
      (fun id -> Error.Cosmos_db.Duplicate_role_assignment id)
      (List.filter_map
         (fun (r : Role_assignment.t) -> Name.literal r.assignment_id)
         config.role_assignments)
  in
  let* () = check_serverless config in
  let* () =
    Option.fold ~none:(Ok ()) ~some:Backup_policy.validate config.backup_policy
  in
  let state = { account_name; config } in
  Ok (Resource.make ~id:(state_resource_id state) state (emit state))

let to_arm_resources t =
  emit (Resource.state t) ~location:Arm_expression.resource_group_location
