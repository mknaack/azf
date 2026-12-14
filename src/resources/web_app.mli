(** [Microsoft.Web/sites], an App Service web app hosted on a
    {!Azf_resources.Server_farm}.

    {[
      let app =
        Web_app.(
          build
            [
              name "myapp"; service_plan plan; add_setting "ENV" (String "dev");
            ])
      (* : (Web_app.t, Error.t) result *)
    ]}

    The server farm and any resources used in app settings are recorded as
    {!Azf.Arm_resource.t.references}, so {!Azf.Deployment.to_string} adds them
    to [dependsOn] when they are in the same deployment. *)

module Runtime : sig
  (** The version is passed through as App Service expects it for the plan's OS,
      e.g. [Dotnet "8.0"], [Node "20-lts"], [Java "17-java17"] on Linux and
      [Dotnet "v8.0"], [Node "~20"], [Java "17"] on Windows. *)
  type t =
    | Dotnet of string
    | Node of string
    | Python of string
    | Java of string
    | Php of string
    | Docker of { image : string; tag : string }

  val to_string : t -> string
  (** The Linux [linuxFxVersion] form, e.g. ["DOTNETCORE|8.0"] or
      ["DOCKER|myacr.azurecr.io/app:1.0"]. *)
end

module Ftps_state : sig
  type t = All_allowed | Ftps_only | Disabled

  val to_string : t -> string
  (** ["AllAllowed"], ["FtpsOnly"] or ["Disabled"]. *)
end

module Tls_version : sig
  type t = Tls_1_0 | Tls_1_1 | Tls_1_2 | Tls_1_3

  val to_string : t -> string
  (** e.g. ["1.2"]. *)
end

module Client_cert_mode : sig
  type t = Required | Optional | Optional_interactive_user

  val to_string : t -> string
  (** ["Required"], ["Optional"] or ["OptionalInteractiveUser"]. *)
end

module Ip_restriction : sig
  type action = Allow | Deny

  type source =
    | Ip_address of string  (** A CIDR range, e.g. ["10.0.0.0/24"]. *)
    | Service_tag of string  (** e.g. ["AzureFrontDoor.Backend"]. *)
    | Subnet of Azf.Resource_id.t

  type t = { name : string; priority : int; action : action; source : source }
  (** Lower [priority] values are evaluated first. *)
end

module Virtual_application : sig
  type t = { virtual_path : string; physical_path : string; preload : bool }
  (** e.g.
      [{ virtual_path = "/"; physical_path = "site\\wwwroot"; preload = true }].
  *)
end

type cors = { allowed_origins : string list; support_credentials : bool }

(** Easy Auth (v2), emitted as the [Microsoft.Web/sites/config] child named
    [authsettingsV2]. *)
module Auth : sig
  type unauthenticated_action =
    | Redirect_to_login_page
    | Return_401
    | Return_403
    | Allow_anonymous

  type azure_ad = {
    client_id : Azf.Arm_expression.t;
    client_secret_setting_name : string option;
        (** The app setting holding the client secret. *)
    client_secret_value : Azf.Arm_expression.t option;
        (** When set (e.g. by [~secret_setting]), {!val-auth} adds the app
            setting automatically. *)
    tenant_id : Azf.Arm_expression.t;
        (** Gives [openIdIssuer = "https://sts.windows.net/<tenant_id>/v2.0"].
        *)
    allowed_audiences : Azf.Arm_expression.t list;
  }

  type provider = Azure_ad of azure_ad

  type t = {
    provider : provider;
    unauthenticated_action : unauthenticated_action;
    token_store : bool;
  }

  val azure_ad :
    ?secret_setting:string ->
    ?client_secret_setting_name:string ->
    ?tenant_id:Azf.Arm_expression.t ->
    ?allowed_audiences:Azf.Arm_expression.t list ->
    ?unauthenticated_action:unauthenticated_action ->
    ?token_store:bool ->
    Azf.Arm_expression.t ->
    t
  (** [azure_ad client_id]. Pass [~secret_setting:"AUTH_SECRET"] to both set
      [clientSecretSettingName] and add a [securestring] app setting of the same
      name (like {!add_secret_setting}); or pass [~client_secret_setting_name]
      to reference an app setting added separately. [tenant_id] defaults to
      {!Azf.Arm_expression.tenant_id}, [unauthenticated_action] to
      [Redirect_to_login_page] and [token_store] to [true]. *)
end

module Custom_domain : sig
  type ssl =
    | No_ssl
    | Sni of Azf.Arm_expression.t
        (** SNI SSL with this certificate thumbprint. *)

  type t = { host_name : string; ssl : ssl }
end

type publishing_credentials = { ftp : bool; scm : bool }

type config = {
  name : Azf.Name.t option;
  service_plan : Server_farm.t option;
  https_only : bool;
  always_on : bool;
  runtime : Runtime.t option;
  app_settings : (string * Azf.Arm_expression.t) list;
  location : Azf.Location.t option;
  tags : (string * string) list;
  depends_on : Azf.Resource_id.t list;
  condition : Azf.Arm_expression.t option;
  identity : Azf.Identity.t option;
  acr_use_managed_identity : bool option;
  vnet_subnet : Azf.Resource_id.t option;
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
  key_vault_reference_identity : Azf.Resource_id.t option;
  auth : Auth.t option;
  auth_condition : Azf.Arm_expression.t option;
  basic_publishing_credentials : publishing_credentials option;
  custom_domains : Custom_domain.t list;
}
(** Builder state. Turned into a validated {!t} by {!build}. *)

type state

type t = state Resource.t
(** A validated web app. *)

val type_name : string
val api_version : string

val default : config
(** No name, service plan or runtime, HTTPS only, [always_on] off (the [F1] tier
    does not support it), no app settings, no location (see {!val-location}). *)

val validate_name : string -> (string, Error.t) result
(** Azure's rule: 2–60 characters, letters, digits and hyphens, not starting or
    ending with a hyphen. *)

val build : (config -> config) list -> (t, Error.t) result
(** Applies the transformers to {!default} in order and validates the result. *)

val name : string -> config -> config
(** A literal name, checked by {!validate_name} in {!build}. *)

val name_of : Azf.Name.t -> config -> config
(** A name that may be an expression, e.g. [name_of (Parameter site_name)]. Only
    literal names are checked by {!validate_name}; Azure checks the others at
    deployment time. *)

val service_plan : Server_farm.t -> config -> config
val https_only : bool -> config -> config
val always_on : bool -> config -> config

val runtime : Runtime.t -> config -> config
(** Sets [linuxFxVersion] on Linux plans, or the matching [netFrameworkVersion]
    / [nodeVersion] / [phpVersion] / [javaVersion] on Windows. Python is only
    available on Linux plans. [Docker { image; tag }] sets
    [linuxFxVersion = "DOCKER|image:tag"] and [kind = "app,linux,container"],
    and also needs a Linux plan. *)

val add_setting : string -> Azf.Arm_expression.t -> config -> config
(** Adds an app setting; a later setting with the same name replaces an earlier
    one. *)

val add_settings : (string * Azf.Arm_expression.t) list -> config -> config

val add_secret_setting : string -> config -> config
(** [add_secret_setting "DB_PASSWORD"] sets the app setting to a [securestring]
    parameter with the same name, so the value is supplied at deployment time
    instead of being stored in the template. *)

val app_insights : App_insights.t -> config -> config
(** Sets [APPLICATIONINSIGHTS_CONNECTION_STRING] to the resource's
    {!App_insights.connection_string}, so the app sends telemetry to it. *)

val location : Azf.Location.t -> config -> config
(** Without it, the resource goes in the {!Arm.location} of its deployment, or
    else the resource group's location. *)

val add_tag : string -> string -> config -> config
val add_tags : (string * string) list -> config -> config
val depends_on : Azf.Resource_id.t -> config -> config

val condition : Azf.Arm_expression.t -> config -> config
(** Deploy only when this is true, e.g. [Parameter deploy_x]. See
    {!Azf.Arm_resource.t.condition}. *)

val identity : Azf.Identity.t -> config -> config
(** The managed identity. *)

val docker_registry :
  ?username:Azf.Arm_expression.t ->
  ?password:Azf.Arm_expression.t ->
  string ->
  config ->
  config
(** Sets [DOCKER_REGISTRY_SERVER_URL] (and [_USERNAME] / [_PASSWORD]) app
    settings for a private registry, e.g. ["https://myacr.azurecr.io"]. Use a
    secure parameter for the password, or {!val-acr_use_managed_identity}
    instead. *)

val acr_use_managed_identity : bool -> config -> config
(** [siteConfig.acrUseManagedIdentityCreds]: pull images from Azure Container
    Registry with the app's managed identity. *)

val vnet_integration : Azf.Resource_id.t -> config -> config
(** [virtualNetworkSubnetId]: route outbound traffic through this subnet, e.g.
    one from {!Azf.Resource_id.in_group}. Needs a Basic or higher plan. *)

val vnet_route_all : bool -> config -> config
(** [siteConfig.vnetRouteAllEnabled]: send all outbound traffic, not just
    private addresses, through the integrated VNet. *)

val vnet_image_pull : bool -> config -> config
(** [vnetImagePullEnabled]: pull container images through the VNet. *)

val vnet_content_share : bool -> config -> config
(** [vnetContentShareEnabled]: reach the content share through the VNet. *)

val cors : ?support_credentials:bool -> string list -> config -> config
(** [siteConfig.cors]: the origins allowed to call the app from a browser, e.g.
    [["https://portal.azure.com"]]. [support_credentials] defaults to [false].
*)

val ftps_state : Ftps_state.t -> config -> config
(** [siteConfig.ftpsState], e.g. [Disabled] to turn off FTP deployment. *)

val min_tls_version : Tls_version.t -> config -> config
(** [siteConfig.minTlsVersion], [Tls_1_2] by default. *)

val http20_enabled : bool -> config -> config
val health_check_path : string -> config -> config

val client_affinity : bool -> config -> config
(** [clientAffinityEnabled]: the ARR affinity cookie for sticky sessions. *)

val client_cert_mode : Client_cert_mode.t -> config -> config
(** Sets [clientCertEnabled] and [clientCertMode]. *)

val add_ip_restriction : Ip_restriction.t -> config -> config
(** Adds to [siteConfig.ipSecurityRestrictions]. A [Subnet] in this deployment
    is added to [dependsOn]. *)

val add_scm_ip_restriction : Ip_restriction.t -> config -> config
(** Adds to [siteConfig.scmIpSecurityRestrictions], for the Kudu/deployment
    site. *)

val add_virtual_application : Virtual_application.t -> config -> config
(** Adds to [siteConfig.virtualApplications]. The list replaces the default one,
    so it must include a [virtual_path = "/"] entry. *)

val key_vault_reference_identity : Azf.Resource_id.t -> config -> config
(** [keyVaultReferenceIdentity]: the user-assigned identity used to resolve Key
    Vault references in app settings. Without it, the system-assigned identity
    is used. *)

val public_network_access : Network_access.t -> config -> config
(** [publicNetworkAccess], e.g. [Disabled] with a {!Private_endpoint}. *)

val auth : ?condition:Azf.Arm_expression.t -> Auth.t -> config -> config
(** Adds the [authsettingsV2] child. When [~condition] is given, deploys the
    child only when it is true (combined with {!val-condition} by [and()]). A
    [client_secret_setting_name] must be one of the app settings, e.g. added via
    {!Auth.val-azure_ad}'s [~secret_setting] or {!add_secret_setting}. *)

val auth_condition : Azf.Arm_expression.t -> config -> config
(** Deploys the [authsettingsV2] child only when this is true, e.g.
    [Parameter enable_authentication]. Combined with {!val-condition} by
    [and()]. Equivalent to passing [~condition] to {!val-auth}. *)

val basic_publishing_credentials : ftp:bool -> scm:bool -> config -> config
(** Adds the [ftp] and [scm] [basicPublishingCredentialsPolicies] children;
    [false] turns off basic authentication for FTP or Kudu deployments. *)

val add_custom_domain : ?ssl:Custom_domain.ssl -> string -> config -> config
(** Adds a [hostNameBindings] child for this host name. [ssl] defaults to
    [No_ssl]. Custom domains need a Shared or higher plan, and [Sni] a Basic or
    higher one. Each binding depends on the previous one, because App Service
    rejects concurrent binding updates on one site. *)

val resource_id : t -> Azf.Resource_id.t

val default_host_name : t -> Azf.Arm_expression.t
(** [reference(resourceId('Microsoft.Web/sites', 'name')).defaultHostName] *)

val to_arm_resources : t -> Azf.Arm_resource.t list
