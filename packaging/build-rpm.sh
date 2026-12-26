#!/usr/bin/env bash
# Build a local RPM from the current working tree (requires rpm-build).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(sed -n 's/^VERSION="\([^"]*\)"/\1/p' "$ROOT/install.sh" | head -n 1)"
NAME="fedora-pipewire-raop-volume-fix"
SPEC="$ROOT/packaging/$NAME.spec"
TOP="${RPM_TOPDIR:-$ROOT/rpmbuild}"

if ! command -v rpmbuild >/dev/null 2>&1; then
    echo "Fehler: rpmbuild nicht gefunden. Auf Fedora: sudo dnf install rpm-build" >&2
    exit 1
fi

if ! grep -q "^Version:.*$VERSION" "$SPEC"; then
    echo "Fehler: Version in $SPEC passt nicht zu install.sh ($VERSION)." >&2
    exit 1
fi

mkdir -p "$TOP"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
TARBALL="$TOP/SOURCES/$NAME-$VERSION.tar.gz"
tar \
    --exclude=.git \
    --exclude=rpmbuild \
    --exclude='*.rpm' \
    --transform "s,^\.,$NAME-$VERSION," \
    -czf "$TARBALL" -C "$ROOT" .

rpmbuild -ba "$SPEC" --define "_topdir $TOP"
echo
echo "RPMs gebaut in: $TOP/RPMS"
find "$TOP/RPMS" -name '*.rpm' -print
