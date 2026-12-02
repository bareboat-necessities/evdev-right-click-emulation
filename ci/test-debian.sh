#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
source "$repo/ci/debian-target.sh"
check_debian_target

output=$(cd -- "${1:-dist}" && pwd -P)
shopt -s nullglob
runtime=("$output"/evdev-rce_*_"$DEBIAN_ARCHITECTURE".deb)
sources=("$output"/evdev-rce-src_*_all.deb)
[[ ${#runtime[@]} -eq 1 ]]
version=$(dpkg-deb -f "${runtime[0]}" Version)
[[ "$version" =~ \+$suite_revision\+[0-9]{12}$ ]]

install_packages=("${runtime[0]}")
purge_packages=(evdev-rce)
if [[ "$DEBIAN_ARCHITECTURE" == amd64 ]]; then
    [[ ${#sources[@]} -eq 1 && $(dpkg-deb -f "${sources[0]}" Version) == "$version" ]]
    install_packages+=(dpkg-dev xz-utils "${sources[0]}")
    purge_packages+=(evdev-rce-src)
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update --error-on=any
apt-get install --yes --no-install-recommends "${install_packages[@]}"
[[ $(dpkg-query -W -f '${Architecture} ${Version}' evdev-rce) == "$DEBIAN_ARCHITECTURE $version" ]]
help=$(timeout 10s /usr/bin/evdev-rce --help)
grep -Fq 'Usage:' <<< "$help"
grep -Fq 'Runs evdev right-click emulation daemon.' <<< "$help"
cmp "$repo/rules/99-uinput.rules" /etc/udev/rules.d/99-uinput.rules
cmp "$repo/debian/evdev-rce.desktop" /usr/share/evdev-rce/evdev-rce.desktop

if [[ "$DEBIAN_ARCHITECTURE" == amd64 ]]; then
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    [[ $(dpkg-query -W -f '${Architecture} ${Version}' evdev-rce-src) == "all $version" ]]
    tar -xJf "$output/evdev-rce_${version}_source.tar.xz" -C "$work"
    dsc="evdev-rce_${version}.dsc"
    upstream=${version%-*}
    for file in "$dsc" "evdev-rce_${upstream}.orig.tar.xz" "evdev-rce_${version}.debian.tar.xz"; do
        cmp "$work/$file" "/usr/src/evdev-rce/$file"
    done
    dpkg-source --require-strong-checksums -x "/usr/src/evdev-rce/$dsc" "$work/unpacked"
    cmp "$repo/rce.c" "$work/unpacked/rce.c"
    [[ $(dpkg-parsechangelog -l "$work/unpacked/debian/changelog" -S Version) == "$version" ]]
fi

apt-get purge --yes "${purge_packages[@]}"
[[ ! -e /usr/bin/evdev-rce && ! -e /etc/udev/rules.d/99-uinput.rules && ! -e /usr/src/evdev-rce ]]
