{
  combinators,
  helpers,
  pkgs,
  executables,
  ...
}:
let
  inherit (combinators)
    add-runtime
    compose
    noescape
    ro-bind
    ;
  hostShadow = executables.shadow == "host";
  dataDir = if hostShadow then "${helpers.dataDir}/host-passwd" else helpers.dataDir;
  passwd = "${dataDir}/passwd";
  group = "${dataDir}/group";
  loginShell = if hostShadow then "/nonexistent" else "${pkgs.shadow}/bin/nologin";
in
{
  sig = "Permission";
  includedInBasePermissions = true;
  doc = ''
    Generates and mounts  fake `/etc/passwd` and `/etc/group` files in the jail.

    The fake `/etc/passwd` and `/etc/group` files contains a root user, and
    forward the calling user's user id, username, group id and group name.

    If you do not want to hide the users and groups that exist on your system,
    you may consider just bind mounting `/etc/passwd` and `/etc/group` inside
    the jail instead.
  '';
  impl = compose [
    (add-runtime ''
      if [ ! -e ${passwd} ] || [ ! -e ${group} ]; then
        ${pkgs.lib.optionalString (executables.coreutils == "host") ''
          if ! type -P id >/dev/null || ! type -P mkdir >/dev/null; then
            printf '%s\n' 'jail.nix: host id and mkdir are required on PATH' >&2
            exit 1
          fi
        ''}
        NOLOGIN=${loginShell}
        mkdir -p ${dataDir}
        echo "root:x:0:0:System administrator:/root:$NOLOGIN" > ${passwd}
        echo "$(id -un):x:$(id -u):$(id -g)::$HOME:$NOLOGIN" >> ${passwd}
        echo "root:x:0:" > ${group}
        echo "$(id -gn):x:$(id -g):" >> ${group}
      fi
    '')
    (ro-bind (noescape passwd) "/etc/passwd")
    (ro-bind (noescape group) "/etc/group")
  ];
}
