{
  combinators,
  executables,
  helpers,
  jail,
  lib,
  pkgs,
  ...
}:
let
  inherit (combinators) add-cleanup add-runtime compose defer include-once runtime rw-bind ro-bind;
  socketPath = "/run/jail.nix/dbus";
  ruleTypes = [ "own" "talk" "see" "call" "broadcast" ];

in
{
  sig = "{ enable? :: Condition, own? :: [String], talk? :: [String], see? :: [String], call? :: [String], broadcast? :: [String] } -> Permission";
  doc = ''
    Grants access to dbus, using
    [`xdg-dbus-proxy`](https://github.com/flatpak/xdg-dbus-proxy) to filter
    messages. With `executables.dbus = "host"`, the launcher runs the proxy
    and `dbus-send` from the host's PATH. The nixpkgs proxy runs in its own jail.

    The optional `enable` boolean or shell condition selects rules at launch.
    The remaining fields become filter arguments for `xdg-dbus-proxy`.
    When enabled, the jail receives the filtered session bus at `${socketPath}`.

    Example:
    ```
    dbus {
      talk = [
        "ca.desrt.dconf"
        "org.a11y.Bus"
        "org.freedesktop.DBus"
        "org.freedesktop.portal.*"
        "org.gtk.vfs"
        "org.gtk.vfs.*"
      ];
    }
    ```

    Multiple calls to `dbus` will only run a single xdg-dbus-proxy with a
    union of all passed own/talk/see/call/broadcast permissions. This makes
    it possible to write wrapper combinators for specific dbus permissions
    and use them in conjunction with each other.
  '';
  impl =
    {
      enable ? true,
      own ? [ ],
      talk ? [ ],
      see ? [ ],
      call ? [ ],
      broadcast ? [ ],
    }:
    compose [
      (helpers.pushState "dbusPermissions" {
        inherit enable own talk see call broadcast;
      })
      (include-once "dbus" (
        defer (
          state:
          let
            proxy = jail "xdg-dbus-proxy" pkgs.xdg-dbus-proxy [
              (ro-bind (runtime.var "JAIL_DBUS_HOST_SOCKET") (runtime.var "JAIL_DBUS_HOST_SOCKET"))
              (rw-bind (runtime.var "JAIL_DBUS_DIR") (runtime.var "JAIL_DBUS_DIR"))
            ];
            appendRules = rule: ''
              if ${helpers.condition rule.enable}; then
                jail_dbus_enabled=yes
                jail_dbus_rules+=(${lib.escapeShellArgs (lib.concatMap
                  (type: map (id: "--${type}=${id}") rule.${type}) ruleTypes)})
              fi
            '';
          in
          compose [
            (add-runtime ''
              jail_dbus_enabled=no
              jail_dbus_rules=()
              ${lib.concatMapStringsSep "\n" appendRules state.dbusPermissions}
              BWRAP_ARGS+=(--unsetenv DBUS_SESSION_BUS_ADDRESS)
              if [[ "$jail_dbus_enabled" == yes ]]; then
                ${builtins.readFile ../dbus-runtime.sh}
                ${if executables.dbus == "host" then ''
                  if ! jail_dbus_proxy=$(type -P xdg-dbus-proxy) ||
                     ! jail_dbus_send=$(type -P dbus-send); then
                    jail_dbus_error 'host xdg-dbus-proxy and dbus-send are required on PATH'
                  fi
                  jail_dbus_start "$jail_dbus_proxy" "$jail_dbus_send"
                '' else ''
                  jail_dbus_start ${lib.getExe proxy} ${lib.getExe' pkgs.dbus "dbus-send"}
                ''}
                BWRAP_ARGS+=(--ro-bind "$JAIL_DBUS_DIR/bus" ${socketPath}
                  --setenv DBUS_SESSION_BUS_ADDRESS unix:path=${socketPath})
              fi
            '')
            (add-cleanup ''
              if [[ -n "''${jail_dbus_pid:-}" ]]; then
                kill "$jail_dbus_pid" 2>/dev/null || true
                wait "$jail_dbus_pid" 2>/dev/null || true
              fi
              if [[ -n "''${JAIL_DBUS_DIR:-}" ]]; then
                rm -rf -- "$JAIL_DBUS_DIR"
              fi
            '')
          ] (state // { env = builtins.removeAttrs state.env [ "DBUS_SESSION_BUS_ADDRESS" ]; })
        )
      ))
    ];
}
