open Ppx_yojson_conv_lib.Yojson_conv.Primitives
open Azf

module Log = struct
  type t = Category of string | All_logs | Audit
end

module Metric = struct
  type t = All_metrics | Category of string
end

type config = {
  name : Name.t option;
  target : Resource_id.t option;
  workspace : Resource_id.t option;
  logs : Log.t list;
  metrics : Metric.t list;
  depends_on : Resource_id.t list;
  condition : Arm_expression.t option;
}

type state = {
  setting_name : Name.t;
  target_id : Resource_id.t;
  workspace_id : Resource_id.t;
  config : config;
}

type t = state Resource.t

let type_name = "Microsoft.Insights/diagnosticSettings"
let api_version = "2021-05-01-preview"

let default =
  {
    name = None;
    target = None;
    workspace = None;
    logs = [];
    metrics = [];
    depends_on = [];
    condition = None;
  }

let ( let* ) = Result.bind
let name name c = { c with name = Some (Name.Literal name) }
let name_of name c = { c with name = Some name }
let target id c = { c with target = Some id }
let target_resource r = target (Resource.resource_id r)
let workspace_id id c = { c with workspace = Some id }
let workspace logs = workspace_id (Log_analytics.resource_id logs)
let add_log log c = { c with logs = c.logs @ [ log ] }
let add_metric metric c = { c with metrics = c.metrics @ [ metric ] }
let depends_on id c = { c with depends_on = c.depends_on @ [ id ] }
let condition e c = { c with condition = Some e }

let setting_id s =
  Resource_id.extension ~scope:s.target_id ~type_name s.setting_name

let resource_id t = setting_id (Resource.state t)

type category = {
  category : string option; [@yojson.option]
  category_group : string option; [@key "categoryGroup"] [@yojson.option]
  enabled : bool;
}
[@@deriving yojson_of]

type properties = {
  workspace_id : Arm_expression.t; [@key "workspaceId"]
  logs : category list; [@yojson_drop_if fun l -> l = []]
  metrics : category list; [@yojson_drop_if fun l -> l = []]
}
[@@deriving yojson_of]

let log_category : Log.t -> category = function
  | Category c -> { category = Some c; category_group = None; enabled = true }
  | All_logs ->
      { category = None; category_group = Some "allLogs"; enabled = true }
  | Audit -> { category = None; category_group = Some "audit"; enabled = true }

let metric_category : Metric.t -> category = function
  | All_metrics ->
      { category = Some "AllMetrics"; category_group = None; enabled = true }
  | Category c -> { category = Some c; category_group = None; enabled = true }

let arm_resource s : Arm_resource.t =
  let c = s.config in
  let workspace = Arm_expression.Resource_id s.workspace_id in
  {
    id = setting_id s;
    condition = c.condition;
    identity = None;
    api_version;
    location = None;
    tags = [];
    sku = None;
    kind = None;
    depends_on = c.depends_on;
    references = Arm_expression.resource_ids workspace;
    parameters = Arm_expression.parameters workspace;
    variables = Arm_expression.variables workspace;
    properties =
      yojson_of_properties
        {
          workspace_id = workspace;
          logs = List.map log_category c.logs;
          metrics = List.map metric_category c.metrics;
        };
  }

let build transformers =
  let config = List.fold_left (fun c f -> f c) default transformers in
  let* setting_name =
    Option.to_result ~none:(Error.Diagnostic_settings Missing_name) config.name
  in
  let* target_id =
    Option.to_result ~none:(Error.Diagnostic_settings Missing_target)
      config.target
  in
  let* () =
    if Resource_id.is_external target_id then
      Error (Error.Diagnostic_settings External_target)
    else Ok ()
  in
  let* workspace_id =
    Option.to_result ~none:(Error.Diagnostic_settings Missing_destination)
      config.workspace
  in
  let* () =
    if config.logs = [] && config.metrics = [] then
      Error (Error.Diagnostic_settings Missing_categories)
    else Ok ()
  in
  let is_category : Log.t -> bool = function
    | Category _ -> true
    | All_logs | Audit -> false
  in
  let* () =
    if
      List.exists is_category config.logs
      && List.exists (fun l -> not (is_category l)) config.logs
    then Error (Error.Diagnostic_settings Mixed_log_selection)
    else Ok ()
  in
  let state = { setting_name; target_id; workspace_id; config } in
  Ok
    (Resource.make ~id:(setting_id state) state (fun ~location:_ ->
         [ arm_resource state ]))

let to_arm_resource t = arm_resource (Resource.state t)
