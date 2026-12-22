#!/usr/bin/env bash
# Packages a Flutter Linux release bundle for Ubuntu x64 or arm64.
# Usage: scripts/package-linux.sh <version> <build> <x64|arm64> [bundle-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:?version required}"
build="${2:?build required}"
arch="${3:?arch required}"
bundle="${4:-build/linux/$arch/release/bundle}"

case "$arch" in
  x64) machine_pattern='x86-64|x86_64' ;;
  arm64) machine_pattern='aarch64' ;;
  *)
    printf 'Unsupported Linux architecture: %s\n' "$arch" >&2
    exit 1
    ;;
esac

for required in \
  wterm \
  lib/libapp.so \
  lib/libflutter_linux_gtk.so \
  lib/libwterm_core.so \
  data/icudtl.dat \
  data/flutter_assets; do
  if [[ ! -e "$bundle/$required" ]]; then
    printf 'Missing Linux bundle file: %s/%s\n' "$bundle" "$required" >&2
    exit 1
  fi
done
if [[ ! -x "$bundle/wterm" ]]; then
  printf 'Linux binary is not executable: %s/wterm\n' "$bundle" >&2
  exit 1
fi
if ! grep -aFq "$version ($build)" "$bundle/wterm"; then
  printf 'Linux binary lacks embedded build version %s (%s)\n' "$version" "$build" >&2
  exit 1
fi
for elf in wterm lib/libapp.so lib/libwterm_core.so; do
  info="$(file -b "$bundle/$elf")"
  if ! printf '%s' "$info" | grep -Eiq "$machine_pattern"; then
    printf 'Architecture mismatch in %s: expected %s, got %s\n' \
      "$elf" "$arch" "$info" >&2
    exit 1
  fi
done

stage="$(mktemp -d "${TMPDIR:-/tmp}/wterm-linux-stage.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
name="wterm-$version-$build-$arch"
mkdir -p "$stage/$name"
cp -a "$bundle/." "$stage/$name/"
cp LICENSE "$stage/$name/LICENSE"
cp linux/dev.wterm.wterm.desktop "$stage/$name/wterm.desktop"
cat > "$stage/$name/README-linux.txt" <<EOF
W Term $version ($build) for Ubuntu Linux ($arch)

Run:
  ./wterm
(on a desktop session with GTK 3, OpenSSL 3, libsecret and AppIndicator)

Ubuntu runtime packages:
  sudo apt install libgtk-3-0 libsecret-1-0 libayatana-appindicator3-1 libssl3 gnome-keyring

The bundle resolves its libraries relative to the executable; keep the
directory intact when moving or updating it.

Deep links (wterm://, ssh://, xshell://, iterm2:): pass the URL as the launch
argument, or install wterm.desktop with an absolute Exec path into
~/.local/share/applications and run:
  xdg-mime default wterm.desktop x-scheme-handler/wterm x-scheme-handler/ssh x-scheme-handler/xshell x-scheme-handler/iterm2
  update-desktop-database ~/.local/share/applications
EOF

dist="${WTERM_LINUX_DIST:-$PWD/build/linux/dist}"
mkdir -p "$dist"
out="$dist/wterm-linux-$version-$build-$arch.tar.gz"
tar -czf "$out" -C "$stage" "$name"
printf 'Linux package: %s\n' "$out"
