jailNixCfg@{
  pkgs,
  additionalCombinators ? _: { },
  basePermissions ? null,
  bubblewrapPackage ? null,
  config ? import ../config.nix,
  ...
}:
let
  inherit (pkgs) lib;

  helpers = import ./helpers.nix pkgs;

  defaults = (import ../config.nix).executables;
  executables = lib.mapAttrs (
    name: source:
    if builtins.elem source [ "host" "nixpkgs" ] then source
    else throw "jail.nix: executables.${name} must be host or nixpkgs"
  ) (defaults // (config.executables or { }));
  hostBubblewrap = bubblewrapPackage == null && executables.bubblewrap == "host";
  allHost = hostBubblewrap
    && lib.all (name: executables.${name} == "host") [ "bash" "coreutils" "shadow" ];
  builtinCombinators = (import ./combinators.nix (jailNixCfg // { inherit executables; }) jail).combinators;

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

  render =
    standalone: name: exe: permissions:
    let
      initialState = {
        name = name;
        cmd =
          if hostBubblewrap then ''"$jail_bwrap"''
          else lib.getExe (if bubblewrapPackage == null then pkgs.bubblewrap else bubblewrapPackage);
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
      (normalizePermissionsToList (
        if jailNixCfg ? basePermissions then basePermissions
        else if standalone then combinators: with combinators; [ base fake-passwd ]
        else import ./base-permissions.nix pkgs
      ))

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
          ${lib.optionalString hostBubblewrap ''
            if ! jail_bwrap=$(type -P bwrap); then
              printf '%s\n' 'jail.nix: host bwrap is required on PATH' >&2
              exit 1
            fi
          ''}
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
      ]
    );

  hostScript = text: ''
    #!/usr/bin/env bash
    set -euo pipefail
    ${text}
  '';

  jail = name: exe: permissions:
    let
      text = render false name exe permissions;
      runtimeInputs = lib.optional (executables.coreutils == "nixpkgs") pkgs.coreutils;
      jailed =
        if executables.bash == "host" then
          pkgs.writeTextFile {
            inherit name;
            destination = "/bin/${name}";
            executable = true;
            text = hostScript ''
              ${lib.optionalString (runtimeInputs != [ ]) "export PATH=${lib.makeBinPath runtimeInputs}:$PATH"}
              ${text}
            '';
            meta.mainProgram = name;
          }
        else pkgs.writeShellApplication { inherit name text runtimeInputs; };
    in
    jailed
    // lib.optionalAttrs (exe ? man) { inherit (exe) man; }
    // lib.optionalAttrs (exe ? shellPath) { inherit (exe) shellPath; }
    // lib.optionalAttrs (exe ? override) {
      override = overrideFn: jail name (exe.override overrideFn) permissions;
    };

  renderHostAppWith = { bindExecutable ? true }: name: hostPath: permissions:
    let
      script = hostScript (render true name hostPath (
        lib.optional bindExecutable (builtinCombinators.ro-bind hostPath hostPath)
        ++ map (path: builtinCombinators.try-ro-bind path path) [
          "/lib"
          "/lib32"
          "/lib64"
          "/usr/lib"
          "/usr/lib32"
          "/usr/lib64"
          "/etc/ld.so.cache"
        ]
        ++ normalizePermissionsToList permissions
      ));
    in
    if !allHost then
      throw "jail.nix: renderHostApp requires host executable settings and no Bubblewrap package override"
    else if !builtins.isString hostPath || !lib.hasPrefix "/" hostPath then
      throw "jail.nix: renderHostApp requires an absolute host executable path as a string"
    else if builtins.hasContext script || lib.hasInfix "/nix/store" script then
      throw "jail.nix: standalone scripts cannot reference the Nix store"
    else script;
in
{
  combinators = allCombinators;
  inherit renderHostAppWith;
  renderHostApp = renderHostAppWith {};
  __functor = _: jail;
}
