(** A single entry in a template's [resources] array. Resource builders produce
    these. *)

type t = {
  id : Resource_id.t;
      (** The resource's type and name, emitted as [type] and [name]. *)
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

val to_string : t -> string
(** {!yojson_of_t} as pretty-printed JSON. *)
