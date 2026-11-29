{ helpers, ... }:
{
  sig = "Condition -> Permission";
  doc = ''
    Keep the existing session when the shell condition succeeds.
  '';
  impl = condition: state: state // { newSession = helpers.notCondition condition; };
}
