#!/bin/sh
set -eu
. module/support.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
tree="$tmp/module"
visible="$tmp/visible"
for rel in lib64/jni.so etc/public.libraries-xiaomi.txt etc/permissions/camera.xml etc/sysconfig/camera.xml etc/selinux/plat_seapp_contexts product/etc/device_features/thor.xml product/overlay/MiuiCameraOverlayLeicaed/theme.apk vendor/lib64/hw/camera.qcom.so vendor/lib64/libmis_plugin_vidhance.so; do
  case "$rel" in vendor/*|product/*) target="$visible/$rel";; *) target="$visible/system/$rel";; esac
  mkdir -p "$(dirname "$tree/$rel")" "$(dirname "$target")"
  echo fixture > "$tree/$rel"
  cp "$tree/$rel" "$target"
done
thor_verify_hybrid_files "$tree" "$visible"
echo old > "$visible/vendor/lib64/hw/camera.qcom.so"
if mismatch=$(thor_verify_hybrid_files "$tree" "$visible"); then exit 1; fi
[ "$mismatch" = /vendor/lib64/hw/camera.qcom.so ]
rm "$visible/product/etc/device_features/thor.xml"
if mismatch=$(thor_verify_hybrid_files "$tree" "$visible"); then exit 1; fi
[ "$mismatch" = /product/etc/device_features/thor.xml ]
echo 'PASS: Complete mount, stale vendor HAL and missing product feature.'
