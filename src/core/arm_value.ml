type t =
  | Null
  | Bool of bool
  | Int of int
  | Float of float
  | String of string
  | Expr of Arm_expression.t
  | List of t list
  | Object of (string * t) list

let resource_id id = Expr (Resource_id id)
let reference id = Expr (Reference id)

let rec expressions = function
  | Null | Bool _ | Int _ | Float _ | String _ -> []
  | Expr e -> [ e ]
  | List xs -> List.concat_map expressions xs
  | Object fields -> List.concat_map (fun (_, v) -> expressions v) fields

let dedup eq xs =
  List.rev
    (List.fold_left
       (fun acc x -> if List.exists (eq x) acc then acc else x :: acc)
       [] xs)

let resource_ids v =
  dedup Resource_id.equal
    (List.concat_map Arm_expression.resource_ids (expressions v))

let parameters v =
  dedup
    (fun (a : Parameter.t) (b : Parameter.t) -> String.equal a.name b.name)
    (List.concat_map Arm_expression.parameters (expressions v))

let variables v =
  dedup
    (fun (a : Arm_expression.variable) (b : Arm_expression.variable) ->
      String.equal a.name b.name)
    (List.concat_map Arm_expression.variables (expressions v))

let rec yojson_of_t = function
  | Null -> `Null
  | Bool b -> `Bool b
  | Int n -> `Int n
  | Float f -> `Float f
  | String s -> Arm_expression.yojson_of_t (String s)
  | Expr e -> Arm_expression.yojson_of_t e
  | List xs -> `List (List.map yojson_of_t xs)
  | Object fields -> `Assoc (List.map (fun (k, v) -> (k, yojson_of_t v)) fields)
