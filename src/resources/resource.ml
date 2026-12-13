type 'state t = {
  id : Azf.Resource_id.t;
  state : 'state;
  emit : location:Azf.Arm_expression.t -> Azf.Arm_resource.t list;
}

let make ~id state emit = { id; state; emit }
let state t = t.state
let resource_id t = t.id

let to_arm_resources ?(location = Azf.Arm_expression.resource_group_location) t
    =
  t.emit ~location
