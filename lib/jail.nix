jailNixCfg@{
  pkgs,
  additionalCombinators ? _: { },
  basePermissions ? import ./base-permissions.nix pkgs,
  bubblewrapPackage ? pkgs.bubblewrap,
  ...
}:
let
  inherit (pkgs) lib;

  helpers = import ./helpers.nix pkgs;

  builtinCombinators = (import ./combinators.nix jailNixCfg jail).combinators;

  allCombinators = builtinCombinators // additionalCombinators builtinCombinators;

  normalizePermissionsToList =
    combinators:
    let
      t = builtins.typeOf combinators;
    in
    if t == "lambda" then
      combinators allCombinators
    else if t == "list" then
      combinators
    else if t == "null" then
      [ ]
    else
      throw "Unknown combinator type ${t}. Must be a function, list, or null";

  jail =
    name: exe: permissions:
    let
      initialState = {
        name = name;
        cmd = lib.getExe bubblewrapPackage;
        entry = if builtins.typeOf exe == "string" then lib.escapeShellArg exe else lib.getExe exe;
        argv = "\"$@\"";
        runtime = "";
        newSession = true;
        dieWithParent = true;
        hostname = "jail";
        env = { };
        namespaces = { };
        includedOnce = [ ]; # See include-once combinator
        cleanup = [ ]; # See cleanup combinator
        deferredPermissions = [ ]; # See defer combinator
        additionalRuntimeClosures = [ ]; # See bind-nix-store-runtime-closure
        dbusPermissions = [ ]; # See dbus combinator
        seccompPermissions = [ ]; # See add-seccomp combinator
        inherit initialState; # See reset combinator
      };
    in
    lib.pipe initialState (
      # Permissions shared by all invocations of jail
      (normalizePermissionsToList basePermissions)

      # Permissions for this specific jail
      ++ (normalizePermissionsToList permissions)

      # Permissions wrapped in `defer` combinator
      ++ [ (s: builtinCombinators.compose s.deferredPermissions s) ]

      # Finalize everything remaining in state into bwrap args
      ++ (with builtinCombinators; [
        (
          s:
          compose (map (
            ns: when (helpers.notCondition (s.namespaces.${ns} or false))
              (unsafe-add-raw-args "--unshare-${ns}")
          ) [ "user" "ipc" "pid" "net" "uts" "cgroup" ]) s
        )
        (s: when s.newSession (unsafe-add-raw-args "--new-session") s)
        (s: if s.dieWithParent then unsafe-add-raw-args "--die-with-parent" s else s)
        (
          s:
          lib.foldr (
            envVar:
            assert pkgs.lib.isValidPosixName envVar;
            unsafe-add-raw-args "--setenv ${envVar} ${s.env.${envVar}}"
          ) s (builtins.attrNames s.env)
        )
      ])

      # Build jailed app from state
      ++ [
        (state: ''
          BWRAP_ARGS=()
          RUNTIME_ARGS=()
          ${lib.optionalString (state.dbusPermissions != [ ]) "unset JAIL_DBUS_DIR jail_dbus_pid"}
          ${
            if builtins.length state.cleanup > 0 then
              ''
                function cleanup {
                  ${lib.concatStringsSep "\n" state.cleanup}
                }
                trap cleanup EXIT
              ''
            else
              ""
          }
          ${state.runtime}
          ${
            if builtins.length state.cleanup > 0 then "" else "exec "
          }${state.cmd} "''${BWRAP_ARGS[@]}" "''${RUNTIME_ARGS[@]}" -- ${state.entry} ${state.argv}
        '')
        (
          text:
          pkgs.writeShellApplication {
            inherit name text;
            runtimeInputs = [ pkgs.coreutils ];
          }
        )

        # Add additional properties on the jailed derivation
        (
          jailed:
          jailed
          # forward man pages
          // lib.optionalAttrs (exe ? man) { inherit (exe) man; }

          # forward `shellPath`
          // lib.optionalAttrs (exe ? shellPath) { inherit (exe) shellPath; }

          # forward `override`
          // lib.optionalAttrs (exe ? override) {
            override = overrideFn: jail name (exe.override overrideFn) permissions;
          }
        )
      ]
    );

in
{
  combinators = allCombinators;
  __functor = _: jail;
}
