(** [Microsoft.Insights/diagnosticSettings], an extension resource that sends a
    resource's logs and metrics to a Log Analytics workspace.

    {[
      let diagnostics =
        Diagnostic_settings.(
          build
            [
              name "default";
              target (Web_app.resource_id app);
              workspace logs;
              add_log (Category "AppServiceHTTPLogs");
              add_metric All_metrics;
            ])
    ]} *)

module Log : sig
  type t =
    | Category of string  (** e.g. ["AppServiceHTTPLogs"] *)
    | All_logs  (** The [allLogs] category group. *)
    | Audit  (** The [audit] category group. *)
end

module Metric : sig
  type t = All_metrics | Category of string
end

type config = {
  name : Azf.Name.t option;
  target : Azf.Resource_id.t option;
  workspace : Azf.Resource_id.t option;
  logs : Log.t list;
  metrics : Metric.t list;
  depends_on : Azf.Resource_id.t list;
  condition : Azf.Arm_expression.t option;
}
(** Builder state. Turned into a validated {!t} by {!build}. *)

type state

type t = state Resource.t
(** A validated diagnostic setting. *)

val type_name : string
val api_version : string

val default : config
(** No name, target, workspace, logs or metrics. *)

val build : (config -> config) list -> (t, Error.t) result
(** Applies the transformers to {!default} in order and validates the result. A
    name, a target in this resource group, a workspace and at least one log or
    metric are required. Logs are either [Category]s or category groups, not
    both. *)

val name : string -> config -> config
val name_of : Azf.Name.t -> config -> config

val target : Azf.Resource_id.t -> config -> config
(** The resource whose logs and metrics are sent, emitted as [scope]. It is
    added to [dependsOn] when it is in the same deployment. *)

val target_resource : _ Resource.t -> config -> config
(** Shorthand for [target (Resource.resource_id r)]. *)

val workspace : Log_analytics.t -> config -> config

val workspace_id : Azf.Resource_id.t -> config -> config
(** A workspace not in this deployment, e.g. from {!Azf.Resource_id.in_group}.
*)

val add_log : Log.t -> config -> config
val add_metric : Metric.t -> config -> config
val depends_on : Azf.Resource_id.t -> config -> config

val condition : Azf.Arm_expression.t -> config -> config
(** Deploy only when this is true. See {!Azf.Arm_resource.t.condition}. *)

val resource_id : t -> Azf.Resource_id.t
(** A {!Azf.Resource_id.extension} id on the target. *)

val to_arm_resource : t -> Azf.Arm_resource.t
