(** [Microsoft.DocumentDB/databaseAccounts] for the NoSQL (SQL) API, with its
    [sqlDatabases] and [sqlDatabases/containers] child resources.

    {[
      let* orders =
        Cosmos_db.Container.(
          build [ name "orders"; partition_key [ "/customerId" ] ])
      in
      let* db =
        Cosmos_db.Database.(
          build [ name "shop"; throughput (Autoscale 1000); add_container orders ])
      in
      let* cosmos =
        Cosmos_db.(build [ name "mycosmos"; consistency Session; add_database db ])
      in
      ...
      Deployment.add_resources (Cosmos_db.to_arm_resources cosmos)
    ]}

    Each database records the account, and each container its database, as an
    {!Azf.Arm_resource.t.references}, so {!Azf.Deployment.to_string} orders them
    with [dependsOn]. The account has a single region, its [location]. *)

module Consistency : sig
  type t =
    | Eventual
    | Consistent_prefix
    | Session
    | Bounded_staleness of {
        max_staleness_prefix : int;
        max_interval_seconds : int;
      }
        (** Reads lag writes by at most [max_staleness_prefix] (at least 10)
            versions or [max_interval_seconds] (5–86400). *)
    | Strong

  val to_string : t -> string
end

module Tls_version : sig
  type t =
    | Tls_1_2  (** Azure Cosmos DB has retired TLS 1.0 and 1.1 as minimums. *)

  val to_string : t -> string
  (** ["Tls12"], as [minimalTlsVersion] takes it. *)
end

module Backup_policy : sig
  type storage_redundancy = Geo | Local | Zone
  type continuous_tier = Tier_7_days | Tier_30_days

  type t =
    | Periodic of {
        interval_minutes : int;  (** 60-1440. *)
        retention_hours : int;  (** 8-720, and at least two intervals. *)
        storage_redundancy : storage_redundancy;
      }
    | Continuous of continuous_tier  (** Point-in-time restore. *)
end

module Network_acl_bypass : sig
  type t = None_ | Azure_services

  val to_string : t -> string
  (** ["None"] or ["AzureServices"]. *)
end

module Capacity_mode : sig
  type t =
    | Provisioned
    | Serverless
        (** Pay per request; databases and containers cannot set
            {!Throughput.t}. *)
end

module Throughput : sig
  type t =
    | Provisioned of int
        (** Fixed RU/s shared by the database's containers: at least 400, a
            multiple of 100. *)
    | Autoscale of int
        (** Maximum RU/s, scaling down to 10% of it: at least 1000, a multiple
            of 1000. *)
end

module Container : sig
  type config = {
    name : string option;
    partition_key : string list;
    default_ttl : int option;
    throughput : Throughput.t option;
  }

  type t
  (** A validated container. *)

  val default : config

  val build : (config -> config) list -> (t, Error.t) result
  (** Requires a name (1–255 characters, without [/ \ # ?], not ending with a
      space) and a partition key. *)

  val name : string -> config -> config

  val partition_key : string list -> config -> config
  (** One path, e.g. [[ "/customerId" ]], or two to three paths for a
      hierarchical key, e.g. [[ "/tenantId"; "/userId" ]]. Each path starts with
      [/]. *)

  val default_ttl : int -> config -> config
  (** Seconds until items expire, or [-1] to enable per-item TTL with no
      default. *)

  val throughput : Throughput.t -> config -> config
  (** Dedicated throughput for this container, in addition to any shared
      database throughput. Without either, Azure provisions the container with
      its default dedicated throughput. *)
end

module Database : sig
  type config = {
    name : string option;
    throughput : Throughput.t option;
    containers : Container.t list;
  }

  type t
  (** A validated SQL database. *)

  val default : config

  val build : (config -> config) list -> (t, Error.t) result
  (** Requires a name (same rules as {!Container.build}); container names must
      be unique. *)

  val name : string -> config -> config
  val throughput : Throughput.t -> config -> config
  val add_container : Container.t -> config -> config
end

(** [Microsoft.DocumentDB/databaseAccounts/sqlRoleDefinitions], a data-plane
    RBAC role definition for Cosmos DB NoSQL. *)
module Role_definition : sig
  type kind = Custom_role | Built_in_role

  type permission = {
    data_actions : string list;
    not_data_actions : string list;
  }

  type config = {
    id : Azf.Name.t option;
    role_name : string option;
    kind : kind;
    assignable_scopes : string list;
    permissions : permission list;
  }

  type t
  (** A validated SQL role definition. *)

  val default : config
  (** No id, role name or permissions, [Custom_role] kind, and ["/"] as the
      default assignable scope when none are added. *)

  val build : (config -> config) list -> (t, Error.t) result
  (** Requires an id (a GUID), a role name, and at least one permission with
      data actions. *)

  val id : string -> config -> config
  (** Literal GUID for the role definition resource name. *)

  val id_of : Azf.Name.t -> config -> config
  (** Expression GUID for the role definition resource name, e.g. via [guid()].
  *)

  val role_name : string -> config -> config
  val kind : kind -> config -> config
  val add_assignable_scope : string -> config -> config

  val add_permission :
    ?not_data_actions:string list -> string list -> config -> config
  (** [add_permission data_actions], e.g.
      [["Microsoft.DocumentDB/databaseAccounts/readMetadata"]]. *)
end

(** [Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments], assigning a
    data-plane role to a principal. *)
module Role_assignment : sig
  type role = Definition of Role_definition.t | Id of Azf.Arm_expression.t

  type config = {
    id : Azf.Name.t option;
    role : role option;
    principal_id : Azf.Arm_expression.t option;
    scope : Azf.Arm_expression.t option;
  }

  type t
  (** A validated SQL role assignment. *)

  val default : config
  (** No id, role, principal or scope (defaults to the Cosmos DB account). *)

  val build : (config -> config) list -> (t, Error.t) result
  (** Requires an id (a GUID), a role definition and a principal id. *)

  val id : string -> config -> config
  val id_of : Azf.Name.t -> config -> config

  val role_definition : Role_definition.t -> config -> config
  (** References a {!Role_definition.t} on this account and adds it to
      [dependsOn]. *)

  val role_definition_id : Azf.Arm_expression.t -> config -> config
  (** A role definition resource id, e.g. for a built-in role. *)

  val principal_id : Azf.Arm_expression.t -> config -> config
  val scope : Azf.Arm_expression.t -> config -> config
end

type config = {
  name : Azf.Name.t option;
  consistency : Consistency.t;
  capacity_mode : Capacity_mode.t;
  free_tier : bool;
  databases : Database.t list;
  role_definitions : Role_definition.t list;
  role_assignments : Role_assignment.t list;
  location : Azf.Location.t option;
  tags : (string * string) list;
  depends_on : Azf.Resource_id.t list;
  condition : Azf.Arm_expression.t option;
  identity : Azf.Identity.t option;
  public_network_access : Network_access.t option;
  disable_local_auth : bool option;
  disable_key_based_metadata_write_access : bool option;
  min_tls_version : Tls_version.t option;
  backup_policy : Backup_policy.t option;
  ip_rules : string list;
  virtual_network_rules : Azf.Resource_id.t list;
  network_acl_bypass : (Network_acl_bypass.t * Azf.Resource_id.t list) option;
  cors : string list;
  analytical_storage : bool option;
}
(** Builder state. Turned into a validated {!t} by {!build}. *)

type state

type t = state Resource.t
(** A validated Cosmos DB account. *)

val type_name : string
val database_type_name : string
val container_type_name : string
val role_definition_type_name : string
val role_assignment_type_name : string
val api_version : string

val default : config
(** No name or databases, [Session] consistency, provisioned capacity, no free
    tier, no location (see {!val-location}). *)

val validate_name : string -> (string, Error.t) result
(** Azure's rule: 3–44 characters, lowercase letters, digits and hyphens, not
    starting or ending with a hyphen. *)

val build : (config -> config) list -> (t, Error.t) result
(** Applies the transformers to {!default} in order and validates the result.
    Database names must be unique, a serverless account's databases and
    containers cannot set throughput, and a periodic {!val-backup_policy} must
    be in range. *)

val name : string -> config -> config
(** A literal name, checked by {!validate_name} in {!build}. *)

val name_of : Azf.Name.t -> config -> config
(** A name that may be an expression, e.g. [name_of (Parameter site_name)]. Only
    literal names are checked by {!validate_name}; Azure checks the others at
    deployment time. *)

val consistency : Consistency.t -> config -> config
val capacity_mode : Capacity_mode.t -> config -> config

val free_tier : bool -> config -> config
(** One free-tier account is allowed per subscription. *)

val add_database : Database.t -> config -> config
val add_role_definition : Role_definition.t -> config -> config
val add_role_assignment : Role_assignment.t -> config -> config

val location : Azf.Location.t -> config -> config
(** Without it, the resource goes in the {!Arm.location} of its deployment, or
    else the resource group's location. *)

val add_tag : string -> string -> config -> config
val add_tags : (string * string) list -> config -> config
val depends_on : Azf.Resource_id.t -> config -> config

val condition : Azf.Arm_expression.t -> config -> config
(** Deploy only when this is true, e.g. [Parameter deploy_x]. See
    {!Azf.Arm_resource.t.condition}. Databases and containers get the same
    condition. *)

val identity : Azf.Identity.t -> config -> config
(** The managed identity. *)

val public_network_access : Network_access.t -> config -> config
(** [publicNetworkAccess], e.g. [Disabled] with a {!Private_endpoint}. *)

val disable_local_auth : bool -> config -> config
(** [disableLocalAuth]: with [true], only Entra ID (RBAC) access works, so
    {!primary_key} and {!connection_string} still deploy but their keys are
    rejected at runtime. *)

val disable_key_based_metadata_write_access : bool -> config -> config
(** [disableKeyBasedMetadataWriteAccess]: keys can't change databases or
    containers; only ARM deployments can. *)

val min_tls_version : Tls_version.t -> config -> config
(** [minimalTlsVersion]. Unset, Azure uses [Tls_1_2]. *)

val backup_policy : Backup_policy.t -> config -> config
(** [backupPolicy]. {!build} checks the {!Backup_policy.Periodic} ranges. *)

val add_ip_rule : string -> config -> config
(** Adds an IP address or CIDR range to [ipRules]. *)

val add_virtual_network_rule : Azf.Resource_id.t -> config -> config
(** Allows this subnet (which needs the [Microsoft.AzureCosmosDB] service
    endpoint) and sets [isVirtualNetworkFilterEnabled]. *)

val network_acl_bypass :
  ?resource_ids:Azf.Resource_id.t list ->
  Network_acl_bypass.t ->
  config ->
  config
(** [networkAclBypass], plus [networkAclBypassResourceIds], e.g. a Synapse
    workspace. *)

val cors : string list -> config -> config
(** Adds origins to the account's [cors] rule, e.g.
    [["https://portal.azure.com"]]. *)

val analytical_storage : bool -> config -> config
(** [enableAnalyticalStorage], for Synapse Link. *)

val resource_id : t -> Azf.Resource_id.t

val endpoint : t -> Azf.Arm_expression.t
(** [reference(...).documentEndpoint], e.g.
    ["https://mycosmos.documents.azure.com:443/"]. *)

val primary_key : t -> Azf.Arm_expression.t
(** The primary master key, via [listKeys()]. *)

val connection_string : t -> Azf.Arm_expression.t
(** The primary connection string, via [listConnectionStrings()]. *)

val to_arm_resources : t -> Azf.Arm_resource.t list
(** The account followed by each database and its containers. *)
