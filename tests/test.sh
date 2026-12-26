#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export HOME="$TMP/home"
mkdir -p "$HOME"
export PIPEWIRE_CONF_USER_DIR="$HOME/.config/pipewire/pipewire.conf.d"
export PIPEWIRE_CONF_SYSTEM_DIR="$TMP/etc/pipewire/pipewire.conf.d"
export RAOP_FIX_SKIP_DETECT=1
export RAOP_FIX_SETTLE_SECONDS=0
export RAOP_FIX_RESTORE_WAIT=0
unset SUDO_USER || true

mkdir -p "$TMP/bin"
cat >"$TMP/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat >"$TMP/bin/pactl" <<'EOF'
#!/usr/bin/env bash
if [ -z "${FAKE_PACTL_SINK:-}" ]; then
    exit 0
fi
case "$*" in
    "get-default-sink")
        printf '%s\n' "$FAKE_PACTL_SINK"
        ;;
    "get-sink-mute "*)
        echo "Mute: no"
        ;;
    "get-sink-volume "*)
        echo "Volume: front-left: 30000 /  45% / -3.00 dB,   front-right: 30000 /  45% / -3.00 dB"
        ;;
    "list short sinks")
        printf '1\t%s\tPipeWire\ts16le 2ch 48000Hz\tRUNNING\n' "$FAKE_PACTL_SINK"
        ;;
    "list modules short")
        exit 0
        ;;
    "set-sink-mute "*|"set-sink-volume "*)
        printf '%s\n' "$*" >>"${FAKE_PACTL_LOG:-/dev/null}"
        ;;
    *)
        exit 0
        ;;
esac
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
"$ROOT/install.sh" --help | grep -q -- '--wizard' || fail "wizard fehlt in help"
"$ROOT/install.sh" --help | grep -q -- '--remove-cli' || fail "remove-cli fehlt in help"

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

echo "7) Status-Befehl (subcommand) funktioniert"
"$ROOT/install.sh" status --user >/dev/null

echo "8) Fremde Datei wird nicht ueberschrieben"
printf '# fremd\n' >"$CONF"
if "$ROOT/install.sh" --user --no-restart >/dev/null 2>&1; then
    fail "fremde Datei wurde ueberschrieben"
fi
[ "$(cat "$CONF")" = "# fremd" ] || fail "fremde Datei veraendert"

echo "9) --force sichert fremde Datei und ueberschreibt"
"$ROOT/install.sh" --user --no-restart --force >/dev/null
grep -qF '# Managed by fedora-pipewire-raop-volume-fix' "$CONF" || fail "--force hat nicht geschrieben"
[ -f "$CONF.bak" ] || fail "Backup fehlt"
[ "$(cat "$CONF.bak")" = "# fremd" ] || fail "Backupinhalt falsch"

echo "10) --restore stellt Backup wieder her"
"$ROOT/install.sh" --user --no-restart --restore >/dev/null
[ "$(cat "$CONF")" = "# fremd" ] || fail "restore hat nicht wiederhergestellt"
[ ! -e "$CONF.bak" ] || fail "Backup nicht entfernt"

echo "11) Uninstall entfernt eigene Datei und stellt Backup wieder her"
"$ROOT/install.sh" --user --no-restart --force >/dev/null
"$ROOT/uninstall.sh" --user --no-restart >/dev/null
[ "$(cat "$CONF")" = "# fremd" ] || fail "uninstall hat Backup nicht wiederhergestellt"
[ ! -e "$CONF.bak" ] || fail "Backup nicht entfernt"
rm -f "$CONF"

echo "12) Uninstall auf leerem Zustand ist ok"
"$ROOT/uninstall.sh" --user --no-restart >/dev/null

echo "13) Migration der alten 90-no-raop.conf"
mkdir -p "$PIPEWIRE_CONF_USER_DIR"
printf 'context.properties = {\n    module.raop = false\n}\n' >"$LEGACY"
"$ROOT/install.sh" --user --no-restart >/dev/null
[ ! -e "$LEGACY" ] || fail "Migration: alte Datei nicht entfernt"
[ -f "$CONF" ] || fail "Migration: neue Datei fehlt"
"$ROOT/uninstall.sh" --user --no-restart >/dev/null
[ ! -e "$CONF" ] || fail "Migration: neue Datei nicht entfernt"

echo "14) Wizard (Soft + Benutzer)"
printf '2\n2\n' | "$ROOT/install.sh" --wizard --no-restart >/dev/null 2>&1
[ -f "$CONF" ] || fail "Wizard: Datei fehlt"
grep -q 'raop.disable-volume = true' "$CONF" || fail "Wizard: Soft-Modus nicht gesetzt"
"$ROOT/uninstall.sh" --user --no-restart >/dev/null

echo "15) --install-cli legt raop-fix und raop-fix-diagnose an"
"$ROOT/install.sh" --user --no-restart --install-cli >/dev/null
[ -x "$HOME/.local/bin/raop-fix" ] || fail "raop-fix fehlt"
[ -x "$HOME/.local/bin/raop-fix-diagnose" ] || fail "raop-fix-diagnose fehlt"
"$HOME/.local/bin/raop-fix" --version | grep -q '^fedora-pipewire-raop-volume-fix ' || fail "CLI version fehler"
"$HOME/.local/bin/raop-fix" status --user >/dev/null
"$ROOT/uninstall.sh" --user --no-restart >/dev/null

echo "16) --verbose gibt Debug-Ausgaben aus"
OUT="$("$ROOT/install.sh" --user --dry-run --no-restart --verbose 2>&1)"
printf '%s\n' "$OUT" | grep -q '^\[debug\]' || fail "verbose: keine Debug-Ausgabe"
[ ! -e "$CONF" ] || fail "verbose dry-run hat Datei erzeugt"

echo "17) diagnose --help"
"$ROOT/diagnose.sh" --help | grep -q 'Verwendung' || fail "diagnose help fehlt"

echo "18) deploy --dry-run"
OUT="$("$ROOT/deploy.sh" --dry-run --mode soft host1 host2)"
printf '%s\n' "$OUT" | grep -q '\[dry-run\] ssh host1' || fail "deploy dry-run host1 fehlt"
printf '%s\n' "$OUT" | grep -q -- '--mode soft' || fail "deploy dry-run mode fehlt"
"$ROOT/deploy.sh" --dry-run --identity /tmp/test_key --ssh-option StrictHostKeyChecking=no host1 >/dev/null

echo "19) Ungueltiger Modus wird abgelehnt"
if "$ROOT/install.sh" --mode foo >/dev/null 2>&1; then
    fail "ungueltiger Modus akzeptiert"
fi

echo "20) Audio-Status des Standard-Sinks wird nach Neustart wiederhergestellt"
export FAKE_PACTL_SINK="bluez_output.AA_BB_CC_DD_EE_FF.1"
export FAKE_PACTL_LOG="$TMP/pactl.log"
: >"$FAKE_PACTL_LOG"
"$ROOT/install.sh" --user >/dev/null
grep -q 'set-sink-mute bluez_output.AA_BB_CC_DD_EE_FF.1 0' "$FAKE_PACTL_LOG" || fail "Mute wurde nicht aufgehoben"
grep -q 'set-sink-volume bluez_output.AA_BB_CC_DD_EE_FF.1 30000' "$FAKE_PACTL_LOG" || fail "Lautstaerke wurde nicht wiederhergestellt"
unset FAKE_PACTL_SINK FAKE_PACTL_LOG
"$ROOT/uninstall.sh" --user --no-restart >/dev/null

echo "21) --remove-cli entfernt die CLI"
"$ROOT/install.sh" --remove-cli --user >/dev/null
[ ! -e "$HOME/.local/bin/raop-fix" ] || fail "raop-fix nicht entfernt"
[ ! -e "$HOME/.local/bin/raop-fix-diagnose" ] || fail "raop-fix-diagnose nicht entfernt"

echo "22) --remove-cli mit uninstall kombinierbar"
"$ROOT/install.sh" --user --no-restart --install-cli >/dev/null
"$ROOT/install.sh" --uninstall --remove-cli --user --no-restart >/dev/null
[ ! -e "$HOME/.local/bin/raop-fix" ] || fail "Kombi: raop-fix nicht entfernt"
[ ! -e "$HOME/.config/pipewire/pipewire.conf.d/90-raop-fix.conf" ] || fail "Kombi: Config nicht entfernt"

echo "23) release.sh --help"
"$ROOT/release.sh" --help | grep -q 'Verwendung' || fail "release help fehlt"

echo "Alle Tests erfolgreich."
