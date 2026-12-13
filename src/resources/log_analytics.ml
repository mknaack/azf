open Ppx_yojson_conv_lib.Yojson_conv.Primitives
open Azf

type config = {
  name : Name.t option;
  retention_days : int;
  daily_cap_gb : float option;
  location : Location.t option;
  tags : (string * string) list;
  depends_on : Resource_id.t list;
  condition : Arm_expression.t option;
}

type state = { workspace_name : Name.t; config : config }
type t = state Resource.t

let type_name = "Microsoft.OperationalInsights/workspaces"
let api_version = "2023-09-01"

let default =
  {
    name = None;
    retention_days = 30;
    daily_cap_gb = None;
    location = None;
    tags = [];
    depends_on = [];
    condition = None;
  }

let is_alphanumeric = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> true
  | _ -> false

let length_is_ok name = String.length name >= 4 && String.length name <= 63

let has_only_valid_chars name =
  String.for_all (fun ch -> is_alphanumeric ch || ch = '-') name

let starts_and_ends_alphanumeric name =
  is_alphanumeric name.[0] && is_alphanumeric name.[String.length name - 1]

let validate_name name =
  if
    length_is_ok name && has_only_valid_chars name
    && starts_and_ends_alphanumeric name
  then Ok name
  else Error (Error.Log_analytics (Invalid_name name))

let validate_retention days =
  if days >= 30 && days <= 730 then Ok days
  else Error (Error.Log_analytics (Invalid_retention days))

let validate_daily_cap = function
  | Some gb when not (Float.is_finite gb && gb > 0.) ->
      Error (Error.Log_analytics (Invalid_daily_cap gb))
  | _ -> Ok ()

let ( let* ) = Result.bind
let name name c = { c with name = Some (Name.Literal name) }
let name_of name c = { c with name = Some name }
let retention_days retention_days c = { c with retention_days }
let daily_cap_gb gb c = { c with daily_cap_gb = Some gb }
let location location c = { c with location = Some location }
let add_tags tags c = { c with tags = c.tags @ tags }
let add_tag key value = add_tags [ (key, value) ]
let depends_on id c = { c with depends_on = c.depends_on @ [ id ] }
let condition e c = { c with condition = Some e }

let resource_id t =
  Resource_id.of_name ~type_name (Resource.state t).workspace_name

let customer_id t =
  Arm_expression.Property (Reference (resource_id t), "customerId")

type sku = { name : string } [@@deriving yojson_of]

type workspace_capping = { daily_quota_gb : float [@key "dailyQuotaGb"] }
[@@deriving yojson_of]

type properties = {
  sku : sku;
  retention_in_days : int; [@key "retentionInDays"]
  workspace_capping : workspace_capping option;
      [@key "workspaceCapping"] [@yojson.option]
}
[@@deriving yojson_of]

let arm_resource { workspace_name; config = c } ~location : Arm_resource.t =
  let location =
    Option.fold ~none:location ~some:Location.to_expression c.location
  in
  {
    id = Resource_id.of_name ~type_name workspace_name;
    condition = c.condition;
    identity = None;
    api_version;
    location = Some location;
    tags = c.tags;
    sku = None;
    kind = None;
    depends_on = c.depends_on;
    references = Arm_expression.resource_ids location;
    parameters = Arm_expression.parameters location;
    variables = Arm_expression.variables location;
    properties =
      yojson_of_properties
        {
          sku = { name = "PerGB2018" };
          retention_in_days = c.retention_days;
          workspace_capping =
            Option.map (fun daily_quota_gb -> { daily_quota_gb }) c.daily_cap_gb;
        };
  }

let emit state ~location = [ arm_resource state ~location ]

let build transformers =
  let config = List.fold_left (fun c f -> f c) default transformers in
  let* name =
    Option.to_result ~none:(Error.Log_analytics Missing_name) config.name
  in
  let* workspace_name = Name.check_literal validate_name name in
  let* _ = validate_retention config.retention_days in
  let* () = validate_daily_cap config.daily_cap_gb in
  let state = { workspace_name; config } in
  Ok
    (Resource.make
       ~id:(Resource_id.of_name ~type_name workspace_name)
       state (emit state))

let to_arm_resource t =
  arm_resource (Resource.state t)
    ~location:Arm_expression.resource_group_location
