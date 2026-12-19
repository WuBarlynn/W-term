#!/usr/bin/env bash
# Verifies the six required release binaries (plus Linux tar.gz packages when
# present) and writes SHA256SUMS.txt.
# Usage: scripts/verify-release-artifacts.sh <version> <build> <release-dir>
set -euo pipefail
version="${1:?version required}"
build="${2:?build required}"
root="${3:?release directory required}"

arm="$root/wterm-macos-$version-$build-arm64.dmg"
intel="$root/wterm-macos-$version-$build-intel.dmg"
ipa="$root/wterm-ios-$version-$build-unsigned.ipa"
setup="$root/wterm-windows-$version-$build-setup.exe"
portable="$root/wterm-windows-$version-$build-portable.zip"
apk="$root/wterm-android-$version-$build.apk"
for file in "$arm" "$intel" "$ipa" "$setup" "$portable" "$apk"; do
  if [[ ! -s "$file" ]]; then
    printf 'Missing or empty release artifact: %s\n' "$file" >&2
    exit 1
  fi
done

linux_x64="$root/wterm-linux-$version-$build-x64.tar.gz"
linux_arm64="$root/wterm-linux-$version-$build-arm64.tar.gz"
linux_present=0
if [[ -e "$linux_x64" || -e "$linux_arm64" ]]; then
  linux_present=1
  for pair in "x86-64|x86_64:$linux_x64" "aarch64:$linux_arm64"; do
    pattern="${pair%%:*}"
    tarball="${pair#*:}"
    if [[ ! -s "$tarball" ]]; then
      printf 'Missing or empty Linux release artifact: %s\n' "$tarball" >&2
      exit 1
    fi
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/wterm-linux-verify.XXXXXX")"
    if ! tar -xzf "$tarball" -C "$tmp"; then
      rm -rf "$tmp"
      printf 'Unable to extract %s\n' "$tarball" >&2
      exit 1
    fi
    bundle="$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -1)"
    for required in       wterm lib/libapp.so lib/libflutter_linux_gtk.so lib/libwterm_core.so       data/icudtl.dat data/flutter_assets; do
      if [[ ! -e "$bundle/$required" ]]; then
        rm -rf "$tmp"
        printf 'Linux package %s missing %s\n' "$tarball" "$required" >&2
        exit 1
      fi
    done
    if [[ ! -x "$bundle/wterm" ]]; then
      rm -rf "$tmp"
      printf 'Linux package binary is not executable: %s\n' "$tarball" >&2
      exit 1
    fi
    if ! grep -aFq "$version ($build)" "$bundle/wterm"; then
      rm -rf "$tmp"
      printf 'Linux package %s lacks version %s (%s)\n' "$tarball" "$version" "$build" >&2
      exit 1
    fi
    for elf in wterm lib/libapp.so lib/libwterm_core.so; do
      info="$(file -b "$bundle/$elf")"
      if ! grep -Eiq "$pattern" <<< "$info"; then
        rm -rf "$tmp"
        printf 'Linux architecture mismatch in %s (%s): %s\n' "$tarball" "$elf" "$info" >&2
        exit 1
      fi
    done
    rm -rf "$tmp"
  done
fi

if [[ "$(uname -s)" == "Darwin" ]]; then
  for pair in "arm64:$arm" "x86_64:$intel"; do
    arch="${pair%%:*}"
    dmg="${pair#*:}"
    mount="$(mktemp -d "${TMPDIR:-/tmp}/wterm-dmg-mount.XXXXXX")"
    if ! hdiutil attach -nobrowse -readonly -mountpoint "$mount" "$dmg" >/dev/null; then
      printf 'Unable to mount %s\n' "$dmg" >&2
      exit 1
    fi
    cleanup() {
      hdiutil detach "$mount" >/dev/null 2>&1 || true
      rmdir "$mount" 2>/dev/null || true
    }
    trap cleanup EXIT
    plist="$mount/W Term.app/Contents/Info.plist"
    binary="$mount/W Term.app/Contents/MacOS/W Term"
    [[ -f "$plist" ]] || { printf 'App bundle missing in %s\n' "$dmg" >&2; exit 1; }
    [[ -x "$binary" ]] || { printf 'App binary missing in %s\n' "$dmg" >&2; exit 1; }
    actual_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")
    actual_build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")
    [[ "$actual_version" == "$version" && "$actual_build" == "$build" ]] || {
      printf 'Version mismatch in %s: %s (%s)\n' "$dmg" "$actual_version" "$actual_build" >&2
      exit 1
    }
    actual_arch="$(lipo -archs "$binary")"
    [[ "$actual_arch" == *"$arch"* ]] || {
      printf 'Architecture mismatch in %s: expected %s, got %s\n' "$dmg" "$arch" "$actual_arch" >&2
      exit 1
    }
    cleanup
    trap - EXIT
  done
fi

if [[ "$(uname -s)" == "Darwin" || "$(uname -s)" == "Linux" ]]; then
  unzip -l "$ipa" | grep -E 'Payload/.*\.app/Info\.plist' >/dev/null || {
    printf 'IPA has no Payload app: %s\n' "$ipa" >&2
    exit 1
  }
  unzip -l "$portable" | grep -E '[[:space:]/]wterm\.exe$' >/dev/null || {
    printf 'Portable ZIP has no wterm.exe: %s\n' "$portable" >&2
    exit 1
  }
  unzip -l "$apk" | grep -E '[[:space:]]classes\.dex$' >/dev/null || {
    printf 'Android APK has no classes.dex: %s\n' "$apk" >&2
    exit 1
  }
  unzip -l "$apk" | grep -E 'lib/.*/libwterm_core\.so$' >/dev/null || {
    printf 'Android APK has no Rust core: %s\n' "$apk" >&2
    exit 1
  }
fi

checksum_files=(
  "wterm-macos-$version-$build-arm64.dmg"
  "wterm-macos-$version-$build-intel.dmg"
  "wterm-ios-$version-$build-unsigned.ipa"
  "wterm-windows-$version-$build-setup.exe"
  "wterm-windows-$version-$build-portable.zip"
  "wterm-android-$version-$build.apk"
)
if [[ "$linux_present" == "1" ]]; then
  checksum_files+=(
    "wterm-linux-$version-$build-x64.tar.gz"
    "wterm-linux-$version-$build-arm64.tar.gz"
  )
fi
(
  cd "$root"
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "${checksum_files[@]}" > SHA256SUMS.txt
  else
    sha256sum "${checksum_files[@]}" > SHA256SUMS.txt
  fi
)
printf 'Release artifacts verified: %s (%s)\n' "$version" "$build"
