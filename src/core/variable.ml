type t = Arm_expression.variable = { name : string; value : Arm_expression.t }

let make name value = { name; value }
let of_name = Arm_expression.of_name_variable
