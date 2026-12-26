#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export HOME="$TMP/home"
mkdir -p "$HOME"
export PIPEWIRE_CONF_USER_DIR="$HOME/.config/pipewire/pipewire.conf.d"
export PIPEWIRE_CONF_SYSTEM_DIR="$TMP/etc/pipewire/pipewire.conf.d"
unset SUDO_USER || true

mkdir -p "$TMP/bin"
cat >"$TMP/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat >"$TMP/bin/pactl" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$TMP/bin/systemctl" "$TMP/bin/pactl"
export PATH="$TMP/bin:$PATH"

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

CONF="$PIPEWIRE_CONF_USER_DIR/90-raop-fix.conf"
LEGACY="$PIPEWIRE_CONF_USER_DIR/90-no-raop.conf"

echo "1) --help"
"$ROOT/install.sh" --help | grep -q -- '--mode soft' || fail "help fehlt"

echo "2) --version"
"$ROOT/install.sh" --version | grep -q '^fedora-pipewire-raop-volume-fix ' || fail "version fehlt"

echo "3) dry-run erzeugt keine Datei"
"$ROOT/install.sh" --user --no-restart --dry-run >/dev/null
[ ! -e "$CONF" ] || fail "dry-run hat Datei erzeugt"

echo "4) Installation disable"
"$ROOT/install.sh" --user --no-restart >/dev/null
[ -f "$CONF" ] || fail "disable: Datei fehlt"
grep -q 'module.raop = false' "$CONF" || fail "disable: module.raop fehlt"
! grep -q 'raop.disable-volume' "$CONF" || fail "disable: unerwarteter soft-Eintrag"

echo "5) check erkennt Konfiguration"
OUT="$("$ROOT/install.sh" --check)"
printf '%s\n' "$OUT" | grep -q 'Modus: disable' || fail "check: Modus disable nicht erkannt"

echo "6) Wechsel auf soft"
"$ROOT/install.sh" --user --no-restart --mode soft >/dev/null
grep -q 'raop.disable-volume = true' "$CONF" || fail "soft: disable-volume fehlt"

echo "7) Fremde Datei wird nicht ueberschrieben"
printf '# fremd\n' >"$CONF"
if "$ROOT/install.sh" --user --no-restart >/dev/null 2>&1; then
    fail "fremde Datei wurde ueberschrieben"
fi
[ "$(cat "$CONF")" = "# fremd" ] || fail "fremde Datei veraendert"

echo "8) --force ueberschreibt fremde Datei"
"$ROOT/install.sh" --user --no-restart --force >/dev/null
grep -qF '# Managed by fedora-pipewire-raop-volume-fix' "$CONF" || fail "--force hat nicht geschrieben"

echo "9) Uninstall entfernt eigene Datei"
"$ROOT/uninstall.sh" --user --no-restart >/dev/null
[ ! -e "$CONF" ] || fail "uninstall: Datei noch da"

echo "10) Uninstall auf leerem Zustand ist ok"
"$ROOT/uninstall.sh" --user --no-restart >/dev/null

echo "11) Migration der alten 90-no-raop.conf"
mkdir -p "$PIPEWIRE_CONF_USER_DIR"
printf 'context.properties = {\n    module.raop = false\n}\n' >"$LEGACY"
"$ROOT/install.sh" --user --no-restart >/dev/null
[ ! -e "$LEGACY" ] || fail "Migration: alte Datei nicht entfernt"
[ -f "$CONF" ] || fail "Migration: neue Datei fehlt"
"$ROOT/uninstall.sh" --user --no-restart >/dev/null
[ ! -e "$CONF" ] || fail "Migration: neue Datei nicht entfernt"

echo "12) Ungueltiger Modus wird abgelehnt"
if "$ROOT/install.sh" --mode foo >/dev/null 2>&1; then
    fail "ungueltiger Modus akzeptiert"
fi

echo "Alle Tests erfolgreich."
