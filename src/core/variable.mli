(** Template variables. Any variable used in a resource, resource name or output
    expression (through {!Arm_expression.t.Variable} or {!Name.t.Variable}) is
    added to the template's [variables] block, as are the variables and
    parameters its value uses.

    {[
      let prefix =
        Variable.make "prefix"
          (Call ("toLower", [ Parameter (Parameter.string "env") ]))
    ]}

    Use a {!Name.variable} for a variable that appears in resource names. *)

type t = Arm_expression.variable = { name : string; value : Arm_expression.t }

val make : string -> Arm_expression.t -> t
val of_name : Name.variable -> t
