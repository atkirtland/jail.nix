{
  combinators,
  pkgs,
  executables,
  helpers,
  ...
}:
let
  inherit (combinators)
    add-runtime
    add-path
    add-pkg-deps
    ro-bind
    compose
    fwd-env
    try-fwd-env
    unsafe-add-raw-args
    ;
in
{
  sig = "Permission";
  includedInBasePermissions = true;
  doc = ''
    This sets up a basic minimal set of permissions that a lot of software will
    need.

    This combinator:

      * Sets up a fake proc at `/proc` (Using `--proc /proc` bwrap args)
      * Sets up a fake dev at `/dev` (Using `--dev /dev` bwrap args)
      * Sets up a tmpfs at `/tmp` (Using `--tmpfs /tmp` bwrap args)
      * Sets up a tmpfs at your home (Using `--tmpfs ~` bwrap args)
      * With nixpkgs coreutils, adds it to the package deps (`add-pkg-deps [ pkgs.coreutils ]`)
      * Binds `/bin/sh` from the configured Bash source and adds `/bin` to `$PATH`
        (`ro-bind "''${pkgs.bash}/bin/sh" "/bin/sh"`)
      * Clears the environment except `LANG`, `HOME` and `TERM`

    This is included in the base permissions by default so you shouldn't need
    to include it unless you override base permissions. It is exposed as a
    combinator (like the other default included combinators) so that you can
    use it in a custom
    [`basePermissions`](advanced-configuration.md#basepermissions).
  '';
  impl = compose ([
    (unsafe-add-raw-args "--proc /proc")
    (unsafe-add-raw-args "--dev /dev")
    (unsafe-add-raw-args "--tmpfs /tmp")
    (unsafe-add-raw-args "--tmpfs ~")
  ] ++ (if executables.bash == "host" then [
    (add-runtime (builtins.readFile ../scripts/host-shell.sh))
    (add-path "/bin")
  ] else [
    (ro-bind "${pkgs.bash}/bin/sh" "/bin/sh")
    (add-path "/bin")
    (helpers.pushState "additionalRuntimeClosures" pkgs.bash)
  ]) ++ pkgs.lib.optional (executables.coreutils == "nixpkgs") (add-pkg-deps [ pkgs.coreutils ]) ++ [
    (unsafe-add-raw-args "--clearenv")
    ((if executables.bash == "host" then try-fwd-env else fwd-env) "LANG")
    (fwd-env "HOME")
    ((if executables.bash == "host" then try-fwd-env else fwd-env) "TERM")
  ]);
}
