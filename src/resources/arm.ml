open Azf

type config = {
  location : Location.t option;
  resources : (location:Arm_expression.t -> Arm_resource.t list) list;
  parameters : Parameter.t list;
  variables : Variable.t list;
  outputs : Output.t list;
}

let default =
  {
    location = None;
    resources = [];
    parameters = [];
    variables = [];
    outputs = [];
  }

let location location c = { c with location = Some location }
let add_emit emit c = { c with resources = c.resources @ [ emit ] }

let add_resource r =
  add_emit (fun ~location -> Resource.to_arm_resources ~location r)

let add_arm_resource r = add_emit (fun ~location:_ -> [ r ])
let add_parameter p c = { c with parameters = c.parameters @ [ p ] }
let add_variable v c = { c with variables = c.variables @ [ v ] }
let add_output o c = { c with outputs = c.outputs @ [ o ] }

(* ARM resource types and literal names are case-insensitive. Expression names
   are only known at deployment time, so they are compared exactly. *)
let same_name a b =
  let lower = String.lowercase_ascii in
  match (Name.literal a, Name.literal b) with
  | Some a, Some b -> lower a = lower b
  | _ -> Name.equal a b

let same_resource a b =
  String.lowercase_ascii (Resource_id.type_name a)
  = String.lowercase_ascii (Resource_id.type_name b)
  && same_name (Resource_id.name a) (Resource_id.name b)

(* Extension resources (e.g. diagnostic settings) may share a name on different
   scopes. *)
let rec same_scoped a b =
  same_resource a b
  && Option.equal same_scoped (Resource_id.scope a) (Resource_id.scope b)

let rec first_duplicate = function
  | [] -> None
  | (r : Arm_resource.t) :: rest
    when List.exists (fun (s : Arm_resource.t) -> same_scoped r.id s.id) rest ->
      Some r.id
  | _ :: rest -> first_duplicate rest

let build transformers =
  let c = List.fold_left (fun c f -> f c) default transformers in
  let location =
    Option.fold ~none:Arm_expression.resource_group_location
      ~some:Location.to_expression c.location
  in
  let resources = List.concat_map (fun emit -> emit ~location) c.resources in
  match first_duplicate resources with
  | Some id -> Error (Error.Arm (Duplicate_resource id))
  | None ->
      Ok
        (Deployment.build
           (Deployment.add_resources resources
            :: List.map Deployment.add_parameter c.parameters
           @ List.map Deployment.add_variable c.variables
           @ List.map Deployment.add_output c.outputs))

let quick_write name = function
  | Ok deployment -> Deployment.write_file (name ^ ".json") deployment
  | Error e ->
      prerr_endline (Error.to_string e);
      exit 1
