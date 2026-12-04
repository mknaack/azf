type t =
  | Literal of string
  | Parameter of Parameter.t
  | Variables of string
  | Concat of t list
  | Call of string * t list
  | Property of t * string

let literal = function Literal s -> Some s | _ -> None

let rec equal a b =
  match (a, b) with
  | Literal a, Literal b | Variables a, Variables b -> String.equal a b
  | Parameter a, Parameter b -> String.equal a.name b.name
  | Concat a, Concat b -> List.equal equal a b
  | Call (f, a), Call (g, b) -> String.equal f g && List.equal equal a b
  | Property (a, p), Property (b, q) -> String.equal p q && equal a b
  | (Literal _ | Parameter _ | Variables _ | Concat _ | Call _ | Property _), _
    ->
      false

let check_literal validate = function
  | Literal s -> Result.map (fun s -> Literal s) (validate s)
  | name -> Ok name
