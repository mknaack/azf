(** A resource's managed identity, emitted as its [identity] property. *)

type t =
  | None_  (** [{ "type": "None" }], e.g. to remove an identity. *)
  | System_assigned
  | User_assigned of Resource_id.t list
      (** [Microsoft.ManagedIdentity/userAssignedIdentities] resources. *)
  | System_and_user_assigned of Resource_id.t list

val resource_ids : t -> Resource_id.t list
(** The user-assigned identities. {!Deployment.to_string} adds the ones in the
    same deployment to [dependsOn]. *)

val yojson_of_t : resource_type:string -> t -> Yojson.Safe.t
(** The combined type is ["SystemAssigned, UserAssigned"], or
    ["SystemAssigned,UserAssigned"] for [Microsoft.DocumentDB] resources, e.g.
    [{"type": "UserAssigned", "userAssignedIdentities": {"[resourceId(...)]":
     {}}}] *)
