jail_dbus_error() {
  printf 'jail.nix: %s\n' "$*" >&2
  exit 1
}

jail_dbus_start() {
  local proxy=$1 dbus_send=$2 address encoded socket prefix hex decoded fd ready attempt
  address=${DBUS_SESSION_BUS_ADDRESS:-unix:path=${XDG_RUNTIME_DIR:-/run/user/$UID}/bus}
  local address_pattern='^unix:path=(/[^,;]+)(,guid=[[:xdigit:]]+)?$'
  [[ "$address" =~ $address_pattern ]] ||
    jail_dbus_error 'the session bus must use a Unix pathname socket'

  # D-Bus addresses percent-encode bytes that are special in addresses.
  encoded=${BASH_REMATCH[1]}
  socket=
  while [[ "$encoded" == *%* ]]; do
    prefix=${encoded%%\%*}
    encoded=${encoded#*\%}
    hex=${encoded:0:2}
    [[ "$hex" =~ ^[[:xdigit:]]{2}$ && "$hex" != 00 ]] ||
      jail_dbus_error 'invalid escape in the session bus address'
    printf -v decoded '%b' "\\x$hex"
    socket+=$prefix$decoded
    encoded=${encoded:2}
  done
  socket+=$encoded
  [[ -S "$socket" ]] || jail_dbus_error 'the session bus socket is unavailable'

  export JAIL_DBUS_HOST_SOCKET="$socket"
  JAIL_DBUS_DIR=$(mktemp -d /tmp/jail-nix-dbus.XXXXXXXX)
  export JAIL_DBUS_DIR
  mkfifo "$JAIL_DBUS_DIR/ready"
  exec {fd}<>"$JAIL_DBUS_DIR/ready"
  "$proxy" "$address" "$JAIL_DBUS_DIR/bus" --fd="$fd" --filter "${jail_dbus_rules[@]}" &
  jail_dbus_pid=$!
  for ((attempt=0; attempt<50; attempt++)); do
    if IFS= read -r -t 0.1 -n 1 -u "$fd" ready; then
      break
    fi
    kill -0 "$jail_dbus_pid" 2>/dev/null ||
      jail_dbus_error 'the D-Bus proxy exited during startup'
  done
  exec {fd}>&-
  [[ -n "${ready:-}" && -S "$JAIL_DBUS_DIR/bus" ]] ||
    jail_dbus_error 'the D-Bus proxy did not become ready'
  timeout --kill-after=1s 3s "$dbus_send" --bus="unix:path=$JAIL_DBUS_DIR/bus" --print-reply --reply-timeout=2000 \
    --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.ListNames >/dev/null ||
    jail_dbus_error 'the D-Bus proxy could not reach the session bus'
}
