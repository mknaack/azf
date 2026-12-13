type t =
  | String of string
  | Int of int
  | Bool of bool
  | Parameter of Parameter.t
  | Variable of variable
  | Concat of t list
  | Resource_id of Resource_id.t
  | Reference of Resource_id.t
  | Property of t * string
  | Call of string * t list

and variable = { name : string; value : t }

let rec of_name : Name.t -> t = function
  | Literal s -> String s
  | Parameter p -> Parameter p
  | Variable v -> Variable (of_name_variable v)
  | Concat names -> Concat (List.map of_name names)
  | Call (f, names) -> Call (f, List.map of_name names)
  | Property (name, prop) -> Property (of_name name, prop)

and of_name_variable (v : Name.variable) =
  { name = v.name; value = of_name v.value }

let string_param ?default ?allowed ?description ?min_length ?max_length name =
  Parameter
    (Parameter.string ?default ?allowed ?description ?min_length ?max_length
       name)

let secure_string_param ?description ?min_length ?max_length name =
  Parameter (Parameter.secure_string ?description ?min_length ?max_length name)

let int_param ?default ?allowed ?description ?min_value ?max_value name =
  Parameter
    (Parameter.int ?default ?allowed ?description ?min_value ?max_value name)

let bool_param ?default ?description name =
  Parameter (Parameter.bool ?default ?description name)

let segments id =
  List.map of_name
    (Option.to_list (Resource_id.full id)
    @ Resource_id.group_arguments id
    @ Resource_id.segments id)
  @ Option.fold ~none:[]
      ~some:(fun scope -> [ Resource_id scope ])
      (Resource_id.scope id)

let resource_ids e =
  let add ids id =
    if List.exists (Resource_id.equal id) ids then ids else id :: ids
  in
  let rec collect ids = function
    | String _ | Int _ | Bool _ | Parameter _ -> ids
    | Variable v -> collect ids v.value
    | Resource_id id | Reference id -> add ids id
    | Property (e, _) -> collect ids e
    | Concat es | Call (_, es) -> List.fold_left collect ids es
  in
  List.rev (collect [] e)

let parameters e =
  let add params (p : Parameter.t) =
    if List.exists (fun (q : Parameter.t) -> String.equal p.name q.name) params
    then params
    else p :: params
  in
  let rec collect params = function
    | String _ | Int _ | Bool _ | Variable _ -> params
    | Resource_id id | Reference id ->
        List.fold_left collect params (segments id)
    | Parameter p -> add params p
    | Property (e, _) -> collect params e
    | Concat es | Call (_, es) -> List.fold_left collect params es
  in
  List.rev (collect [] e)

let variables e =
  let rec collect vars = function
    | String _ | Int _ | Bool _ | Parameter _ -> vars
    | Variable v when List.exists (fun w -> String.equal v.name w.name) vars ->
        vars
    | Variable v -> v :: vars
    | Resource_id id | Reference id -> List.fold_left collect vars (segments id)
    | Property (e, _) -> collect vars e
    | Concat es | Call (_, es) -> List.fold_left collect vars es
  in
  List.rev (collect [] e)

let resource_group_location = Property (Call ("resourceGroup", []), "location")
let resource_group_id = Property (Call ("resourceGroup", []), "id")
let resource_group_name = Property (Call ("resourceGroup", []), "name")
let subscription_id = Property (Call ("subscription", []), "subscriptionId")
let tenant_id = Property (Call ("tenant", []), "tenantId")
let unique_string args = Call ("uniqueString", args)
let format template args = Call ("format", String template :: args)
let to_lower e = Call ("toLower", [ e ])
let quote s = "'" ^ String.concat "''" (String.split_on_char '\'' s) ^ "'"
let call name args = name ^ "(" ^ String.concat ", " args ^ ")"

let rec resource_id_call id =
  match (Resource_id.full id, Resource_id.scope id) with
  | Some full, _ -> inner (of_name full)
  | None, Some scope ->
      call "extensionResourceId"
        (resource_id_call scope
        :: quote (Resource_id.type_name id)
        :: List.map inner (List.map of_name (Resource_id.segments id)))
  | None, None ->
      call "resourceId"
        (List.map inner (List.map of_name (Resource_id.group_arguments id))
        @ quote (Resource_id.type_name id)
          :: List.map inner (List.map of_name (Resource_id.segments id)))

and inner = function
  | String s -> quote s
  | Int i -> string_of_int i
  | Bool b -> call (string_of_bool b) []
  | Parameter p -> call "parameters" [ quote p.name ]
  | Variable v -> call "variables" [ quote v.name ]
  | Concat parts -> call "concat" (List.map inner parts)
  | Resource_id id -> resource_id_call id
  | Reference id -> call "reference" [ resource_id_call id ]
  | Property (e, prop) -> inner e ^ "." ^ prop
  | Call (name, args) -> call name (List.map inner args)

let to_string = function
  | String s when String.length s > 0 && s.[0] = '[' -> "[" ^ s
  | String s -> s
  | e -> "[" ^ inner e ^ "]"

let name_to_string name = to_string (of_name name)

let yojson_of_t = function
  | Int i -> `Int i
  | Bool b -> `Bool b
  | e -> `String (to_string e)
