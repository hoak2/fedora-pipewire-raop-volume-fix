#!/usr/bin/env bash
# Read-only diagnostics for the PipeWire RAOP volume issue.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

section() {
    printf '\n== %s ==\n' "$1"
}

section "System"
grep -E '^(PRETTY_NAME|VERSION_ID|VARIANT)=' /etc/os-release 2>/dev/null || true
printf 'Kernel: %s\n' "$(uname -r)"

section "Pakete"
if command -v rpm >/dev/null 2>&1; then
    rpm -q pipewire pipewire-config-raop wireplumber 2>&1 || true
else
    echo "rpm nicht gefunden (kein Fedora?)"
fi

section "Versionen"
if command -v pipewire >/dev/null 2>&1; then
    pipewire --version 2>&1 | head -n 2
else
    echo "pipewire nicht gefunden"
fi
if command -v wireplumber >/dev/null 2>&1; then
    wireplumber --version 2>&1 | head -n 2
else
    echo "wireplumber nicht gefunden"
fi

section "Konfigurationsdateien"
for dir in \
    /usr/share/pipewire/pipewire.conf.d \
    /etc/pipewire/pipewire.conf.d \
    "$HOME/.config/pipewire/pipewire.conf.d"; do
    echo "-- $dir"
    if [ -d "$dir" ]; then
        ls -la "$dir" 2>/dev/null || true
        for file in "$dir"/*raop* "$dir"/*no-raop*; do
            [ -f "$file" ] || continue
            echo "   Inhalt von $file:"
            sed 's/^/     /' "$file"
        done
    else
        echo "   (nicht vorhanden)"
    fi
done

section "Geladene RAOP-Module"
if command -v pactl >/dev/null 2>&1; then
    if ! pactl list modules short 2>/dev/null | grep -i raop; then
        echo "  keine"
    fi
else
    echo "  pactl nicht gefunden"
fi

section "Audio-Sinks"
if command -v pactl >/dev/null 2>&1; then
    pactl list sinks short 2>/dev/null || true
else
    echo "  pactl nicht gefunden"
fi

section "Journal (aktueller Boot)"
if command -v journalctl >/dev/null 2>&1; then
    if ! journalctl --user -b --no-pager 2>/dev/null | grep -i -E 'raop|sonos|airplay' | tail -n 30; then
        echo "  keine RAOP-Eintraege"
    fi
else
    echo "  journalctl nicht gefunden"
fi

section "Zusammenfassung"
if [ -x "$SCRIPT_DIR/install.sh" ]; then
    "$SCRIPT_DIR/install.sh" --check || true
else
    echo "install.sh nicht gefunden"
fi
