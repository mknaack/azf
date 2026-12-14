(** Typed escape hatch for Azure resources without a dedicated builder.

    Accepts {!Azf.Arm_value.t} properties and automatically collects referenced
    resources (for [dependsOn]), parameters and variables.

    {[
      let* detection =
        Custom_resource.(
          build
            [
              parent insights;
              type_name
                "Microsoft.Insights/components/ProactiveDetectionConfigs";
              api_version "2018-05-01-preview";
              name "sample-detection";
              properties Arm_value.[ ("enabled", Bool true) ];
            ])
    ]} *)

type config
type t = unit Resource.t

val build : (config -> config) list -> (t, Error.t) result
(** Requires {!type_name}, {!api_version} and {!name} (or {!name_expr}). Fails
    if both {!parent}/{!parent_id} and {!scope}/{!scope_id} are set, or if
    {!parent_id} or {!scope_id} is external. *)

val type_name : string -> config -> config
(** Full ARM resource type, e.g. ["Microsoft.KeyVault/vaults"] or
    ["Microsoft.Insights/components/ProactiveDetectionConfigs"]. *)

val api_version : string -> config -> config

val name : string -> config -> config
(** Resource name (or child segment name when {!parent}/{!parent_id} is set). *)

val name_expr : Azf.Name.t -> config -> config

val parent : _ Resource.t -> config -> config
(** Emit as a child of this resource (with an automatic [dependsOn]). *)

val parent_id : Azf.Resource_id.t -> config -> config
(** Emit as a child of this resource id (must be in the same resource group,
    with an automatic [dependsOn] when in the same deployment). *)

val scope : _ Resource.t -> config -> config
(** Emit as an extension resource scoped to this resource. *)

val scope_id : Azf.Resource_id.t -> config -> config
(** Emit as an extension resource scoped to this resource id (must be in the
    same resource group). *)

val location : Azf.Location.t -> config -> config
(** Override the location. By default, top-level resources inherit the
    deployment's location while child and extension resources omit [location].
*)

val no_location : config -> config
(** Omit [location] even for a top-level resource. *)

val kind : string -> config -> config
val sku : Azf.Sku.t -> config -> config
val identity : Azf.Identity.t -> config -> config
val condition : Azf.Arm_expression.t -> config -> config
val add_tag : string -> string -> config -> config
val add_tags : (string * string) list -> config -> config

val depends_on : _ Resource.t -> config -> config
(** Explicit [dependsOn] entry beyond resources referenced in {!properties},
    {!parent} or {!scope}. *)

val depends_on_id : Azf.Resource_id.t -> config -> config

val properties : (string * Azf.Arm_value.t) list -> config -> config
(** Sets the [properties] object. *)

val add_property : string -> Azf.Arm_value.t -> config -> config
(** Appends one field to the [properties] object. *)

val resource_id : t -> Azf.Resource_id.t
