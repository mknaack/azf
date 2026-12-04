(** A single entry in a template's [resources] array. Resource builders produce
    these. *)

type t = {
  id : Resource_id.t;
      (** The resource's type and name, emitted as [type] and [name]. *)
  condition : Arm_expression.t option;
      (** Deploy only when this is true, e.g. [Parameter enable_auth]. A
          [reference()] to a skipped resource fails, so guard outputs and
          properties that use one with the same condition, e.g.
          [Call ("if", [ cond; reference; String "" ])]. *)
  scope : Resource_id.t option;
      (** The resource an extension resource (e.g. diagnostic settings) applies
          to, emitted in {!Resource_id.relative} form. *)
  identity : Identity.t option;
  api_version : string;
  location : Arm_expression.t option;
  tags : (string * string) list;
  sku : Sku.t option;
  kind : string option;
  depends_on : Resource_id.t list;  (** Emitted as-is. *)
  references : Resource_id.t list;
      (** Resources used in this resource's expressions. Not emitted;
          {!Deployment.to_string} adds the ones in the same deployment to
          [dependsOn]. *)
  parameters : Parameter.t list;
      (** Parameters used in this resource's expressions. Not emitted;
          {!Deployment.to_string} adds them, and those used in [id]'s name, to
          the template. *)
  variables : Variable.t list;
      (** Variables used in this resource's expressions, added to the template
          like {!parameters}. *)
  properties : Yojson.Safe.t;
}

val resource_id : t -> Resource_id.t
(** [t.id] *)

val yojson_of_t : t -> Yojson.Safe.t
(** Empty [tags], [dependsOn] and unset options are omitted. *)

val implicit_references : t -> Resource_id.t list
(** The [scope], user-assigned identities and resources used in [condition].
    Like {!t.references}, {!Deployment.to_string} adds the ones in the same
    deployment to [dependsOn]. *)

val expressions : t -> Arm_expression.t list
(** [condition] and the ids in [id], [depends_on], [scope] and [identity], whose
    parameters and variables {!Deployment.to_string} adds to the template along
    with {!t.parameters} and {!t.variables}. *)

val to_string : t -> string
(** {!yojson_of_t} as pretty-printed JSON. *)
