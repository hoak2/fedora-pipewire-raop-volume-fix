#!/usr/bin/env bash
# Bump version in install.sh/spec/README, commit, tag and optionally push/release.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SPEC="$ROOT/packaging/fedora-pipewire-raop-volume-fix.spec"
INSTALLER="$ROOT/install.sh"
README="$ROOT/README.md"

DRY_RUN=0
PUSH=0
NEW_VERSION=""

usage() {
    cat <<'EOF'
Neue Version setzen und Release vorbereiten

Verwendung:
  ./release.sh X.Y.Z [--dry-run] [--push]

Aktionen:
  - Version in install.sh, RPM-Spec und README-Beispielen aktualisieren
  - Changelog-Eintrag in der RPM-Spec ergaenzen
  - Commit "Release vX.Y.Z" und Tag vX.Y.Z anlegen
  - Mit --push: Commit/Tag pushen und GitHub-Release anlegen
  - Mit --dry-run: nur anzeigen, was geaendert wuerde

Umgebung:
  RPM_AUTHOR  Optionaler Autor fuer den RPM-Changelog
              (Standard: git config user.name <user.email>)
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run|-n) DRY_RUN=1; shift ;;
        --push) PUSH=1; shift ;;
        -h|--help) usage; exit 0 ;;
        -*)
            echo "Fehler: Unbekannte Option: $1" >&2
            exit 1
            ;;
        *)
            [ -z "$NEW_VERSION" ] || { echo "Fehler: mehrere Versionen angegeben." >&2; exit 1; }
            NEW_VERSION="$1"
            shift
            ;;
    esac
done

if [ -z "$NEW_VERSION" ]; then
    usage >&2
    echo "Fehler: Version fehlt." >&2
    exit 1
fi
if [[ ! "$NEW_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Fehler: Version muss X.Y.Z sein, z. B. 1.4.0." >&2
    exit 1
fi

cd "$ROOT"

if [ -n "$(git status --porcelain)" ]; then
    echo "Fehler: Arbeitsverzeichnis ist nicht sauber. Bitte erst committen/stashen." >&2
    exit 1
fi

OLD_VERSION="$(sed -n 's/^VERSION="\([^"]*\)"/\1/p' "$INSTALLER" | head -n 1)"
if [ -z "$OLD_VERSION" ]; then
    echo "Fehler: VERSION in install.sh nicht gefunden." >&2
    exit 1
fi
if [ "$OLD_VERSION" = "$NEW_VERSION" ]; then
    echo "Fehler: Version ist bereits $NEW_VERSION." >&2
    exit 1
fi
if ! grep -q "^Version:.*$OLD_VERSION" "$SPEC"; then
    echo "Fehler: Version in Spec passt nicht zu install.sh ($OLD_VERSION)." >&2
    exit 1
fi

DATE="$(LC_ALL=C date '+%a %b %d %Y')"
AUTHOR="${RPM_AUTHOR:-$(git config user.name) <$(git config user.email)>}"

if [ "$DRY_RUN" -eq 1 ]; then
    echo "[dry-run] wuerde Version $OLD_VERSION -> $NEW_VERSION setzen in:"
    echo "  - install.sh"
    echo "  - packaging/fedora-pipewire-raop-volume-fix.spec"
    echo "  - README.md (v$OLD_VERSION -> v$NEW_VERSION, $OLD_VERSION-1.fc -> $NEW_VERSION-1.fc)"
    echo "[dry-run] wuerde Changelog-Eintrag ergaenzen: * $DATE $AUTHOR - $NEW_VERSION-1"
    echo "[dry-run] wuerde committen: Release v$NEW_VERSION"
    echo "[dry-run] wuerde Tag anlegen: v$NEW_VERSION"
    if [ "$PUSH" -eq 1 ]; then
        echo "[dry-run] wuerde pushen und GitHub-Release v$NEW_VERSION anlegen"
    fi
    exit 0
fi

sed -i "s/^VERSION=\"$OLD_VERSION\"/VERSION=\"$NEW_VERSION\"/" "$INSTALLER"
sed -i "s/^Version:        $OLD_VERSION/Version:        $NEW_VERSION/" "$SPEC"
sed -i "s/v$OLD_VERSION/v$NEW_VERSION/g; s/$OLD_VERSION-1\.fc/$NEW_VERSION-1.fc/g" "$README"

TMP_SPEC="$(mktemp)"
trap 'rm -f "$TMP_SPEC"' EXIT
awk -v entry="* $DATE $AUTHOR - $NEW_VERSION-1
- Release $NEW_VERSION" '
    { print }
    $0 == "%changelog" { print ""; print entry }
' "$SPEC" >"$TMP_SPEC"
mv "$TMP_SPEC" "$SPEC"
trap - EXIT

git add "$INSTALLER" "$SPEC" "$README"
git commit -m "Release v$NEW_VERSION"
git tag -a "v$NEW_VERSION" -m "v$NEW_VERSION"
echo "Commit und Tag v$NEW_VERSION angelegt."

if [ "$PUSH" -eq 1 ]; then
    git push
    git push origin "v$NEW_VERSION"
    if command -v gh >/dev/null 2>&1; then
        if ! gh release view "v$NEW_VERSION" >/dev/null 2>&1; then
            gh release create "v$NEW_VERSION" --title "v$NEW_VERSION" --generate-notes
        fi
    else
        echo "Hinweis: gh nicht gefunden - GitHub-Release nicht angelegt."
    fi
    echo "Gepusht. Der CI-Workflow baut das RPM und haengt es an das Release."
fi
