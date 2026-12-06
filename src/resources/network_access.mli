(** Whether a resource accepts traffic from the public internet, emitted as
    [publicNetworkAccess]. *)

type t = Enabled | Disabled

val to_string : t -> string
(** ["Enabled"] or ["Disabled"]. *)
