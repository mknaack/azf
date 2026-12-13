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
    | P0v3
    | P1v3
    | P2v3
    | P3v3
    | P1mv3
    | P2mv3
    | P3mv3
    | P4mv3
    | P5mv3
    | P0v4
    | P1v4
    | P2v4
    | P3v4
    | P1mv4
    | P2mv4
    | P3mv4
    | P4mv4
    | P5mv4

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
    | P0v3 -> "P0v3"
    | P1v3 -> "P1v3"
    | P2v3 -> "P2v3"
    | P3v3 -> "P3v3"
    | P1mv3 -> "P1mv3"
    | P2mv3 -> "P2mv3"
    | P3mv3 -> "P3mv3"
    | P4mv3 -> "P4mv3"
    | P5mv3 -> "P5mv3"
    | P0v4 -> "P0v4"
    | P1v4 -> "P1v4"
    | P2v4 -> "P2v4"
    | P3v4 -> "P3v4"
    | P1mv4 -> "P1mv4"
    | P2mv4 -> "P2mv4"
    | P3mv4 -> "P3mv4"
    | P4mv4 -> "P4mv4"
    | P5mv4 -> "P5mv4"

  let tier = function
    | F1 -> "Free"
    | D1 -> "Shared"
    | B1 | B2 | B3 -> "Basic"
    | S1 | S2 | S3 -> "Standard"
    | P1v2 | P2v2 | P3v2 -> "PremiumV2"
    | P0v3 -> "Premium0V3"
    | P1v3 | P2v3 | P3v3 -> "PremiumV3"
    | P1mv3 | P2mv3 | P3mv3 | P4mv3 | P5mv3 -> "PremiumMV3"
    | P0v4 -> "Premium0V4"
    | P1v4 | P2v4 | P3v4 -> "PremiumV4"
    | P1mv4 | P2mv4 | P3mv4 | P4mv4 | P5mv4 -> "PremiumMV4"

  let family = function
    | F1 -> "F"
    | D1 -> "D"
    | B1 | B2 | B3 -> "B"
    | S1 | S2 | S3 -> "S"
    | P1v2 | P2v2 | P3v2 -> "Pv2"
    | P0v3 | P1v3 | P2v3 | P3v3 -> "Pv3"
    | P1mv3 | P2mv3 | P3mv3 | P4mv3 | P5mv3 -> "Pmv3"
    | P0v4 | P1v4 | P2v4 | P3v4 -> "Pv4"
    | P1mv4 | P2mv4 | P3mv4 | P4mv4 | P5mv4 -> "Pmv4"

  let is_premium = function
    | F1 | D1 | B1 | B2 | B3 | S1 | S2 | S3 -> false
    | P1v2 | P2v2 | P3v2 | P0v3 | P1v3 | P2v3 | P3v3 | P1mv3 | P2mv3 | P3mv3
    | P4mv3 | P5mv3 | P0v4 | P1v4 | P2v4 | P3v4 | P1mv4 | P2mv4 | P3mv4 | P4mv4
    | P5mv4 ->
        true
end

module Worker_size = struct
  type t = Small | Medium | Large

  let to_id = function Small -> 0 | Medium -> 1 | Large -> 2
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
  zone_redundant : bool option;
  per_site_scaling : bool option;
  elastic_scale : bool option;
  maximum_elastic_worker_count : int option;
  target_worker_count : int option;
  target_worker_size : Worker_size.t option;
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
    zone_redundant = None;
    per_site_scaling = None;
    elastic_scale = None;
    maximum_elastic_worker_count = None;
    target_worker_count = None;
    target_worker_size = None;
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
let zone_redundant b c = { c with zone_redundant = Some b }
let per_site_scaling b c = { c with per_site_scaling = Some b }
let elastic_scale b c = { c with elastic_scale = Some b }

let maximum_elastic_worker_count n c =
  { c with maximum_elastic_worker_count = Some n }

let target_worker_count n c = { c with target_worker_count = Some n }
let target_worker_size s c = { c with target_worker_size = Some s }
let resource_id t = Resource_id.of_name ~type_name (Resource.state t).farm_name
let is_linux t = (Resource.state t).config.os = Os.Linux
let plan_sku t = (Resource.state t).config.sku

type properties = {
  reserved : bool;
  zone_redundant : bool option; [@key "zoneRedundant"] [@yojson.option]
  per_site_scaling : bool option; [@key "perSiteScaling"] [@yojson.option]
  elastic_scale_enabled : bool option;
      [@key "elasticScaleEnabled"] [@yojson.option]
  maximum_elastic_worker_count : int option;
      [@key "maximumElasticWorkerCount"] [@yojson.option]
  target_worker_count : int option; [@key "targetWorkerCount"] [@yojson.option]
  target_worker_size_id : int option;
      [@key "targetWorkerSizeId"] [@yojson.option]
}
[@@deriving yojson_of]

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
        (Azf.Sku.make ~tier:(Sku.tier c.sku) ~size:(Sku.to_string c.sku)
           ~family:(Sku.family c.sku) ~capacity:c.capacity (Sku.to_string c.sku));
    kind = Some (match c.os with Os.Windows -> "app" | Os.Linux -> "linux");
    depends_on = c.depends_on;
    references = Arm_expression.resource_ids location;
    parameters = Arm_expression.parameters location;
    variables = Arm_expression.variables location;
    properties =
      yojson_of_properties
        {
          reserved = c.os = Os.Linux;
          zone_redundant = c.zone_redundant;
          per_site_scaling = c.per_site_scaling;
          elastic_scale_enabled = c.elastic_scale;
          maximum_elastic_worker_count = c.maximum_elastic_worker_count;
          target_worker_count = c.target_worker_count;
          target_worker_size_id =
            Option.map Worker_size.to_id c.target_worker_size;
        };
  }

let emit state ~location = [ arm_resource state ~location ]

let check_scaling c =
  let error e = Error (Error.Server_farm e) in
  let sku = Sku.to_string c.sku in
  match c with
  | { zone_redundant = Some true; sku = s; _ } when not (Sku.is_premium s) ->
      error (Zone_redundancy_unsupported sku)
  | { zone_redundant = Some true; capacity; _ } when capacity < 2 ->
      error (Zone_redundancy_capacity capacity)
  | { per_site_scaling = Some true; sku = F1 | D1 | B1 | B2 | B3; _ } ->
      error (Per_site_scaling_unsupported sku)
  | { elastic_scale = Some true; sku = s; _ } when not (Sku.is_premium s) ->
      error (Elastic_scale_unsupported sku)
  | { elastic_scale = Some true; maximum_elastic_worker_count = Some n; _ }
    when n > 30 ->
      error (Maximum_elastic_worker_count_too_high n)
  | { maximum_elastic_worker_count = Some n; capacity; _ } when n < capacity ->
      error (Invalid_maximum_elastic_worker_count { maximum = n; capacity })
  | { target_worker_count = Some n; _ } when n < 0 ->
      error (Invalid_target_worker_count n)
  | _ -> Ok ()

let build transformers =
  let config = List.fold_left (fun c f -> f c) default transformers in
  match config.name with
  | None -> Error (Error.Server_farm Missing_name)
  | Some _ when config.capacity < 1 ->
      Error (Error.Server_farm (Invalid_capacity config.capacity))
  | Some name ->
      Result.bind (check_scaling config) (fun () ->
          Result.map
            (fun farm_name ->
              let state = { farm_name; config } in
              Resource.make
                ~id:(Resource_id.of_name ~type_name farm_name)
                state (emit state))
            (Name.check_literal validate_name name))

let to_arm_resource t =
  arm_resource (Resource.state t)
    ~location:Arm_expression.resource_group_location
