(** [Microsoft.Web/serverfarms], an App Service plan.

    {[
      let plan = Server_farm.(build [ name "myplan"; sku S1; os Linux ])
      (* : (Server_farm.t, Error.t) result *)
    ]} *)

module Sku : sig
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

  val to_string : t -> string

  val tier : t -> string
  (** e.g. ["Free"], ["Standard"], ["PremiumV3"], ["Premium0V3"] for [P0v3],
      ["PremiumMV3"] for [P1mv3]. The [m] sizes, e.g. [P1mv3], are
      memory-optimized; Premium v4 is not in every region. *)

  val family : t -> string
  (** e.g. ["F"], ["S"], ["Pv3"], ["Pmv3"]. *)

  val is_premium : t -> bool
  (** PremiumV2, PremiumV3 or PremiumV4. *)
end

module Worker_size : sig
  type t = Small | Medium | Large

  val to_id : t -> int
  (** [targetWorkerSizeId]: [0], [1] or [2]. *)
end

module Os : sig
  type t = Windows | Linux

  val to_string : t -> string
end

type config = {
  name : Azf.Name.t option;
  sku : Sku.t;
  os : Os.t;
  capacity : int;
  location : Azf.Location.t option;
  tags : (string * string) list;
  depends_on : Azf.Resource_id.t list;
  condition : Azf.Arm_expression.t option;
  zone_redundant : bool option;
  per_site_scaling : bool option;
  elastic_scale : bool option;
  maximum_elastic_worker_count : int option;
  target_worker_count : int option;
  target_worker_size : Worker_size.t option;
}
(** Builder state. Turned into a validated {!t} by {!build}. *)

type state

type t = state Resource.t
(** A validated server farm. *)

val type_name : string
val api_version : string

val default : config
(** No name, [F1], [Windows], one worker, no location (see {!val-location}). *)

val validate_name : string -> (string, Error.t) result
(** Azure's rule: 1–60 characters, letters, digits and hyphens. *)

val build : (config -> config) list -> (t, Error.t) result
(** Applies the transformers to {!default} in order and validates the result.
    [capacity] must be at least 1. Zone redundancy and elastic scale need a
    Premium SKU, per-site scaling needs Standard or Premium, zone redundancy
    needs at least 2 workers, and [maximum_elastic_worker_count] must be at
    least [capacity] and, with [elastic_scale], at most 30. *)

val name : string -> config -> config
(** A literal name, checked by {!validate_name} in {!build}. *)

val name_of : Azf.Name.t -> config -> config
(** A name that may be an expression, e.g. [name_of (Parameter site_name)]. Only
    literal names are checked by {!validate_name}; Azure checks the others at
    deployment time. *)

val sku : Sku.t -> config -> config
val os : Os.t -> config -> config

val capacity : int -> config -> config
(** Number of workers. *)

val location : Azf.Location.t -> config -> config
(** Without it, the resource goes in the {!Arm.location} of its deployment, or
    else the resource group's location. *)

val add_tag : string -> string -> config -> config
val add_tags : (string * string) list -> config -> config
val depends_on : Azf.Resource_id.t -> config -> config

val condition : Azf.Arm_expression.t -> config -> config
(** Deploy only when this is true, e.g. [Parameter deploy_x]. See
    {!Azf.Arm_resource.t.condition}. *)

val zone_redundant : bool -> config -> config
(** [zoneRedundant]: spread the workers over availability zones. Needs a Premium
    SKU and a {!val-capacity} of at least 2. Can't be changed after the plan is
    created. *)

val per_site_scaling : bool -> config -> config
(** [perSiteScaling]: let each app choose how many of the plan's workers it runs
    on. Needs a Standard or Premium SKU. *)

val elastic_scale : bool -> config -> config
(** [elasticScaleEnabled]: App Service automatic scaling. Needs a Premium SKU.
*)

val maximum_elastic_worker_count : int -> config -> config
(** [maximumElasticWorkerCount]: the most workers automatic scaling may use; at
    least {!val-capacity} and, with {!val-elastic_scale}, at most 30. *)

val target_worker_count : int -> config -> config
(** [targetWorkerCount]. *)

val target_worker_size : Worker_size.t -> config -> config
(** [targetWorkerSizeId]. *)

val resource_id : t -> Azf.Resource_id.t
val is_linux : t -> bool
val plan_sku : t -> Sku.t
val to_arm_resource : t -> Azf.Arm_resource.t
