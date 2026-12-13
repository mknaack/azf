(** Typed reference to an ARM resource, used for [dependsOn] and [resourceId()]
    expressions instead of raw strings.

    A resource id has one name segment per level, e.g. a Cosmos DB container has
    the account, database and container names. Each segment is a {!Name.t}, so
    it can be a literal or an expression. *)

type t

val make : type_name:string -> string -> t
(** [make ~type_name name], e.g.
    [make ~type_name:"Microsoft.Storage/storageAccounts" "mystorage"]. Child
    resources use the full ["parent/child"] name, which becomes one
    [resourceId()] argument per segment. *)

val of_name : type_name:string -> Name.t -> t
(** A literal name is split on ["/"] like {!make}; an expression is one segment,
    e.g. [of_name ~type_name:"Microsoft.Web/sites" (Parameter site)] is
    [resourceId('Microsoft.Web/sites', parameters('siteName'))]. *)

val in_group :
  ?subscription:Name.t ->
  resource_group:Name.t ->
  type_name:string ->
  Name.t ->
  t
(** A resource in another resource group (and subscription), e.g. a hub
    network's subnet. Emitted as [resourceId(sub, rg, 'type', ...)]. *)

val of_expression : type_name:string -> Name.t -> t
(** A full resource id, e.g. [of_expression ~type_name (Parameter subnet_id)].
    Emitted as-is instead of as a [resourceId()] call. *)

val of_parameter :
  ?default:string -> ?description:string -> type_name:string -> string -> t
(** Shorthand for
    [of_expression ~type_name (Name.param ?default ?description name)]. *)

val subnet_param : ?default:string -> ?description:string -> string -> t
(** A full subnet resource id from a string parameter
    (["Microsoft.Network/virtualNetworks/subnets"]). *)

val private_dns_zone_param :
  ?default:string -> ?description:string -> string -> t
(** A full private DNS zone resource id from a string parameter
    (["Microsoft.Network/privateDnsZones"]). *)

val extension : scope:t -> type_name:string -> Name.t -> t
(** An extension resource applied to [scope], e.g. diagnostic settings on a web
    app. Emitted as [extensionResourceId(resourceId(...), 'type', 'name')], and
    as the resource's [scope]. *)

val scope : t -> t option
(** The [scope] given to {!extension}. *)

val is_external : t -> bool
(** Made by {!in_group} or {!of_expression}. Such resources are never deployed
    by the same template, so they are never added to [dependsOn]. *)

val child : t -> type_name:string -> Name.t -> t
(** [child parent ~type_name name] adds a segment to [parent], e.g. a SQL
    database of a Cosmos DB account with
    [~type_name:"Microsoft.DocumentDB/databaseAccounts/sqlDatabases"]. A child
    of an {!of_expression} id appends ["/<child type>/<name>"] to it. *)

val type_name : t -> string
val segments : t -> Name.t list

val group_arguments : t -> Name.t list
(** The subscription and resource group given to {!in_group}, otherwise []. *)

val full : t -> Name.t option
(** The id given to {!of_expression}. *)

val name : t -> Name.t
(** The full resource name, with segments joined by ["/"]: a [Literal] when all
    segments are literal, otherwise a [Concat], e.g.
    [[concat(parameters('account'), '/shop')]]. *)

val relative : t -> Name.t
(** The type and name segments interleaved, the form [scope] takes for an
    extension resource, e.g. ["Microsoft.Web/sites/myapp"] or
    [[concat('Microsoft.DocumentDB/databaseAccounts/', parameters('account'),
     '/sqlDatabases/shop')]]. *)

val equal : t -> t -> bool
(** Same type, segments and resource group ({!Name.equal}). *)
