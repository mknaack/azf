open Ppx_yojson_conv_lib.Yojson_conv.Primitives
open Azf

module Runtime = struct
  type t =
    | Dotnet of string
    | Node of string
    | Python of string
    | Java of string
    | Php of string
    | Docker of { image : string; tag : string }

  let to_string = function
    | Dotnet v -> "DOTNETCORE|" ^ v
    | Node v -> "NODE|" ^ v
    | Python v -> "PYTHON|" ^ v
    | Java v -> "JAVA|" ^ v
    | Php v -> "PHP|" ^ v
    | Docker { image; tag } -> "DOCKER|" ^ image ^ ":" ^ tag
end

type config = {
  name : Name.t option;
  service_plan : Server_farm.t option;
  https_only : bool;
  always_on : bool;
  runtime : Runtime.t option;
  app_settings : (string * Arm_expression.t) list;
  location : Location.t option;
  tags : (string * string) list;
  depends_on : Resource_id.t list;
  condition : Arm_expression.t option;
  identity : Identity.t option;
  acr_use_managed_identity : bool option;
  vnet_subnet : Resource_id.t option;
  vnet_route_all : bool option;
  vnet_image_pull : bool option;
  vnet_content_share : bool option;
  public_network_access : Network_access.t option;
}

type state = { app_name : Name.t; plan : Server_farm.t; config : config }
type t = state Resource.t

let type_name = "Microsoft.Web/sites"
let api_version = "2022-09-01"

let default =
  {
    name = None;
    service_plan = None;
    https_only = true;
    always_on = false;
    runtime = None;
    app_settings = [];
    location = None;
    tags = [];
    depends_on = [];
    condition = None;
    identity = None;
    acr_use_managed_identity = None;
    vnet_subnet = None;
    vnet_route_all = None;
    vnet_image_pull = None;
    vnet_content_share = None;
    public_network_access = None;
  }

let is_name_char = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' -> true
  | _ -> false

let validate_name name =
  let length = String.length name in
  if
    length >= 2 && length <= 60
    && String.for_all is_name_char name
    && name.[0] <> '-'
    && name.[length - 1] <> '-'
  then Ok name
  else Error (Error.Web_app (Invalid_name name))

let ( let* ) = Result.bind

let check_runtime plan = function
  | Some (Runtime.Python version) when not (Server_farm.is_linux plan) ->
      Error (Error.Web_app (Python_requires_linux version))
  | Some (Runtime.Docker { image; tag }) when not (Server_farm.is_linux plan) ->
      Error (Error.Web_app (Docker_requires_linux (image ^ ":" ^ tag)))
  | _ -> Ok ()

let check_vnet_integration plan c =
  match (c.vnet_subnet, Server_farm.plan_sku plan) with
  | Some _, ((F1 | D1) as sku) ->
      Error
        (Error.Web_app
           (Vnet_integration_requires_basic (Server_farm.Sku.to_string sku)))
  | _ -> Ok ()

let name name c = { c with name = Some (Name.Literal name) }
let name_of name c = { c with name = Some name }
let service_plan plan c = { c with service_plan = Some plan }
let https_only https_only c = { c with https_only }
let always_on always_on c = { c with always_on }
let runtime runtime c = { c with runtime = Some runtime }

let add_settings settings c =
  let replaced (key, _) = List.mem_assoc key settings in
  {
    c with
    app_settings = List.filter (Fun.negate replaced) c.app_settings @ settings;
  }

let add_setting key value = add_settings [ (key, value) ]

let add_secret_setting key =
  add_setting key (Parameter (Parameter.secure_string key))

let app_insights ai =
  add_setting "APPLICATIONINSIGHTS_CONNECTION_STRING"
    (App_insights.connection_string ai)

let location location c = { c with location = Some location }
let add_tags tags c = { c with tags = c.tags @ tags }
let add_tag key value = add_tags [ (key, value) ]
let depends_on id c = { c with depends_on = c.depends_on @ [ id ] }
let condition e c = { c with condition = Some e }
let identity i c = { c with identity = Some i }

let docker_registry ?username ?password url =
  add_settings
    (("DOCKER_REGISTRY_SERVER_URL", Arm_expression.String url)
     :: Option.to_list
          (Option.map
             (fun u -> ("DOCKER_REGISTRY_SERVER_USERNAME", u))
             username)
    @ Option.to_list
        (Option.map (fun p -> ("DOCKER_REGISTRY_SERVER_PASSWORD", p)) password)
    )

let acr_use_managed_identity b c = { c with acr_use_managed_identity = Some b }
let vnet_integration subnet c = { c with vnet_subnet = Some subnet }
let vnet_route_all b c = { c with vnet_route_all = Some b }
let vnet_image_pull b c = { c with vnet_image_pull = Some b }
let vnet_content_share b c = { c with vnet_content_share = Some b }

let public_network_access access c =
  { c with public_network_access = Some access }

let resource_id t = Resource_id.of_name ~type_name (Resource.state t).app_name

let default_host_name t =
  Arm_expression.Property (Reference (resource_id t), "defaultHostName")

type app_setting = { name : string; value : Arm_expression.t }
[@@deriving yojson_of]

type site_config = {
  always_on : bool; [@key "alwaysOn"]
  linux_fx_version : string option; [@key "linuxFxVersion"] [@yojson.option]
  net_framework_version : string option;
      [@key "netFrameworkVersion"] [@yojson.option]
  node_version : string option; [@key "nodeVersion"] [@yojson.option]
  php_version : string option; [@key "phpVersion"] [@yojson.option]
  java_version : string option; [@key "javaVersion"] [@yojson.option]
  java_container : string option; [@key "javaContainer"] [@yojson.option]
  java_container_version : string option;
      [@key "javaContainerVersion"] [@yojson.option]
  min_tls_version : string; [@key "minTlsVersion"]
  acr_use_managed_identity_creds : bool option;
      [@key "acrUseManagedIdentityCreds"] [@yojson.option]
  vnet_route_all_enabled : bool option;
      [@key "vnetRouteAllEnabled"] [@yojson.option]
  app_settings : app_setting list;
      [@key "appSettings"] [@yojson_drop_if List.is_empty]
}
[@@deriving yojson_of]

type properties = {
  server_farm_id : Arm_expression.t; [@key "serverFarmId"]
  https_only : bool; [@key "httpsOnly"]
  public_network_access : string option;
      [@key "publicNetworkAccess"] [@yojson.option]
  virtual_network_subnet_id : Arm_expression.t option;
      [@key "virtualNetworkSubnetId"] [@yojson.option]
  vnet_image_pull_enabled : bool option;
      [@key "vnetImagePullEnabled"] [@yojson.option]
  vnet_content_share_enabled : bool option;
      [@key "vnetContentShareEnabled"] [@yojson.option]
  site_config : site_config; [@key "siteConfig"]
}
[@@deriving yojson_of]

let site_config ~linux ~always_on ~app_settings ~acr_use_managed_identity
    ~vnet_route_all runtime =
  let none =
    {
      always_on;
      linux_fx_version = None;
      net_framework_version = None;
      node_version = None;
      php_version = None;
      java_version = None;
      java_container = None;
      java_container_version = None;
      min_tls_version = "1.2";
      acr_use_managed_identity_creds = acr_use_managed_identity;
      vnet_route_all_enabled = vnet_route_all;
      app_settings;
    }
  in
  match runtime with
  | None -> none
  | Some runtime when linux ->
      { none with linux_fx_version = Some (Runtime.to_string runtime) }
  | Some (Runtime.Dotnet v) -> { none with net_framework_version = Some v }
  | Some (Runtime.Node v) -> { none with node_version = Some v }
  | Some (Runtime.Php v) -> { none with php_version = Some v }
  | Some (Runtime.Java v) ->
      {
        none with
        java_version = Some v;
        java_container = Some "JAVA";
        java_container_version = Some "SE";
      }
  | Some (Runtime.Python _ | Runtime.Docker _) -> none

let arm_resource { app_name; plan; config = c } ~location : Arm_resource.t =
  let location =
    Option.fold ~none:location ~some:Location.to_expression c.location
  in
  let plan_id = Server_farm.resource_id plan in
  let subnet =
    Option.map (fun id -> Arm_expression.Resource_id id) c.vnet_subnet
  in
  let expressions =
    (location :: Resource_id plan_id :: Option.to_list subnet)
    @ List.map snd c.app_settings
  in
  let kind =
    match c.runtime with
    | Some (Runtime.Docker _) -> "app,linux,container"
    | _ -> if Server_farm.is_linux plan then "app,linux" else "app"
  in
  {
    id = Resource_id.of_name ~type_name app_name;
    condition = c.condition;
    identity = c.identity;
    api_version;
    location = Some location;
    tags = c.tags;
    sku = None;
    kind = Some kind;
    depends_on = c.depends_on;
    references = List.concat_map Arm_expression.resource_ids expressions;
    parameters = List.concat_map Arm_expression.parameters expressions;
    variables = List.concat_map Arm_expression.variables expressions;
    properties =
      yojson_of_properties
        {
          server_farm_id = Resource_id plan_id;
          https_only = c.https_only;
          public_network_access =
            Option.map Network_access.to_string c.public_network_access;
          virtual_network_subnet_id = subnet;
          vnet_image_pull_enabled = c.vnet_image_pull;
          vnet_content_share_enabled = c.vnet_content_share;
          site_config =
            site_config
              ~linux:(Server_farm.is_linux plan)
              ~always_on:c.always_on
              ~acr_use_managed_identity:c.acr_use_managed_identity
              ~vnet_route_all:c.vnet_route_all
              ~app_settings:
                (List.map (fun (name, value) -> { name; value }) c.app_settings)
              c.runtime;
        };
  }

let emit state ~location = [ arm_resource state ~location ]

let build transformers =
  let config = List.fold_left (fun c f -> f c) default transformers in
  let* name = Option.to_result ~none:(Error.Web_app Missing_name) config.name in
  let* app_name = Name.check_literal validate_name name in
  let* plan =
    Option.to_result ~none:(Error.Web_app Missing_service_plan)
      config.service_plan
  in
  let* () = check_runtime plan config.runtime in
  let* () = check_vnet_integration plan config in
  let state = { app_name; plan; config } in
  Ok (Resource.make state (emit state))

let to_arm_resource t =
  arm_resource (Resource.state t)
    ~location:Arm_expression.resource_group_location
