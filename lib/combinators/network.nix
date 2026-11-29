{ combinators, ... }:
{
  sig = "Permission";
  doc = ''
    Grants network access to the jail.

    This also exposes everything required to allow TLS connections.

    You can set your desired hostname with [set-hostname](#set-hostname). The
    default is `jail`.
  '';
  impl = combinators.network-when true;
}
