#!/usr/bin/env bash
set -euo pipefail

CONF="/etc/pipewire/pipewire.conf.d/90-no-raop.conf"

if [ "$(id -u)" -eq 0 ]; then
    echo "Bitte als normaler Benutzer ausführen (sudo wird bei Bedarf verwendet)." >&2
    exit 1
fi

if [ -f "$CONF" ]; then
    echo "Entferne $CONF ..."
    sudo rm -f "$CONF"
else
    echo "$CONF existiert nicht, nichts zu tun."
fi

echo "Starte PipeWire/WirePlumber neu ..."
systemctl --user restart pipewire pipewire-pulse wireplumber || {
    echo "Hinweis: Die Dienste konnten nicht automatisch neu gestartet werden." >&2
    echo "Bitte manuell ausführen: systemctl --user restart pipewire pipewire-pulse wireplumber" >&2
}

echo "Fertig."
