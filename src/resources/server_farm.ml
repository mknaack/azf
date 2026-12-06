open Ppx_yojson_conv_lib.Yojson_conv.Primitives
open Azf

module Sku = struct
  type t =
    | F1
    | D1
    | B1
    | B2
    | B3
    | S1
    | S2
    | S3
    | P1v2
    | P2v2
    | P3v2
    | P1v3
    | P2v3
    | P3v3

  let to_string = function
    | F1 -> "F1"
    | D1 -> "D1"
    | B1 -> "B1"
    | B2 -> "B2"
    | B3 -> "B3"
    | S1 -> "S1"
    | S2 -> "S2"
    | S3 -> "S3"
    | P1v2 -> "P1v2"
    | P2v2 -> "P2v2"
    | P3v2 -> "P3v2"
    | P1v3 -> "P1v3"
    | P2v3 -> "P2v3"
    | P3v3 -> "P3v3"

  let tier = function
    | F1 -> "Free"
    | D1 -> "Shared"
    | B1 | B2 | B3 -> "Basic"
    | S1 | S2 | S3 -> "Standard"
    | P1v2 | P2v2 | P3v2 -> "PremiumV2"
    | P1v3 | P2v3 | P3v3 -> "PremiumV3"
end

module Os = struct
  type t = Windows | Linux

  let to_string = function Windows -> "Windows" | Linux -> "Linux"
end

type config = {
  name : Name.t option;
  sku : Sku.t;
  os : Os.t;
  capacity : int;
  location : Location.t option;
  tags : (string * string) list;
  depends_on : Resource_id.t list;
  condition : Arm_expression.t option;
}

type state = { farm_name : Name.t; config : config }
type t = state Resource.t

let type_name = "Microsoft.Web/serverfarms"
let api_version = "2022-09-01"

let default =
  {
    name = None;
    sku = Sku.F1;
    os = Os.Windows;
    capacity = 1;
    location = None;
    tags = [];
    depends_on = [];
    condition = None;
  }

let is_name_char = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' -> true
  | _ -> false

let validate_name name =
  let length = String.length name in
  if length >= 1 && length <= 60 && String.for_all is_name_char name then
    Ok name
  else Error (Error.Server_farm (Invalid_name name))

let name name c = { c with name = Some (Name.Literal name) }
let name_of name c = { c with name = Some name }
let sku sku c = { c with sku }
let os os c = { c with os }
let capacity capacity c = { c with capacity }
let location location c = { c with location = Some location }
let add_tags tags c = { c with tags = c.tags @ tags }
let add_tag key value = add_tags [ (key, value) ]
let depends_on id c = { c with depends_on = c.depends_on @ [ id ] }
let condition e c = { c with condition = Some e }
let resource_id t = Resource_id.of_name ~type_name (Resource.state t).farm_name
let is_linux t = (Resource.state t).config.os = Os.Linux
let plan_sku t = (Resource.state t).config.sku

type properties = { reserved : bool } [@@deriving yojson_of]

let arm_resource { farm_name; config = c } ~location : Arm_resource.t =
  let location =
    Option.fold ~none:location ~some:Location.to_expression c.location
  in
  {
    id = Resource_id.of_name ~type_name farm_name;
    condition = c.condition;
    identity = None;
    api_version;
    location = Some location;
    tags = c.tags;
    sku =
      Some
        (Azf.Sku.make ~tier:(Sku.tier c.sku) ~capacity:c.capacity
           (Sku.to_string c.sku));
    kind = Some (match c.os with Os.Windows -> "app" | Os.Linux -> "linux");
    depends_on = c.depends_on;
    references = Arm_expression.resource_ids location;
    parameters = Arm_expression.parameters location;
    variables = Arm_expression.variables location;
    properties = yojson_of_properties { reserved = c.os = Os.Linux };
  }

let emit state ~location = [ arm_resource state ~location ]

let build transformers =
  let config = List.fold_left (fun c f -> f c) default transformers in
  match config.name with
  | None -> Error (Error.Server_farm Missing_name)
  | Some _ when config.capacity < 1 ->
      Error (Error.Server_farm (Invalid_capacity config.capacity))
  | Some name ->
      Result.map
        (fun farm_name ->
          let state = { farm_name; config } in
          Resource.make state (emit state))
        (Name.check_literal validate_name name)

let to_arm_resource t =
  arm_resource (Resource.state t)
    ~location:Arm_expression.resource_group_location
