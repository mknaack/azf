open Ppx_yojson_conv_lib.Yojson_conv.Primitives
open Azf

type config = {
  name : Name.t option;
  workspace : Log_analytics.t option;
  sampling_percentage : float option;
  disable_ip_masking : bool;
  location : Location.t option;
  tags : (string * string) list;
  depends_on : Resource_id.t list;
  condition : Arm_expression.t option;
}

type state = {
  component_name : Name.t;
  workspace : Log_analytics.t;
  config : config;
}

type t = state Resource.t

let type_name = "Microsoft.Insights/components"
let api_version = "2020-02-02"

let default =
  {
    name = None;
    workspace = None;
    sampling_percentage = None;
    disable_ip_masking = false;
    location = None;
    tags = [];
    depends_on = [];
    condition = None;
  }

let is_invalid_char = function
  | '%' | '&' | '\\' | '?' | '/' -> true
  | ch -> Char.code ch < 32

let length_is_ok name = String.length name >= 1 && String.length name <= 260
let has_no_invalid_chars name = not (String.exists is_invalid_char name)

let does_not_end_with_space_or_dot name =
  not (String.ends_with ~suffix:" " name || String.ends_with ~suffix:"." name)

let validate_name name =
  if
    length_is_ok name && has_no_invalid_chars name
    && does_not_end_with_space_or_dot name
  then Ok name
  else Error (Error.App_insights (Invalid_name name))

let validate_sampling = function
  | Some p when not (p > 0. && p <= 100.) ->
      Error (Error.App_insights (Invalid_sampling_percentage p))
  | _ -> Ok ()

let name name c = { c with name = Some (Name.Literal name) }
let name_of name c = { c with name = Some name }
let workspace workspace (c : config) = { c with workspace = Some workspace }
let sampling_percentage p c = { c with sampling_percentage = Some p }

let disable_ip_masking disable_ip_masking (c : config) =
  { c with disable_ip_masking }

let location location c = { c with location = Some location }
let add_tags tags c = { c with tags = c.tags @ tags }
let add_tag key value = add_tags [ (key, value) ]
let depends_on id c = { c with depends_on = c.depends_on @ [ id ] }
let condition e c = { c with condition = Some e }

let resource_id t =
  Resource_id.of_name ~type_name (Resource.state t).component_name

let property t name = Arm_expression.Property (Reference (resource_id t), name)
let instrumentation_key t = property t "InstrumentationKey"
let connection_string t = property t "ConnectionString"

type properties = {
  application_type : string; [@key "Application_Type"]
  workspace_resource_id : Arm_expression.t; [@key "WorkspaceResourceId"]
  ingestion_mode : string; [@key "IngestionMode"]
  disable_ip_masking : bool; [@key "DisableIpMasking"]
  sampling_percentage : float option;
      [@key "SamplingPercentage"] [@yojson.option]
}
[@@deriving yojson_of]

let arm_resource { component_name; workspace; config = c } ~location :
    Arm_resource.t =
  let location =
    Option.fold ~none:location ~some:Location.to_expression c.location
  in
  let workspace_id =
    Arm_expression.Resource_id (Log_analytics.resource_id workspace)
  in
  let expressions = [ location; workspace_id ] in
  {
    id = Resource_id.of_name ~type_name component_name;
    condition = c.condition;
    identity = None;
    api_version;
    location = Some location;
    tags = c.tags;
    sku = None;
    kind = Some "web";
    depends_on = c.depends_on;
    references = List.concat_map Arm_expression.resource_ids expressions;
    parameters = List.concat_map Arm_expression.parameters expressions;
    variables = List.concat_map Arm_expression.variables expressions;
    properties =
      yojson_of_properties
        {
          application_type = "web";
          workspace_resource_id = workspace_id;
          ingestion_mode = "LogAnalytics";
          disable_ip_masking = c.disable_ip_masking;
          sampling_percentage = c.sampling_percentage;
        };
  }

let emit state ~location = [ arm_resource state ~location ]
let ( let* ) = Result.bind

let build transformers =
  let config = List.fold_left (fun c f -> f c) default transformers in
  let* name =
    Option.to_result ~none:(Error.App_insights Missing_name) config.name
  in
  let* component_name = Name.check_literal validate_name name in
  let* workspace =
    Option.to_result ~none:(Error.App_insights Missing_workspace)
      config.workspace
  in
  let* () = validate_sampling config.sampling_percentage in
  let state = { component_name; workspace; config } in
  Ok
    (Resource.make
       ~id:(Resource_id.of_name ~type_name component_name)
       state (emit state))

let to_arm_resource t =
  arm_resource (Resource.state t)
    ~location:Arm_expression.resource_group_location
