{ ... }:
{
  sig = "String -> Condition -> Permission";
  doc = ''
    Share the given namespace at launch when the shell condition succeeds.
  '';
  impl = namespace: condition: state: state // {
    namespaces = state.namespaces // { ${namespace} = condition; };
  };
}
