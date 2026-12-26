#!/usr/bin/env bash
set -euo pipefail

CONF="/etc/pipewire/pipewire.conf.d/90-no-raop.conf"

if [ "$(id -u)" -eq 0 ]; then
    echo "Bitte als normaler Benutzer ausführen (sudo wird bei Bedarf verwendet)." >&2
    exit 1
fi

echo "Schreibe $CONF ..."
sudo mkdir -p "$(dirname "$CONF")"
sudo tee "$CONF" >/dev/null <<'EOF'
context.properties = {
    module.raop = false
}
EOF

echo "Starte PipeWire/WirePlumber neu ..."
systemctl --user restart pipewire pipewire-pulse wireplumber || {
    echo "Hinweis: Die Dienste konnten nicht automatisch neu gestartet werden." >&2
    echo "Bitte manuell ausführen: systemctl --user restart pipewire pipewire-pulse wireplumber" >&2
}

echo "Fertig. Kontrolle:"
if command -v pactl >/dev/null 2>&1; then
    if pactl list modules short 2>/dev/null | grep -qi raop; then
        echo "  WARNUNG: Es ist noch ein RAOP-Modul geladen." >&2
        exit 1
    fi
    echo "  Kein RAOP-Modul mehr geladen."
fi
