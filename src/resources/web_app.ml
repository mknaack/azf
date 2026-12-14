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

module Ftps_state = struct
  type t = All_allowed | Ftps_only | Disabled

  let to_string = function
    | All_allowed -> "AllAllowed"
    | Ftps_only -> "FtpsOnly"
    | Disabled -> "Disabled"
end

module Tls_version = struct
  type t = Tls_1_0 | Tls_1_1 | Tls_1_2 | Tls_1_3

  let to_string = function
    | Tls_1_0 -> "1.0"
    | Tls_1_1 -> "1.1"
    | Tls_1_2 -> "1.2"
    | Tls_1_3 -> "1.3"
end

module Client_cert_mode = struct
  type t = Required | Optional | Optional_interactive_user

  let to_string = function
    | Required -> "Required"
    | Optional -> "Optional"
    | Optional_interactive_user -> "OptionalInteractiveUser"
end

module Ip_restriction = struct
  type action = Allow | Deny

  type source =
    | Ip_address of string
    | Service_tag of string
    | Subnet of Resource_id.t

  type t = { name : string; priority : int; action : action; source : source }
end

module Virtual_application = struct
  type t = { virtual_path : string; physical_path : string; preload : bool }
end

type cors = { allowed_origins : string list; support_credentials : bool }

module Auth = struct
  type unauthenticated_action =
    | Redirect_to_login_page
    | Return_401
    | Return_403
    | Allow_anonymous

  type azure_ad = {
    client_id : Arm_expression.t;
    client_secret_setting_name : string option;
    client_secret_value : Arm_expression.t option;
    tenant_id : Arm_expression.t;
    allowed_audiences : Arm_expression.t list;
  }

  type provider = Azure_ad of azure_ad

  type t = {
    provider : provider;
    unauthenticated_action : unauthenticated_action;
    token_store : bool;
    condition : Arm_expression.t option;
  }

  let azure_ad ?secret_setting ?client_secret_setting_name
      ?(tenant_id = Arm_expression.tenant_id) ?(allowed_audiences = [])
      ?(unauthenticated_action = Redirect_to_login_page) ?(token_store = true)
      client_id =
    let client_secret_setting_name, client_secret_value =
      match secret_setting with
      | Some name -> (Some name, Some (Arm_expression.secure_string_param name))
      | None -> (client_secret_setting_name, None)
    in
    {
      provider =
        Azure_ad
          {
            client_id;
            client_secret_setting_name;
            client_secret_value;
            tenant_id;
            allowed_audiences;
          };
      unauthenticated_action;
      token_store;
      condition = None;
    }

  let when_ cond t =
    let condition =
      match t.condition with
      | Some prev -> Some (Arm_expression.Call ("and", [ prev; cond ]))
      | None -> Some cond
    in
    { t with condition }
end

module Custom_domain = struct
  type ssl = No_ssl | Sni of Arm_expression.t
  type t = { host_name : string; ssl : ssl }
end

type publishing_credentials = { ftp : bool; scm : bool }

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
  cors : cors option;
  ftps_state : Ftps_state.t option;
  min_tls_version : Tls_version.t;
  http20_enabled : bool option;
  health_check_path : string option;
  client_affinity : bool option;
  client_cert_mode : Client_cert_mode.t option;
  ip_restrictions : Ip_restriction.t list;
  scm_ip_restrictions : Ip_restriction.t list;
  virtual_applications : Virtual_application.t list;
  key_vault_reference_identity : Resource_id.t option;
  auth : Auth.t option;
  basic_publishing_credentials : publishing_credentials option;
  custom_domains : Custom_domain.t list;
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
    cors = None;
    ftps_state = None;
    min_tls_version = Tls_1_2;
    http20_enabled = None;
    health_check_path = None;
    client_affinity = None;
    client_cert_mode = None;
    ip_restrictions = [];
    scm_ip_restrictions = [];
    virtual_applications = [];
    key_vault_reference_identity = None;
    auth = None;
    basic_publishing_credentials = None;
    custom_domains = [];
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

let check_virtual_applications c =
  let is_root (v : Virtual_application.t) = v.virtual_path = "/" in
  match c.virtual_applications with
  | [] -> Ok ()
  | apps when List.exists is_root apps -> Ok ()
  | _ -> Error (Error.Web_app Missing_root_virtual_application)

let check_auth c =
  match c.auth with
  | Some { provider = Azure_ad { client_secret_setting_name = Some s; _ }; _ }
    when not (List.mem_assoc s c.app_settings) ->
      Error (Error.Web_app (Missing_auth_secret_setting s))
  | _ -> Ok ()

let valid_host_name host =
  let valid_label i label =
    let n = String.length label in
    (i = 0 && label = "*")
    || n > 0 && n <= 63
       && String.for_all
            (function
              | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' -> true | _ -> false)
            label
       && label.[0] <> '-'
       && label.[n - 1] <> '-'
  in
  match String.split_on_char '.' host with
  | [] | [ _ ] -> false
  | labels ->
      String.length host <= 253
      && List.for_all Fun.id (List.mapi valid_label labels)

let check_custom_domain_plan plan c =
  let sku = Server_farm.plan_sku plan in
  let has_sni =
    List.exists
      (fun ({ ssl; _ } : Custom_domain.t) ->
        match ssl with Sni _ -> true | No_ssl -> false)
      c.custom_domains
  in
  match (c.custom_domains, sku) with
  | [], _ -> Ok ()
  | _, F1 ->
      Error
        (Error.Web_app
           (Custom_domain_requires_shared (Server_farm.Sku.to_string sku)))
  | _, D1 when has_sni ->
      Error
        (Error.Web_app
           (Ssl_binding_requires_basic (Server_farm.Sku.to_string sku)))
  | _ -> Ok ()

let check_custom_domains c =
  let rec go seen = function
    | [] -> Ok ()
    | ({ host_name; _ } : Custom_domain.t) :: rest ->
        let key = String.lowercase_ascii host_name in
        if not (valid_host_name host_name) then
          Error (Error.Web_app (Invalid_custom_domain host_name))
        else if List.mem key seen then
          Error (Error.Web_app (Duplicate_custom_domain host_name))
        else go (key :: seen) rest
  in
  go [] c.custom_domains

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

let cors ?(support_credentials = false) allowed_origins c =
  { c with cors = Some { allowed_origins; support_credentials } }

let ftps_state s c = { c with ftps_state = Some s }
let min_tls_version v c = { c with min_tls_version = v }
let http20_enabled b c = { c with http20_enabled = Some b }
let health_check_path p c = { c with health_check_path = Some p }
let client_affinity b c = { c with client_affinity = Some b }
let client_cert_mode m c = { c with client_cert_mode = Some m }

let add_ip_restriction r c =
  { c with ip_restrictions = c.ip_restrictions @ [ r ] }

let add_scm_ip_restriction r c =
  { c with scm_ip_restrictions = c.scm_ip_restrictions @ [ r ] }

let add_virtual_application v c =
  { c with virtual_applications = c.virtual_applications @ [ v ] }

let key_vault_reference_identity id c =
  { c with key_vault_reference_identity = Some id }

let auth (a : Auth.t) c =
  let c =
    match a.provider with
    | Azure_ad
        {
          client_secret_setting_name = Some name;
          client_secret_value = Some value;
          _;
        } ->
        add_setting name value c
    | Azure_ad _ -> c
  in
  { c with auth = Some a }

let basic_publishing_credentials ~ftp ~scm c =
  { c with basic_publishing_credentials = Some { ftp; scm } }

let add_custom_domain ?(ssl = Custom_domain.No_ssl) host_name c =
  { c with custom_domains = c.custom_domains @ [ { host_name; ssl } ] }

let resource_id t = Resource_id.of_name ~type_name (Resource.state t).app_name

let default_host_name t =
  Arm_expression.Property (Reference (resource_id t), "defaultHostName")

type app_setting = { name : string; value : Arm_expression.t }
[@@deriving yojson_of]

type cors_json = {
  allowed_origins : string list; [@key "allowedOrigins"]
  support_credentials : bool; [@key "supportCredentials"]
}
[@@deriving yojson_of]

type ip_restriction_json = {
  ip_address : string option; [@key "ipAddress"] [@yojson.option]
  tag : string option; [@yojson.option]
  vnet_subnet_resource_id : Arm_expression.t option;
      [@key "vnetSubnetResourceId"] [@yojson.option]
  action : string;
  priority : int;
  name : string;
}
[@@deriving yojson_of]

let ip_restriction_json ({ name; priority; action; source } : Ip_restriction.t)
    =
  let action = match action with Allow -> "Allow" | Deny -> "Deny" in
  let none =
    {
      ip_address = None;
      tag = None;
      vnet_subnet_resource_id = None;
      action;
      priority;
      name;
    }
  in
  match source with
  | Ip_address ip -> { none with ip_address = Some ip }
  | Service_tag tag ->
      { none with ip_address = Some tag; tag = Some "ServiceTag" }
  | Subnet id -> { none with vnet_subnet_resource_id = Some (Resource_id id) }

type virtual_application_json = {
  virtual_path : string; [@key "virtualPath"]
  physical_path : string; [@key "physicalPath"]
  preload_enabled : bool; [@key "preloadEnabled"]
}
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
  ftps_state : string option; [@key "ftpsState"] [@yojson.option]
  http20_enabled : bool option; [@key "http20Enabled"] [@yojson.option]
  health_check_path : string option; [@key "healthCheckPath"] [@yojson.option]
  cors : cors_json option; [@yojson.option]
  ip_security_restrictions : ip_restriction_json list;
      [@key "ipSecurityRestrictions"] [@yojson_drop_if List.is_empty]
  scm_ip_security_restrictions : ip_restriction_json list;
      [@key "scmIpSecurityRestrictions"] [@yojson_drop_if List.is_empty]
  virtual_applications : virtual_application_json list;
      [@key "virtualApplications"] [@yojson_drop_if List.is_empty]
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
  client_affinity_enabled : bool option;
      [@key "clientAffinityEnabled"] [@yojson.option]
  client_cert_enabled : bool option; [@key "clientCertEnabled"] [@yojson.option]
  client_cert_mode : string option; [@key "clientCertMode"] [@yojson.option]
  key_vault_reference_identity : Arm_expression.t option;
      [@key "keyVaultReferenceIdentity"] [@yojson.option]
  site_config : site_config; [@key "siteConfig"]
}
[@@deriving yojson_of]

let site_config ~linux (c : config) =
  let none =
    {
      always_on = c.always_on;
      linux_fx_version = None;
      net_framework_version = None;
      node_version = None;
      php_version = None;
      java_version = None;
      java_container = None;
      java_container_version = None;
      min_tls_version = Tls_version.to_string c.min_tls_version;
      acr_use_managed_identity_creds = c.acr_use_managed_identity;
      vnet_route_all_enabled = c.vnet_route_all;
      ftps_state = Option.map Ftps_state.to_string c.ftps_state;
      http20_enabled = c.http20_enabled;
      health_check_path = c.health_check_path;
      cors =
        Option.map
          (fun ({ allowed_origins; support_credentials } : cors) ->
            { allowed_origins; support_credentials })
          c.cors;
      ip_security_restrictions = List.map ip_restriction_json c.ip_restrictions;
      scm_ip_security_restrictions =
        List.map ip_restriction_json c.scm_ip_restrictions;
      virtual_applications =
        List.map
          (fun ({ virtual_path; physical_path; preload } :
                 Virtual_application.t) ->
            { virtual_path; physical_path; preload_enabled = preload })
          c.virtual_applications;
      app_settings =
        List.map (fun (name, value) -> { name; value }) c.app_settings;
    }
  in
  match c.runtime with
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
  let restriction_subnets =
    List.filter_map
      (fun (r : Ip_restriction.t) ->
        match r.source with
        | Subnet id -> Some (Arm_expression.Resource_id id)
        | Ip_address _ | Service_tag _ -> None)
      (c.ip_restrictions @ c.scm_ip_restrictions)
  in
  let key_vault_identity =
    Option.map
      (fun id -> Arm_expression.Resource_id id)
      c.key_vault_reference_identity
  in
  let expressions =
    (location :: Resource_id plan_id :: Option.to_list subnet)
    @ Option.to_list key_vault_identity
    @ restriction_subnets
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
          client_affinity_enabled = c.client_affinity;
          client_cert_enabled = Option.map (fun _ -> true) c.client_cert_mode;
          client_cert_mode =
            Option.map Client_cert_mode.to_string c.client_cert_mode;
          key_vault_reference_identity = key_vault_identity;
          site_config = site_config ~linux:(Server_farm.is_linux plan) c;
        };
  }

type auth_registration = {
  open_id_issuer : Arm_expression.t; [@key "openIdIssuer"]
  client_id : Arm_expression.t; [@key "clientId"]
  client_secret_setting_name : string option;
      [@key "clientSecretSettingName"] [@yojson.option]
}
[@@deriving yojson_of]

type auth_validation = {
  allowed_audiences : Arm_expression.t list;
      [@key "allowedAudiences"] [@yojson_drop_if List.is_empty]
}
[@@deriving yojson_of]

type azure_active_directory = {
  enabled : bool;
  registration : auth_registration;
  validation : auth_validation;
}
[@@deriving yojson_of]

type identity_providers = {
  azure_active_directory : azure_active_directory; [@key "azureActiveDirectory"]
}
[@@deriving yojson_of]

type global_validation = {
  require_authentication : bool; [@key "requireAuthentication"]
  unauthenticated_client_action : string; [@key "unauthenticatedClientAction"]
  redirect_to_provider : string option;
      [@key "redirectToProvider"] [@yojson.option]
}
[@@deriving yojson_of]

type enabled = { enabled : bool } [@@deriving yojson_of]

type login = { token_store : enabled [@key "tokenStore"] }
[@@deriving yojson_of]

type http_settings = { require_https : bool [@key "requireHttps"] }
[@@deriving yojson_of]

type auth_properties = {
  platform : enabled;
  global_validation : global_validation; [@key "globalValidation"]
  identity_providers : identity_providers; [@key "identityProviders"]
  login : login;
  http_settings : http_settings; [@key "httpSettings"]
}
[@@deriving yojson_of]

let auth_properties ~https_only (a : Auth.t) =
  let (Azure_ad ad) = a.provider in
  let open_id_issuer =
    Arm_expression.Concat
      [ String "https://sts.windows.net/"; ad.tenant_id; String "/v2.0" ]
  in
  let props =
    {
      platform = { enabled = true };
      global_validation =
        {
          require_authentication = a.unauthenticated_action <> Allow_anonymous;
          unauthenticated_client_action =
            (match a.unauthenticated_action with
            | Redirect_to_login_page -> "RedirectToLoginPage"
            | Return_401 -> "Return401"
            | Return_403 -> "Return403"
            | Allow_anonymous -> "AllowAnonymous");
          redirect_to_provider =
            (match a.unauthenticated_action with
            | Redirect_to_login_page -> Some "azureactivedirectory"
            | Return_401 | Return_403 | Allow_anonymous -> None);
        };
      identity_providers =
        {
          azure_active_directory =
            {
              enabled = true;
              registration =
                {
                  open_id_issuer;
                  client_id = ad.client_id;
                  client_secret_setting_name = ad.client_secret_setting_name;
                };
              validation = { allowed_audiences = ad.allowed_audiences };
            };
        };
      login = { token_store = { enabled = a.token_store } };
      http_settings = { require_https = https_only };
    }
  in
  ( yojson_of_auth_properties props,
    open_id_issuer :: ad.client_id :: ad.allowed_audiences )

type publishing_policy = { allow : bool } [@@deriving yojson_of]

type host_name_binding = {
  host_name_type : string; [@key "hostNameType"]
  ssl_state : string; [@key "sslState"]
  thumbprint : Arm_expression.t option; [@yojson.option]
}
[@@deriving yojson_of]

let and_condition a b =
  match (a, b) with
  | Some a, Some b -> Some (Arm_expression.Call ("and", [ a; b ]))
  | Some e, None | None, Some e -> Some e
  | None, None -> None

let child_resources { app_name; config = c; _ } =
  let site = Resource_id.of_name ~type_name app_name in
  let child ?condition ?depends_on ?expressions sub_type name properties =
    Child.make
      ?condition:(and_condition c.condition condition)
      ?depends_on ?expressions ~api_version ~parent:site
      (Resource_id.child site
         ~type_name:(type_name ^ "/" ^ sub_type)
         (Literal name))
      properties
  in
  let auth =
    Option.map
      (fun (a : Auth.t) ->
        let properties, expressions =
          auth_properties ~https_only:c.https_only a
        in
        child ?condition:a.condition ~expressions "config" "authsettingsV2"
          properties)
      c.auth
  in
  let publishing =
    match c.basic_publishing_credentials with
    | None -> []
    | Some { ftp; scm } ->
        List.map
          (fun (name, allow) ->
            child "basicPublishingCredentialsPolicies" name
              (yojson_of_publishing_policy { allow }))
          [ ("ftp", ftp); ("scm", scm) ]
  in
  let bindings, _ =
    List.fold_left
      (fun (acc, previous) ({ host_name; ssl } : Custom_domain.t) ->
        let ssl_state, thumbprint =
          match ssl with
          | No_ssl -> ("Disabled", None)
          | Sni thumbprint -> ("SniEnabled", Some thumbprint)
        in
        (* App Service rejects concurrent binding updates on one site. *)
        let binding =
          child ~depends_on:(Option.to_list previous)
            ~expressions:(Option.to_list thumbprint)
            "hostNameBindings" host_name
            (yojson_of_host_name_binding
               { host_name_type = "Verified"; ssl_state; thumbprint })
        in
        (binding :: acc, Some binding.id))
      ([], None) c.custom_domains
  in
  Option.to_list auth @ publishing @ List.rev bindings

let emit state ~location = arm_resource state ~location :: child_resources state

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
  let* () = check_virtual_applications config in
  let* () = check_auth config in
  let* () = check_custom_domains config in
  let* () = check_custom_domain_plan plan config in
  let state = { app_name; plan; config } in
  Ok
    (Resource.make
       ~id:(Resource_id.of_name ~type_name app_name)
       state (emit state))

let to_arm_resources t =
  emit (Resource.state t) ~location:Arm_expression.resource_group_location
