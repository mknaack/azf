(** JSON values that may contain [Arm_expression.t] expressions, used to build
    resource [properties] without raw [Yojson.Safe.t] or manual expression
    tracking. *)

type t =
  | Null
  | Bool of bool
  | Int of int
  | Float of float
  | String of string
      (** Literal string. A leading bracket is doubled when serialized so ARM
          does not parse it as an expression. *)
  | Expr of Arm_expression.t
  | List of t list
  | Object of (string * t) list

val resource_id : Resource_id.t -> t
(** Shorthand for [Expr (Resource_id id)]. *)

val reference : Resource_id.t -> t
(** Shorthand for [Expr (Reference id)]. *)

val expressions : t -> Arm_expression.t list
(** Every {!Arm_expression.t} nested inside the value, in traversal order. *)

val resource_ids : t -> Resource_id.t list
(** Every resource referenced by expressions in the value, in order, without
    duplicates. *)

val parameters : t -> Parameter.t list
(** Every parameter used by expressions in the value, in order, without
    duplicate names. *)

val variables : t -> Arm_expression.variable list
(** Every variable used directly by expressions in the value, in order, without
    duplicate names. *)

val yojson_of_t : t -> Yojson.Safe.t
