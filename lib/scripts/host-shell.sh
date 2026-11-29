if ! jail_shell=$(type -P bash) || ! jail_ldd=$(type -P ldd); then
  printf '%s\n' 'jail.nix: host bash and ldd are required on PATH' >&2
  exit 1
fi

if ! jail_shell_dependencies=$(LC_ALL=C "$jail_ldd" "$jail_shell" 2>&1); then
  case "$jail_shell_dependencies" in
    *"not a dynamic executable"* | *"statically linked"*) jail_shell_dependencies= ;;
    *) printf '%s\n' "$jail_shell_dependencies" >&2; exit 1 ;;
  esac
fi

BWRAP_ARGS+=(--ro-bind "$jail_shell" /bin/sh)
while IFS= read -r jail_dependency; do
  case "$jail_dependency" in
    *" => not found"*)
      printf 'jail.nix: host shell dependency missing: %s\n' "$jail_dependency" >&2
      exit 1
      ;;
    *" => "*) jail_dependency=${jail_dependency#* => } ;;
  esac
  jail_dependency=${jail_dependency#"${jail_dependency%%[![:space:]]*}"}
  jail_dependency=${jail_dependency% (*}
  if [[ "$jail_dependency" == /* ]]; then
    BWRAP_ARGS+=(--ro-bind "$jail_dependency" "$jail_dependency")
  fi
done <<< "$jail_shell_dependencies"
