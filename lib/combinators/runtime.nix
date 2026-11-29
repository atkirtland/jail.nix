{ lib, ... }:
{
  sig = "{ var :: String -> PathValue }";
  doc = ''
    Use `runtime.var "name"` as a bind source or destination to read a shell
    variable at launch. The selected bind fails if the variable is unset or
    empty.
  '';
  impl.var = name:
    assert lib.assertMsg (lib.isValidPosixName name) "jail.nix: invalid runtime variable name";
    { _runtimeVar = name; };
}
