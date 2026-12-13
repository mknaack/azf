(** A resource name: a literal, or an ARM expression that can be evaluated at
    the start of a deployment, e.g. [[parameters('siteName')]] or
    [[concat(parameters('prefix'), '-pe')]].

    ARM does not allow [reference()], [list*()] or [resourceId()] in resource
    names, so there are no constructors for them. *)

type t =
  | Literal of string
  | Parameter of Parameter.t  (** [parameters('name')] *)
  | Variable of variable
      (** [variables('name')], declared in the template's [variables] block. *)
  | Concat of t list  (** [concat(a, b, ...)] *)
  | Call of string * t list
      (** Any other template function, e.g. [uniqueString] or [format]. *)
  | Property of t * string  (** [expr.property], e.g. [resourceGroup().id] *)

and variable = { name : string; value : t }
(** A template variable whose value can itself be used in names. Convert it to
    an {!Arm_expression.variable} with {!Arm_expression.of_name} to use it in
    other expressions too. *)

(** The {!Arm_expression} helpers that ARM allows in names, e.g.
    [to_lower (format "st{0}" [ unique_string [ resource_group_id ] ])]. *)

val param :
  ?default:string ->
  ?allowed:string list ->
  ?description:string ->
  ?min_length:int ->
  ?max_length:int ->
  string ->
  t
(** Shorthand for [Parameter (Parameter.string ...)]. *)

val resource_group_id : t
val resource_group_name : t
val subscription_id : t
val unique_string : t list -> t
val format : string -> t list -> t
val to_lower : t -> t

val literal : t -> string option
(** [Some s] for [Literal s]. *)

val equal : t -> t -> bool
(** Structural equality; parameters and variables are compared by name. *)

val check_literal : (string -> (string, 'e) result) -> t -> (t, 'e) result
(** [check_literal validate name] applies [validate] to a [Literal] name.
    Expressions are passed through, since their value is only known at
    deployment time. *)
