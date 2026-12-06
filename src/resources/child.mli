(** Child resources (e.g. [Microsoft.Web/sites/config]) emitted next to their
    parent. For builders. *)

val make :
  ?condition:Azf.Arm_expression.t ->
  ?depends_on:Azf.Resource_id.t list ->
  ?expressions:Azf.Arm_expression.t list ->
  api_version:string ->
  parent:Azf.Resource_id.t ->
  Azf.Resource_id.t ->
  Yojson.Safe.t ->
  Azf.Arm_resource.t
(** [make ~api_version ~parent id properties] depends on [parent]. The
    resources, parameters and variables used by [expressions] (the ones in
    [properties]) are collected as for any resource. *)
