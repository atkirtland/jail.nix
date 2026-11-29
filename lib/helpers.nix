pkgs: rec {
  dataDir = "~/.local/share/jail.nix";

  dataDirSubPath = subPath: "${dataDir}/${escape subPath}";

  noescape = value: { _noescape = value; };

  escape =
    rawOrStr:
    if builtins.typeOf rawOrStr == "set" && rawOrStr ? _noescape then
      rawOrStr._noescape
    else
      pkgs.lib.strings.escapeShellArg rawOrStr;

  condition = value:
    if builtins.isBool value then
      (if value then "true" else "false")
    else if builtins.isString value && value != "" then
      value
    else
      throw "jail.nix: expected a boolean or a shell condition";

  notCondition = value:
    if builtins.isBool value then !value else "! { ${condition value}; }";

  bindPath = value:
    if builtins.isAttrs value && value ? _runtimeVar then
      "\"\${${value._runtimeVar}:?jail.nix: required bind path is unset or empty}\""
    else
      escape (if builtins.isPath value then "${value}" else value);

  pushState =
    key: toPush: state:
    state // { ${key} = state.${key} ++ [ toPush ]; };
}
