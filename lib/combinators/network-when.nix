{ combinators, ... }:
let
  inherit (combinators)
    compose
    escape
    include-once
    runtime-deep-ro-bind
    share-ns-when
    time-zone
    try-readonly
    unsafe-add-raw-args
    when
    write-text
    ;
in
{
  sig = "Condition -> Permission";
  doc = ''
    Grants network access and TLS resources when a shell condition succeeds.

    You can set your desired hostname with [set-hostname](#set-hostname). The
    default is `jail`.
  '';
  impl = condition: include-once "network" (
    state:
    compose [
      (share-ns-when "net" condition)
      (when condition (compose [
        time-zone
        (runtime-deep-ro-bind "/etc/hosts")
        (runtime-deep-ro-bind "/etc/nsswitch.conf")
        (runtime-deep-ro-bind "/etc/resolv.conf")
        (runtime-deep-ro-bind "/etc/ssl")
        (try-readonly "/run/systemd/resolve")
        (write-text "/etc/hostname" "${state.hostname}\n")
        (unsafe-add-raw-args "--hostname ${escape state.hostname}")
      ]))
    ] state
  );
}
