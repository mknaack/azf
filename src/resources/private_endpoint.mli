(** [Microsoft.Network/privateEndpoints], with a [privateDnsZoneGroups/default]
    child when DNS zones are given. The subnet and zones usually live in a hub
    resource group, so they are referenced with {!Azf.Resource_id.in_group} or
    {!Azf.Resource_id.of_expression} rather than built here.

    {[
      let pe =
        Private_endpoint.(
          build
            [
              name_of (Concat [ Parameter site_name; Literal "-pe" ]);
              target (Web_app.resource_id app) Sites;
              subnet subnet_id;
              add_dns_zone "privatelink-azurewebsites-net" zone_id;
            ])
    ]} *)

module Group_id : sig
  (** The sub-resource of the target the endpoint connects to. *)
  type t =
    | Sites  (** A web app. *)
    | Sql  (** A Cosmos DB NoSQL account. *)
    | Blob
    | File
    | Queue
    | Table
    | Vault  (** A key vault. *)
    | Other of string

  val to_string : t -> string
end

type config = {
  name : Azf.Name.t option;
  target : (Azf.Resource_id.t * Group_id.t) option;
  subnet : Azf.Resource_id.t option;
  dns_zones : (string * Azf.Resource_id.t) list;
  location : Azf.Location.t option;
  tags : (string * string) list;
  depends_on : Azf.Resource_id.t list;
  condition : Azf.Arm_expression.t option;
}
(** Builder state. Turned into a validated {!t} by {!build}. *)

type state

type t = state Resource.t
(** A validated private endpoint. *)

val type_name : string
val dns_zone_group_type_name : string
val api_version : string

val default : config
(** No name, target, subnet or DNS zones, no location (see {!val-location}). *)

val validate_name : string -> (string, Error.t) result
(** Azure's rule: 2–64 characters, letters, digits, underscores, periods and
    hyphens, starting with a letter or digit and ending with a letter, digit or
    underscore. *)

val build : (config -> config) list -> (t, Error.t) result
(** Applies the transformers to {!default} in order and validates the result. A
    name, target and subnet are required. *)

val name : string -> config -> config
(** A literal name, checked by {!validate_name} in {!build}. *)

val name_of : Azf.Name.t -> config -> config
(** A name that may be an expression. Only literal names are checked by
    {!validate_name}. *)

val target : Azf.Resource_id.t -> Group_id.t -> config -> config
(** The resource to connect to privately, e.g.
    [target (Web_app.resource_id app) Sites]. It is added to [dependsOn] when it
    is in the same deployment. *)

val target_web_app : Web_app.t -> config -> config
(** Shorthand for [target (Web_app.resource_id app) Sites]. *)

val target_cosmos_db : Cosmos_db.t -> config -> config
(** Shorthand for [target (Cosmos_db.resource_id cosmos) Sql]. *)

val target_storage_account : Storage_account.t -> Group_id.t -> config -> config
(** Shorthand for [target (Storage_account.resource_id account) group_id]. *)

val subnet : Azf.Resource_id.t -> config -> config
(** The subnet the endpoint's network interface goes in. *)

val add_dns_zone : string -> Azf.Resource_id.t -> config -> config
(** [add_dns_zone config_name zone_id] registers the endpoint in a private DNS
    zone (e.g. [privatelink.azurewebsites.net]). *)

val location : Azf.Location.t -> config -> config
(** Must be the subnet's location. Without it, the resource goes in the
    {!Arm.location} of its deployment, or else the resource group's location. *)

val add_tag : string -> string -> config -> config
val add_tags : (string * string) list -> config -> config
val depends_on : Azf.Resource_id.t -> config -> config

val condition : Azf.Arm_expression.t -> config -> config
(** Deploy only when this is true, e.g. [Parameter deploy_x]. The DNS zone group
    gets the same condition. See {!Azf.Arm_resource.t.condition}. *)

val resource_id : t -> Azf.Resource_id.t

val to_arm_resources : t -> Azf.Arm_resource.t list
(** The endpoint followed by its DNS zone group, if any zones were added. *)
