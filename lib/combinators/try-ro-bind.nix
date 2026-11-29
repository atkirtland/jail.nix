{ combinators, helpers, ... }:
let
  inherit (combinators) unsafe-add-raw-args;
  inherit (helpers) bindPath;
in
{
  sig = "PathValue -> PathValue -> Permission";
  doc = ''
    Binds the specified path on the host to a path in the jail as read-only
    if it exists.

    Both paths can be literal paths or values such as `runtime.var "target_dir"`.

    Example:
    ```nix
    # Binds /foo on the host to /bar in the jail if /foo exists
    try-ro-bind "/foo" "/bar"
    ```
  '';
  impl = from: to: unsafe-add-raw-args "--ro-bind-try ${bindPath from} ${bindPath to}";
}
