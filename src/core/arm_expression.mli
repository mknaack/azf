(** ARM template expressions, serialized to ["[...]"] strings. *)

type t =
  | String of string  (** Literal string. *)
  | Int of int
  | Bool of bool
  | Parameter of Parameter.t  (** [parameters('name')] *)
  | Variable of variable
      (** [variables('name')], declared in the template's [variables] block. *)
  | Concat of t list  (** [concat(a, b, ...)] *)
  | Resource_id of Resource_id.t
      (** [resourceId('type', 'name')], one argument per name segment. *)
  | Reference of Resource_id.t  (** [reference(resourceId('type', 'name'))] *)
  | Property of t * string  (** [expr.property] *)
  | Call of string * t list  (** Any other template function. *)

and variable = { name : string; value : t }
(** See {!constructor-Variable}. *)

val of_name : Name.t -> t
val of_name_variable : Name.variable -> variable

val string_param :
  ?default:string ->
  ?allowed:string list ->
  ?description:string ->
  ?min_length:int ->
  ?max_length:int ->
  string ->
  t
(** Shorthand for [Parameter (Parameter.string ...)]. *)

val secure_string_param :
  ?description:string -> ?min_length:int -> ?max_length:int -> string -> t
(** Shorthand for [Parameter (Parameter.secure_string ...)]. *)

val int_param :
  ?default:int ->
  ?allowed:int list ->
  ?description:string ->
  ?min_value:int ->
  ?max_value:int ->
  string ->
  t
(** Shorthand for [Parameter (Parameter.int ...)]. *)

val bool_param : ?default:bool -> ?description:string -> string -> t
(** Shorthand for [Parameter (Parameter.bool ...)]. *)

val resource_ids : t -> Resource_id.t list
(** Every resource referenced by [Resource_id] or [Reference], in order, without
    duplicates. *)

val parameters : t -> Parameter.t list
(** Every parameter used, including those in resource id names, in order,
    without duplicate names. Not those in variable values:
    {!Deployment.to_string} adds those for the variables it declares. *)

val variables : t -> variable list
(** Every variable used directly, in order, without duplicate names. Variables
    used by their values are not included; {!Deployment.to_string} adds them. *)

val resource_group_location : t
(** [resourceGroup().location] *)

val resource_group_id : t
(** [resourceGroup().id] *)

val resource_group_name : t
(** [resourceGroup().name] *)

val subscription_id : t
(** [subscription().subscriptionId] *)

val tenant_id : t
(** [tenant().tenantId], e.g. for an Easy Auth issuer URL. *)

val unique_string : t list -> t
(** [uniqueString(a, b, ...)] *)

val format : string -> t list -> t
(** [format('{0}-{1}', a, b)] *)

val to_lower : t -> t
(** [toLower(e)] *)

val to_string : t -> string
(** Template string form. Literal strings are returned as-is, with a leading
    bracket doubled so ARM does not parse them as expressions; everything else
    is wrapped in brackets, e.g.
    [{|"[resourceId('Microsoft.Web/sites', 'myapp')]"|}]. *)

val name_to_string : Name.t -> string
(** [to_string (of_name name)]. *)

val yojson_of_t : t -> Yojson.Safe.t
(** Literal [Int] and [Bool] become JSON numbers/booleans; everything else is a
    JSON string as produced by {!to_string}. *)
