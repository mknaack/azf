type t = { type_name : string; segments : Name.t list }

let split = function
  | Name.Literal s ->
      List.map (fun s -> Name.Literal s) (String.split_on_char '/' s)
  | name -> [ name ]

let of_name ~type_name name = { type_name; segments = split name }
let make ~type_name name = of_name ~type_name (Literal name)

let child parent ~type_name name =
  { type_name; segments = parent.segments @ split name }

let type_name t = t.type_name
let segments t = t.segments
let parts = function Name.Concat parts -> parts | name -> [ name ]

let merge_literals parts =
  List.fold_right
    (fun part merged ->
      match (part, merged) with
      | Name.Literal a, Name.Literal b :: rest -> Name.Literal (a ^ b) :: rest
      | _ -> part :: merged)
    parts []

let name t =
  let separated =
    List.concat
      (List.mapi
         (fun i segment ->
           if i = 0 then parts segment else Name.Literal "/" :: parts segment)
         t.segments)
  in
  match merge_literals separated with [ name ] -> name | parts -> Concat parts

let relative t =
  let namespace, types =
    match String.split_on_char '/' t.type_name with
    | namespace :: types -> (namespace, types)
    | [] -> (t.type_name, [])
  in
  let parts =
    Name.Literal namespace
    :: List.concat
         (List.mapi
            (fun i segment ->
              let type_part = Option.value (List.nth_opt types i) ~default:"" in
              Name.Literal ("/" ^ type_part ^ "/") :: parts segment)
            t.segments)
  in
  match merge_literals parts with [ name ] -> name | parts -> Concat parts

let equal a b =
  String.equal a.type_name b.type_name
  && List.equal Name.equal a.segments b.segments
