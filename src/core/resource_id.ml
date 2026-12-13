type group =
  | Current
  | Group of { subscription : Name.t option; resource_group : Name.t }
  | Full of Name.t
  | Extension of t

and t = { type_name : string; segments : Name.t list; group : group }

let split = function
  | Name.Literal s ->
      List.map (fun s -> Name.Literal s) (String.split_on_char '/' s)
  | name -> [ name ]

let of_name ~type_name name =
  { type_name; segments = split name; group = Current }

let in_group ?subscription ~resource_group ~type_name name =
  {
    (of_name ~type_name name) with
    group = Group { subscription; resource_group };
  }

let of_expression ~type_name id = { type_name; segments = []; group = Full id }

let of_parameter ?default ?description ~type_name name =
  of_expression ~type_name (Name.param ?default ?description name)

let subnet_param ?default ?description name =
  of_parameter ?default ?description
    ~type_name:"Microsoft.Network/virtualNetworks/subnets" name

let private_dns_zone_param ?default ?description name =
  of_parameter ?default ?description
    ~type_name:"Microsoft.Network/privateDnsZones" name

let extension ~scope ~type_name name =
  { (of_name ~type_name name) with group = Extension scope }

let make ~type_name name = of_name ~type_name (Literal name)

let child parent ~type_name name =
  match parent.group with
  | Full id ->
      let child_type =
        List.nth
          (String.split_on_char '/' type_name)
          (List.length (String.split_on_char '/' type_name) - 1)
      in
      {
        parent with
        type_name;
        group =
          Full (Name.Concat [ id; Literal ("/" ^ child_type ^ "/"); name ]);
      }
  | Current | Group _ | Extension _ ->
      { parent with type_name; segments = parent.segments @ split name }

let type_name t = t.type_name
let segments t = t.segments

let group_arguments t =
  match t.group with
  | Current | Full _ | Extension _ -> []
  | Group { subscription; resource_group } ->
      Option.to_list subscription @ [ resource_group ]

let full t =
  match t.group with
  | Full id -> Some id
  | Current | Group _ | Extension _ -> None

let scope t =
  match t.group with
  | Extension scope -> Some scope
  | Current | Group _ | Full _ -> None

let is_external t =
  match t.group with Current | Extension _ -> false | Group _ | Full _ -> true

let parts = function Name.Concat parts -> parts | name -> [ name ]

let merge_literals parts =
  List.fold_right
    (fun part merged ->
      match (part, merged) with
      | Name.Literal a, Name.Literal b :: rest -> Name.Literal (a ^ b) :: rest
      | _ -> part :: merged)
    parts []

let rec name t =
  match t.group with
  | Full id -> id
  | Current | Group _ | Extension _ -> joined_name t

and joined_name t =
  let separated =
    List.concat
      (List.mapi
         (fun i segment ->
           if i = 0 then parts segment else Name.Literal "/" :: parts segment)
         t.segments)
  in
  match merge_literals separated with [ name ] -> name | parts -> Concat parts

let rec relative t =
  match t.group with
  | Full id -> id
  | Extension scope -> (
      match
        merge_literals
          (parts (relative scope)
          @ (Name.Literal "/providers/" :: parts (relative_name t)))
      with
      | [ name ] -> name
      | parts -> Concat parts)
  | Current | Group _ -> relative_name t

and relative_name t =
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

let rec equal_group a b =
  match (a, b) with
  | Current, Current -> true
  | Group a, Group b ->
      Option.equal Name.equal a.subscription b.subscription
      && Name.equal a.resource_group b.resource_group
  | Full a, Full b -> Name.equal a b
  | Extension a, Extension b -> equal a b
  | _ -> false

and equal a b =
  String.equal a.type_name b.type_name
  && List.equal Name.equal a.segments b.segments
  && equal_group a.group b.group
