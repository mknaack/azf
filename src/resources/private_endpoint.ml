open Ppx_yojson_conv_lib.Yojson_conv.Primitives
open Azf

module Group_id = struct
  type t = Sites | Sql | Blob | File | Queue | Table | Vault | Other of string

  let to_string = function
    | Sites -> "sites"
    | Sql -> "Sql"
    | Blob -> "blob"
    | File -> "file"
    | Queue -> "queue"
    | Table -> "table"
    | Vault -> "vault"
    | Other s -> s
end

type config = {
  name : Name.t option;
  target : (Resource_id.t * Group_id.t) option;
  subnet : Resource_id.t option;
  dns_zones : (string * Resource_id.t) list;
  location : Location.t option;
  tags : (string * string) list;
  depends_on : Resource_id.t list;
  condition : Arm_expression.t option;
}

type state = {
  endpoint_name : Name.t;
  target_id : Resource_id.t;
  group_id : Group_id.t;
  subnet_id : Resource_id.t;
  config : config;
}

type t = state Resource.t

let type_name = "Microsoft.Network/privateEndpoints"
let dns_zone_group_type_name = type_name ^ "/privateDnsZoneGroups"
let api_version = "2023-11-01"

let default =
  {
    name = None;
    target = None;
    subnet = None;
    dns_zones = [];
    location = None;
    tags = [];
    depends_on = [];
    condition = None;
  }

let is_alphanumeric = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> true
  | _ -> false

let validate_name name =
  let n = String.length name in
  if
    n >= 2 && n <= 64
    && String.for_all
         (fun ch -> is_alphanumeric ch || ch = '_' || ch = '.' || ch = '-')
         name
    && is_alphanumeric name.[0]
    && (is_alphanumeric name.[n - 1] || name.[n - 1] = '_')
  then Ok name
  else Error (Error.Private_endpoint (Invalid_name name))

let ( let* ) = Result.bind
let name name c = { c with name = Some (Name.Literal name) }
let name_of name c = { c with name = Some name }
let target id group_id c = { c with target = Some (id, group_id) }
let target_web_app app = target (Web_app.resource_id app) Sites
let target_cosmos_db cosmos = target (Cosmos_db.resource_id cosmos) Sql

let target_storage_account account group_id =
  target (Storage_account.resource_id account) group_id

let subnet id c = { c with subnet = Some id }
let add_dns_zone name id c = { c with dns_zones = c.dns_zones @ [ (name, id) ] }
let location location c = { c with location = Some location }
let add_tags tags c = { c with tags = c.tags @ tags }
let add_tag key value = add_tags [ (key, value) ]
let depends_on id c = { c with depends_on = c.depends_on @ [ id ] }
let condition e c = { c with condition = Some e }
let endpoint_id endpoint_name = Resource_id.of_name ~type_name endpoint_name
let resource_id t = endpoint_id (Resource.state t).endpoint_name

type id = { id : Arm_expression.t } [@@deriving yojson_of]

type connection_properties = {
  private_link_service_id : Arm_expression.t; [@key "privateLinkServiceId"]
  group_ids : string list; [@key "groupIds"]
}
[@@deriving yojson_of]

type connection = {
  name : Arm_expression.t;
  properties : connection_properties;
}
[@@deriving yojson_of]

type properties = {
  subnet : id;
  private_link_service_connections : connection list;
      [@key "privateLinkServiceConnections"]
}
[@@deriving yojson_of]

type zone_config_properties = {
  private_dns_zone_id : Arm_expression.t; [@key "privateDnsZoneId"]
}
[@@deriving yojson_of]

type zone_config = { name : string; properties : zone_config_properties }
[@@deriving yojson_of]

type zone_group_properties = {
  private_dns_zone_configs : zone_config list; [@key "privateDnsZoneConfigs"]
}
[@@deriving yojson_of]

let of_expressions expressions =
  ( List.concat_map Arm_expression.resource_ids expressions,
    List.concat_map Arm_expression.parameters expressions,
    List.concat_map Arm_expression.variables expressions )

let endpoint_resource s ~location : Arm_resource.t =
  let c = s.config in
  let location =
    Option.fold ~none:location ~some:Location.to_expression c.location
  in
  let references, parameters, variables =
    of_expressions
      [ location; Resource_id s.target_id; Resource_id s.subnet_id ]
  in
  {
    id = endpoint_id s.endpoint_name;
    condition = c.condition;
    identity = None;
    api_version;
    location = Some location;
    tags = c.tags;
    sku = None;
    kind = None;
    depends_on = c.depends_on;
    references;
    parameters;
    variables;
    properties =
      yojson_of_properties
        {
          subnet = { id = Resource_id s.subnet_id };
          private_link_service_connections =
            [
              {
                name = Arm_expression.of_name s.endpoint_name;
                properties =
                  {
                    private_link_service_id = Resource_id s.target_id;
                    group_ids = [ Group_id.to_string s.group_id ];
                  };
              };
            ];
        };
  }

let zone_group_resource s : Arm_resource.t =
  let parent = endpoint_id s.endpoint_name in
  let references, parameters, variables =
    of_expressions
      (List.map
         (fun (_, id) -> Arm_expression.Resource_id id)
         s.config.dns_zones)
  in
  {
    id =
      Resource_id.child parent ~type_name:dns_zone_group_type_name
        (Literal "default");
    condition = s.config.condition;
    identity = None;
    api_version;
    location = None;
    tags = [];
    sku = None;
    kind = None;
    depends_on = [];
    references = parent :: references;
    parameters;
    variables;
    properties =
      yojson_of_zone_group_properties
        {
          private_dns_zone_configs =
            List.map
              (fun (name, id) ->
                { name; properties = { private_dns_zone_id = Resource_id id } })
              s.config.dns_zones;
        };
  }

let emit s ~location =
  endpoint_resource s ~location
  :: (if s.config.dns_zones = [] then [] else [ zone_group_resource s ])

let build transformers =
  let config = List.fold_left (fun c f -> f c) default transformers in
  let* name =
    Option.to_result ~none:(Error.Private_endpoint Missing_name) config.name
  in
  let* endpoint_name = Name.check_literal validate_name name in
  let* target_id, group_id =
    Option.to_result ~none:(Error.Private_endpoint Missing_target) config.target
  in
  let* subnet_id =
    Option.to_result ~none:(Error.Private_endpoint Missing_subnet) config.subnet
  in
  let state = { endpoint_name; target_id; group_id; subnet_id; config } in
  Ok (Resource.make ~id:(endpoint_id endpoint_name) state (emit state))

let to_arm_resources t = Resource.to_arm_resources t
