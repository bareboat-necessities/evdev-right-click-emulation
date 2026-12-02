#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
source "$repo/ci/debian-target.sh"
check_debian_target

export DEBIAN_FRONTEND=noninteractive
apt-get update --error-on=any
apt-get install --yes --no-install-recommends \
    build-essential ca-certificates debhelper fakeroot git libevdev-dev libinput-dev xz-utils

git_repo=(git -c "safe.directory=$repo" -C "$repo")
commit=$("${git_repo[@]}" rev-parse HEAD)
commit_epoch=$("${git_repo[@]}" show -s --format=%ct "$commit")
if [[ "${SOURCE_DATE_EPOCH:?Source commit timestamp is required}" != "$commit_epoch" ]]; then
    printf 'SOURCE_DATE_EPOCH must equal the source commit timestamp %s\n' "$commit_epoch" >&2
    exit 1
fi
export LC_ALL=C SOURCE_DATE_EPOCH
# Include build information for the published package without unshipped debug symbols.
export DEB_BUILD_OPTIONS="${DEB_BUILD_OPTIONS:+$DEB_BUILD_OPTIONS }noautodbgsym"

output=${OUT_DIR:-dist}
mkdir -p -- "$output"
output=$(cd -- "$output" && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

mkdir "$work/source"
"${git_repo[@]}" archive --format=tar "$commit" | tar -xf - -C "$work/source"
package=$(dpkg-parsechangelog -l "$work/source/debian/changelog" -S Source)
base_version=$(dpkg-parsechangelog -l "$work/source/debian/changelog" -S Version)
upstream=${base_version%-*}
tree="$package-$upstream"
mv "$work/source" "$work/$tree"

timestamp=$(date -u -d "@$SOURCE_DATE_EPOCH" +%Y%m%d%H%M)
version="$base_version+$suite_revision+$timestamp"
if ! dpkg --compare-versions "$version" gt 1.0.2-1; then
    printf 'Version %s must upgrade the published version 1.0.2-1\n' "$version" >&2
    exit 1
fi
build_date=$(date -u -R -d "@$SOURCE_DATE_EPOCH")
changelog="$work/$tree/debian/changelog"
maintainer=$(dpkg-parsechangelog -l "$changelog" -S Maintainer)
{
    printf '%s (%s) %s; urgency=medium\n\n' "$package" "$version" "$DEBIAN_SUITE"
    printf '  * Build from source commit %s.\n\n' "$commit"
    printf ' -- %s  %s\n\n' "$maintainer" "$build_date"
    cat "$changelog"
} > "$work/changelog"
mv "$work/changelog" "$changelog"

stem="${package}_${version}"
if [[ "$DEBIAN_ARCHITECTURE" == amd64 ]]; then
    orig="${package}_${upstream}.orig.tar.xz"
    "${git_repo[@]}" archive --format=tar --prefix="$tree/" "$commit" -- . ':(exclude)debian' \
        | xz -T1 -c > "$work/$orig"
    (cd "$work" && dpkg-source -Zxz -b "$tree")

    source_files=("$stem.dsc" "$orig" "$stem.debian.tar.xz")
    payload="$work/source-package"
    source_dir="$payload/usr/src/$package"
    doc_dir="$payload/usr/share/doc/$package-src"
    install -d "$payload/DEBIAN" "$source_dir" "$doc_dir"
    (cd "$work" && install -m 0644 "${source_files[@]}" "$source_dir/")
    install -m 0644 "$work/$tree/debian/copyright" "$doc_dir/"
    gzip -n -9 < "$changelog" > "$doc_dir/changelog.gz"
    cat > "$payload/DEBIAN/control" <<EOF
Package: $package-src
Source: $package
Version: $version
Architecture: all
Section: devel
Priority: optional
Maintainer: $maintainer
Homepage: https://github.com/bareboat-necessities/evdev-right-click-emulation
Description: Debian source files for evdev-rce
 This package installs the Debian source descriptor and archives for the
 touchscreen right-click emulation daemon under /usr/src/evdev-rce/.
EOF
    dpkg-deb --root-owner-group --build "$payload" "$output/${package}-src_${version}_all.deb"
    tar --mtime="@$SOURCE_DATE_EPOCH" --owner=0 --group=0 --numeric-owner \
        -C "$work" -cJf "$output/${stem}_source.tar.xz" "${source_files[@]}"
fi

(cd "$work/$tree" && dpkg-buildpackage -us -uc -b)
binary_stem="${stem}_$DEBIAN_ARCHITECTURE"
install -m 0644 "$work/$binary_stem.deb" "$work/$binary_stem.buildinfo" "$output/"
