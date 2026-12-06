open Azf

let make ?condition ?(depends_on = []) ?(expressions = []) ~api_version ~parent
    id properties : Arm_resource.t =
  {
    id;
    condition;
    identity = None;
    api_version;
    location = None;
    tags = [];
    sku = None;
    kind = None;
    depends_on;
    references =
      parent :: List.concat_map Arm_expression.resource_ids expressions;
    parameters = List.concat_map Arm_expression.parameters expressions;
    variables = List.concat_map Arm_expression.variables expressions;
    properties;
  }
