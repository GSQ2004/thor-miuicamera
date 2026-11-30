#!/system/bin/sh
# Runs before PackageManager starts. Back up only MiuiCamera parser entries.
thor_refresh_parser() {
  [ -f "$MODPATH/refresh-pending" ] || return 0
  thor_state_dir || return 1
  thor_cache_backup=$(mktemp -d "$THOR_STATE/parser.XXXXXX") || return 1
  chmod 0700 "$thor_cache_backup"
  find /data/system/package_cache -mindepth 2 -maxdepth 2 -type f -name 'MiuiCamera-*' 2>/dev/null > "$thor_cache_backup/candidates.txt"
  thor_cache_ok=true
  while IFS= read -r thor_entry; do
    thor_base=${thor_entry##*/}
    # Exact package directory cache name; excludes MiuiCameraOverlayLeicaed.
    printf '%s\n' "$thor_base" | grep -Eq '^MiuiCamera-[0-9]+--?[0-9]+$' || continue
    [ ! -L "$thor_entry" ] || { thor_cache_ok=false; continue; }
    thor_parent=${thor_entry%/*}; thor_parent=${thor_parent##*/}
    mkdir -p "$thor_cache_backup/$thor_parent" || { thor_cache_ok=false; continue; }
    if cp -p "$thor_entry" "$thor_cache_backup/$thor_parent/$thor_base" && \
       cmp -s "$thor_entry" "$thor_cache_backup/$thor_parent/$thor_base"; then
      rm -f "$thor_entry" || thor_cache_ok=false
    else thor_cache_ok=false; fi
  done < "$thor_cache_backup/candidates.txt"
  chmod -R go-rwx "$thor_cache_backup"
  touch "$MODPATH/system/priv-app/MiuiCamera" || return 1
  [ "$thor_cache_ok" = true ]
}
