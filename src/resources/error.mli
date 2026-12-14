(** Errors from every resource builder, so builders combine with [let*]:

    {[
      let* storage = Storage_account.(build [ name "mystorage" ]) in
      let* plan = Server_farm.(build [ name "myplan" ]) in
      ...
    ]} *)

module Storage_account : sig
  type t = Missing_name | Invalid_name of string

  val to_string : t -> string
end

module Server_farm : sig
  type t =
    | Missing_name
    | Invalid_name of string
    | Invalid_capacity of int
    | Zone_redundancy_unsupported of string
        (** Zone redundancy on a non-Premium SKU (named here). *)
    | Zone_redundancy_capacity of int
        (** Zone redundancy with fewer than 2 workers. *)
    | Per_site_scaling_unsupported of string
        (** Per-site scaling on a Free, Shared or Basic SKU (named here). *)
    | Elastic_scale_unsupported of string
        (** Elastic scale on a non-Premium SKU (named here). *)
    | Invalid_maximum_elastic_worker_count of { maximum : int; capacity : int }
        (** A maximum elastic worker count below the capacity. *)
    | Maximum_elastic_worker_count_too_high of int
        (** More than 30 workers with automatic scaling. *)
    | Invalid_target_worker_count of int

  val to_string : t -> string
end

module Web_app : sig
  type t =
    | Missing_name
    | Invalid_name of string
    | Missing_service_plan
    | Python_requires_linux of string
        (** A Python runtime (with this version) on a Windows plan. *)
    | Docker_requires_linux of string
        (** A Docker runtime (with this image) on a Windows plan. *)
    | Vnet_integration_requires_basic of string
        (** VNet integration on a Free or Shared plan (with this SKU). *)
    | Missing_root_virtual_application
        (** Virtual applications were added, but none maps ["/"]. *)
    | Missing_auth_secret_setting of string
        (** The Easy Auth client secret setting name isn't an app setting. *)
    | Invalid_custom_domain of string
    | Duplicate_custom_domain of string
    | Custom_domain_requires_shared of string
        (** A custom domain on a Free plan (with this SKU). *)
    | Ssl_binding_requires_basic of string
        (** An [Sni] binding on a Shared plan (with this SKU). *)

  val to_string : t -> string
end

module Arm : sig
  type t =
    | Duplicate_resource of Azf.Resource_id.t
        (** Two resources with the same type and name. *)

  val to_string : t -> string
end

module Log_analytics : sig
  type t =
    | Missing_name
    | Invalid_name of string
    | Invalid_retention of int
    | Invalid_daily_cap of float

  val to_string : t -> string
end

module App_insights : sig
  type t =
    | Missing_name
    | Invalid_name of string
    | Missing_workspace
    | Invalid_sampling_percentage of float

  val to_string : t -> string
end

module Cosmos_db : sig
  type t =
    | Missing_name
    | Invalid_name of string
    | Invalid_bounded_staleness of {
        max_staleness_prefix : int;
        max_interval_seconds : int;
      }
    | Duplicate_database of string
    | Throughput_on_serverless of string
    | Missing_database_name
    | Invalid_database_name of string
    | Invalid_provisioned_throughput of int
    | Invalid_autoscale_throughput of int
    | Duplicate_container of string
    | Missing_container_name
    | Invalid_container_name of string
    | Missing_partition_key of string
    | Invalid_partition_key of string list
    | Invalid_default_ttl of int
    | Invalid_backup_interval of int
        (** A periodic backup interval outside 60-1440 minutes. *)
    | Invalid_backup_retention of int
        (** A periodic backup retention outside 8-720 hours. *)
    | Backup_retention_too_short of {
        interval_minutes : int;
        retention_hours : int;
      }  (** Retention shorter than two backup intervals. *)
    | Missing_role_definition_id
    | Invalid_role_definition_id of string
    | Missing_role_definition_name
    | Missing_role_definition_permissions of string
    | Duplicate_role_definition of string
    | Missing_role_assignment_id
    | Invalid_role_assignment_id of string
    | Missing_role_assignment_role
    | Missing_role_assignment_principal
    | Duplicate_role_assignment of string

  val to_string : t -> string
end

module Private_endpoint : sig
  type t =
    | Missing_name
    | Invalid_name of string
    | Missing_target
    | Missing_subnet

  val to_string : t -> string
end

module Diagnostic_settings : sig
  type t =
    | Missing_name
    | Missing_target
    | Missing_destination
    | External_target
        (** The target is in another resource group; [scope] can't reach it. *)
    | Mixed_log_selection
        (** [Category] logs mixed with a category group ([All_logs], [Audit]).
        *)
    | Missing_categories  (** Neither logs nor metrics. *)

  val to_string : t -> string
end

module Custom_resource : sig
  type t =
    | Missing_type_name
    | Missing_api_version
    | Missing_name
    | Parent_and_scope
        (** Both [parent] and [scope] were set on the same resource. *)
    | External_parent
        (** The parent is in another resource group or a full external id. *)
    | External_scope
        (** The scope is in another resource group; [scope] can't reach it. *)

  val to_string : t -> string
end

type t =
  | Storage_account of Storage_account.t
  | Server_farm of Server_farm.t
  | Web_app of Web_app.t
  | Arm of Arm.t
  | Log_analytics of Log_analytics.t
  | App_insights of App_insights.t
  | Cosmos_db of Cosmos_db.t
  | Private_endpoint of Private_endpoint.t
  | Diagnostic_settings of Diagnostic_settings.t
  | Custom_resource of Custom_resource.t

val to_string : t -> string
