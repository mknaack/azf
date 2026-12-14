open Azf

let ( let* ) = Result.bind

type location_mode = Default | Explicit of Location.t | Omitted

type config = {
  type_name : string option;
  api_version : string option;
  name : Name.t option;
  parent : Resource_id.t option;
  scope : Resource_id.t option;
  location : location_mode;
  kind : string option;
  sku : Sku.t option;
  identity : Identity.t option;
  condition : Arm_expression.t option;
  tags : (string * string) list;
  depends_on : Resource_id.t list;
  properties : (string * Arm_value.t) list;
}

type t = unit Resource.t

let default =
  {
    type_name = None;
    api_version = None;
    name = None;
    parent = None;
    scope = None;
    location = Default;
    kind = None;
    sku = None;
    identity = None;
    condition = None;
    tags = [];
    depends_on = [];
    properties = [];
  }

let type_name s c = { c with type_name = Some s }
let api_version s c = { c with api_version = Some s }
let name s c = { c with name = Some (Literal s) }
let name_expr n c = { c with name = Some n }
let parent_id id c = { c with parent = Some id }
let parent r = parent_id (Resource.resource_id r)
let scope_id id c = { c with scope = Some id }
let scope r = scope_id (Resource.resource_id r)
let location loc c = { c with location = Explicit loc }
let no_location c = { c with location = Omitted }
let kind k c = { c with kind = Some k }
let sku s c = { c with sku = Some s }
let identity i c = { c with identity = Some i }
let condition e c = { c with condition = Some e }
let add_tags tags c = { c with tags = c.tags @ tags }
let add_tag key value = add_tags [ (key, value) ]
let depends_on_id id c = { c with depends_on = c.depends_on @ [ id ] }
let depends_on r = depends_on_id (Resource.resource_id r)
let properties fields c = { c with properties = fields }

let add_property key value c =
  { c with properties = c.properties @ [ (key, value) ] }

let error e = Error (Error.Custom_resource e)

let require_non_empty err = function
  | Some s when s <> "" -> Ok s
  | _ -> error err

let build transforms =
  let c = List.fold_left (fun c f -> f c) default transforms in
  let* type_name = require_non_empty Missing_type_name c.type_name in
  let* api_version = require_non_empty Missing_api_version c.api_version in
  let* name =
    match c.name with
    | None | Some (Literal "") -> error Missing_name
    | Some n -> Ok n
  in
  let* id =
    match (c.parent, c.scope) with
    | Some _, Some _ -> error Parent_and_scope
    | Some parent, None ->
        if Resource_id.is_external parent then error External_parent
        else Ok (Resource_id.child parent ~type_name name)
    | None, Some scope ->
        if Resource_id.is_external scope then error External_scope
        else Ok (Resource_id.extension ~scope ~type_name name)
    | None, None -> Ok (Resource_id.of_name ~type_name name)
  in
  let props = Arm_value.Object c.properties in
  let properties = Arm_value.yojson_of_t props in
  let prop_references =
    Option.to_list c.parent @ Arm_value.resource_ids props
  in
  let prop_parameters = Arm_value.parameters props in
  let prop_variables = Arm_value.variables props in
  let emit ~location =
    let loc =
      match c.location with
      | Explicit l -> Some (Location.to_expression l)
      | Omitted -> None
      | Default -> (
          match (c.parent, c.scope) with
          | None, None -> Some location
          | _ -> None)
    in
    let loc_list = Option.to_list loc in
    [
      Arm_resource.
        {
          id;
          condition = c.condition;
          identity = c.identity;
          api_version;
          location = loc;
          tags = c.tags;
          sku = c.sku;
          kind = c.kind;
          depends_on = c.depends_on;
          references =
            prop_references
            @ List.concat_map Arm_expression.resource_ids loc_list;
          parameters =
            prop_parameters @ List.concat_map Arm_expression.parameters loc_list;
          variables =
            prop_variables @ List.concat_map Arm_expression.variables loc_list;
          properties;
        };
    ]
  in
  Ok (Resource.make ~id () emit)

let resource_id = Resource.resource_id
