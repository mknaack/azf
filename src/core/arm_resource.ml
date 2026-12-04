open Ppx_yojson_conv_lib.Yojson_conv.Primitives

type json = Yojson.Safe.t

let yojson_of_json json = json

type tags = (string * string) list

let yojson_of_tags tags =
  `Assoc (List.map (fun (key, value) -> (key, `String value)) tags)

type dependency = Resource_id.t

let yojson_of_dependency id = Arm_expression.(yojson_of_t (Resource_id id))
let is_empty = function [] -> true | _ :: _ -> false

type t = {
  id : Resource_id.t;
  condition : Arm_expression.t option;
  scope : Resource_id.t option;
  identity : Identity.t option;
  api_version : string;
  location : Arm_expression.t option;
  tags : tags;
  sku : Sku.t option;
  kind : string option;
  depends_on : dependency list;
  references : Resource_id.t list;
  parameters : Parameter.t list;
  variables : Variable.t list;
  properties : json;
}

type template_resource = {
  condition : Arm_expression.t option; [@yojson.option]
  type_name : string; [@key "type"]
  api_version : string; [@key "apiVersion"]
  name : Arm_expression.t;
  scope : Arm_expression.t option; [@yojson.option]
  location : Arm_expression.t option; [@yojson.option]
  tags : tags; [@yojson_drop_if is_empty]
  sku : Sku.t option; [@yojson.option]
  kind : string option; [@yojson.option]
  identity : json option; [@yojson.option]
  depends_on : dependency list; [@key "dependsOn"] [@yojson_drop_if is_empty]
  properties : json;
}
[@@deriving yojson_of]

let yojson_of_t (t : t) =
  yojson_of_template_resource
    {
      condition = t.condition;
      type_name = Resource_id.type_name t.id;
      api_version = t.api_version;
      name = Arm_expression.of_name (Resource_id.name t.id);
      scope =
        Option.map
          (fun scope -> Arm_expression.of_name (Resource_id.relative scope))
          t.scope;
      location = t.location;
      tags = t.tags;
      sku = t.sku;
      kind = t.kind;
      identity =
        Option.map
          (Identity.yojson_of_t ~resource_type:(Resource_id.type_name t.id))
          t.identity;
      depends_on = t.depends_on;
      properties = t.properties;
    }

let resource_id (t : t) = t.id

let implicit_references (t : t) =
  Option.to_list t.scope
  @ Option.fold ~none:[] ~some:Identity.resource_ids t.identity
  @ Option.fold ~none:[] ~some:Arm_expression.resource_ids t.condition

let expressions (t : t) =
  Option.to_list t.condition
  @ List.map
      (fun id -> Arm_expression.Resource_id id)
      ((t.id :: t.depends_on) @ Option.to_list t.scope
      @ Option.fold ~none:[] ~some:Identity.resource_ids t.identity)

let to_string t = Yojson.Safe.pretty_to_string (yojson_of_t t)
