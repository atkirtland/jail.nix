{ helpers, lib, ... }:
{
  sig = "Condition -> Permission -> Permission";
  doc = ''
    Emit arguments only when a shell condition succeeds. The permission must
    emit arguments directly, without changing launcher settings or deferring
    work. Store dependencies are included regardless of the condition.
  '';
  impl = condition: permission: state:
    let
      unconditional = condition == true;
      branch = permission (state // {
        runtime = "";
        includedOnce = if unconditional then state.includedOnce else [ ];
        additionalRuntimeClosures = [ ];
      });
      settings = [
        "name" "cmd" "entry" "argv" "newSession" "dieWithParent" "hostname"
        "env" "namespaces" "cleanup" "dbusPermissions" "seccompPermissions"
      ];
    in
    assert lib.assertMsg (
      builtins.length branch.deferredPermissions == builtins.length state.deferredPermissions
      && lib.all (key: branch.${key} == state.${key}) settings
    ) "jail.nix: when expects an argument-emitting permission";
    state // {
      runtime = state.runtime + (
        if unconditional then branch.runtime else ''
          if ${helpers.condition condition}; then
            :
            ${branch.runtime}
          fi
        ''
      );
      includedOnce = if unconditional then branch.includedOnce else state.includedOnce;
      additionalRuntimeClosures = state.additionalRuntimeClosures ++ branch.additionalRuntimeClosures;
    };
}
