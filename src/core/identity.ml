type t =
  | None_
  | System_assigned
  | User_assigned of Resource_id.t list
  | System_and_user_assigned of Resource_id.t list

let resource_ids = function
  | None_ | System_assigned -> []
  | User_assigned ids | System_and_user_assigned ids -> ids

let yojson_of_t ~resource_type identity =
  let type_name =
    match identity with
    | None_ -> "None"
    | System_assigned -> "SystemAssigned"
    | User_assigned _ -> "UserAssigned"
    | System_and_user_assigned _ ->
        (* Cosmos DB's API only accepts the form without a space. *)
        if String.starts_with ~prefix:"Microsoft.DocumentDB/" resource_type then
          "SystemAssigned,UserAssigned"
        else "SystemAssigned, UserAssigned"
  in
  let user_assigned =
    match resource_ids identity with
    | [] -> []
    | ids ->
        [
          ( "userAssignedIdentities",
            `Assoc
              (List.map
                 (fun id ->
                   (Arm_expression.to_string (Resource_id id), `Assoc []))
                 ids) );
        ]
  in
  `Assoc (("type", `String type_name) :: user_assigned)
