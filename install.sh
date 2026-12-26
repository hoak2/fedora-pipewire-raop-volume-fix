#!/usr/bin/env bash
# Workaround for PipeWire RAOP/AirPlay discovery setting speakers to 100% volume.
set -euo pipefail

VERSION="1.1.0"
CONF_NAME="90-raop-fix.conf"
LEGACY_CONF_NAME="90-no-raop.conf"
MARKER="# Managed by fedora-pipewire-raop-volume-fix"

get_real_user() {
    if [ "$(id -u)" -eq 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        printf '%s' "$SUDO_USER"
    else
        id -un
    fi
}

REAL_USER="$(get_real_user)"
REAL_HOME="$(getent passwd "$REAL_USER" | cut -d: -f6 || true)"
if [ -z "$REAL_HOME" ]; then
    REAL_HOME="$HOME"
fi

SYSTEM_CONF_DIR="${PIPEWIRE_CONF_SYSTEM_DIR:-/etc/pipewire/pipewire.conf.d}"
USER_CONF_DIR="${PIPEWIRE_CONF_USER_DIR:-$REAL_HOME/.config/pipewire/pipewire.conf.d}"

MODE="disable"
SCOPE="system"
ACTION="install"
DRY_RUN=0
NO_RESTART=0
FORCE=0
TMP_FILE=""

cleanup() {
    if [ -n "$TMP_FILE" ] && [ -f "$TMP_FILE" ]; then
        rm -f "$TMP_FILE"
    fi
}
trap cleanup EXIT

info() { printf '%s\n' "$*"; }
warn() { printf 'Warnung: %s\n' "$*" >&2; }
die() { printf 'Fehler: %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
Fedora/PipeWire RAOP-Lautstaerke-Fix

Verwendung:
  ./install.sh [OPTIONEN]

Optionen:
  --mode disable    RAOP/AirPlay-Erkennung komplett abschalten (Standard)
  --mode soft       AirPlay behalten, aber Hardware-Lautstaerke abschalten
                    (raop.disable-volume = true, Lautstaerke nur in Software)
  --user            Konfiguration im Benutzerverzeichnis (~/.config/pipewire)
                    statt systemweit (/etc/pipewire) ablegen
  --system          Systemweite Konfiguration (Standard)
  --check           Aktuellen Zustand pruefen; Exit 1, wenn RAOP noch aktiv ist
  --uninstall       Konfiguration wieder entfernen
  --dry-run, -n     Nur anzeigen, was gemacht wuerde
  --no-restart      PipeWire/WirePlumber nicht neu starten
  --force           Fremde/abweichende Konfigurationsdatei ueberschreiben
  -h, --help        Diese Hilfe anzeigen
  --version         Version anzeigen

Beispiele:
  ./install.sh
  ./install.sh --mode soft
  ./install.sh --user --no-restart
  sudo ./install.sh --uninstall
  ./install.sh --check
EOF
}

parse_args() {
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --mode)
                [ "$#" -ge 2 ] || die "--mode benoetigt einen Wert (disable|soft)"
                MODE="$2"
                shift 2
                ;;
            --mode=*)
                MODE="${1#*=}"
                shift
                ;;
            --user)
                SCOPE="user"
                shift
                ;;
            --system)
                SCOPE="system"
                shift
                ;;
            --check)
                ACTION="check"
                shift
                ;;
            --uninstall)
                ACTION="uninstall"
                shift
                ;;
            --dry-run|-n)
                DRY_RUN=1
                shift
                ;;
            --no-restart)
                NO_RESTART=1
                shift
                ;;
            --force)
                FORCE=1
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            --version)
                printf 'fedora-pipewire-raop-volume-fix %s\n' "$VERSION"
                exit 0
                ;;
            *)
                usage >&2
                die "Unbekannte Option: $1"
                ;;
        esac
    done

    case "$MODE" in
        disable|soft) ;;
        *) die "Ungueltiger Modus: $MODE (erlaubt: disable, soft)" ;;
    esac
}

as_root() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    else
        sudo "$@"
    fi
}

is_ours() {
    [ -f "$1" ] && grep -qF "$MARKER" "$1"
}

is_legacy() {
    [ -f "$1" ] || return 1
    local content
    content="$(cat "$1")" || return 1
    [ "$content" = $'context.properties = {\n    module.raop = false\n}' ]
}

write_config_content() {
    local dest="$1"
    case "$MODE" in
        disable)
            cat >"$dest" <<'EOF'
# Managed by fedora-pipewire-raop-volume-fix
# Disable PipeWire RAOP/AirPlay discovery (prevents speakers jumping to 100%).
context.properties = {
    module.raop = false
}
EOF
            ;;
        soft)
            cat >"$dest" <<'EOF'
# Managed by fedora-pipewire-raop-volume-fix
# Keep AirPlay/RAOP discovery, but never send volume commands to the receiver.
context.properties = {
    module.raop = false
}

context.modules = [
    { name = libpipewire-module-raop-discover
      args = {
          stream.rules = [
              { matches = [ { raop.ip = "~.*" } ]
                actions = {
                    create-stream = {
                        raop.disable-volume = true
                    }
                }
              }
          ]
      }
    }
]
EOF
            ;;
    esac
}

remove_file() {
    if [ "$SCOPE" = "system" ]; then
        as_root rm -f "$1"
    else
        rm -f "$1"
    fi
}

restart_services() {
    if [ "$NO_RESTART" -eq 1 ]; then
        info "Neustart der Audio-Dienste uebersprungen (--no-restart)."
        return 0
    fi
    if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] wuerde PipeWire/WirePlumber neu starten."
        return 0
    fi

    local rc=0
    if [ "$(id -u)" -eq 0 ]; then
        if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
            local uid
            uid="$(id -u "$SUDO_USER")"
            runuser -u "$SUDO_USER" -- env \
                XDG_RUNTIME_DIR="/run/user/$uid" \
                DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
                systemctl --user restart pipewire pipewire-pulse wireplumber || rc=$?
        else
            warn "Als root ohne Benutzersitzung koennen die Audio-Dienste nicht neu gestartet werden."
            info "Bitte nach dem Login manuell ausfuehren: systemctl --user restart pipewire pipewire-pulse wireplumber"
            return 0
        fi
    else
        systemctl --user restart pipewire pipewire-pulse wireplumber || rc=$?
    fi

    if [ "$rc" -ne 0 ]; then
        warn "Audio-Dienste konnten nicht neu gestartet werden."
        info "Bitte manuell ausfuehren: systemctl --user restart pipewire pipewire-pulse wireplumber"
    else
        info "PipeWire/WirePlumber neu gestartet."
    fi
}

check_install_hint() {
    if command -v rpm >/dev/null 2>&1 && ! rpm -q pipewire-config-raop >/dev/null 2>&1; then
        warn "pipewire-config-raop ist nicht installiert; der Fix ist hier vermutlich nicht noetig."
    fi
}

do_install() {
    local conf_dir target legacy
    if [ "$SCOPE" = "user" ]; then
        [ "$(id -u)" -ne 0 ] || die "Bitte --user ohne sudo ausfuehren."
        conf_dir="$USER_CONF_DIR"
    else
        conf_dir="$SYSTEM_CONF_DIR"
    fi
    target="$conf_dir/$CONF_NAME"
    legacy="$conf_dir/$LEGACY_CONF_NAME"

    if [ -f "$target" ] && ! is_ours "$target" && [ "$FORCE" -ne 1 ]; then
        die "$target existiert und wurde nicht von diesem Tool erstellt. Mit --force ueberschreiben."
    fi

    check_install_hint

    TMP_FILE="$(mktemp)"
    chmod 644 "$TMP_FILE"
    write_config_content "$TMP_FILE"

    if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] wuerde schreiben: $target (Modus: $MODE)"
        sed 's/^/    /' "$TMP_FILE"
        if is_legacy "$legacy"; then
            info "[dry-run] wuerde alte Konfiguration entfernen: $legacy"
        fi
        restart_services
        return 0
    fi

    if [ "$SCOPE" = "system" ]; then
        as_root install -Dm644 "$TMP_FILE" "$target"
    else
        install -Dm644 "$TMP_FILE" "$target"
    fi
    info "Konfiguration geschrieben: $target (Modus: $MODE)"

    if is_legacy "$legacy"; then
        remove_file "$legacy"
        info "Alte Konfiguration entfernt: $legacy"
    fi

    if [ "$MODE" = "soft" ]; then
        warn "Soft-Modus aktiv: AirPlay bleibt nutzbar, aber bitte nach dem Neustart pruefen, ob der Lautsprecher seine Lautstaerke behaelt."
    fi

    restart_services
    info "Kontrolle: ./install.sh --check"
}

do_uninstall() {
    local conf_dir target legacy removed=0
    if [ "$SCOPE" = "user" ]; then
        [ "$(id -u)" -ne 0 ] || die "Bitte --user ohne sudo ausfuehren."
        conf_dir="$USER_CONF_DIR"
    else
        conf_dir="$SYSTEM_CONF_DIR"
    fi
    target="$conf_dir/$CONF_NAME"
    legacy="$conf_dir/$LEGACY_CONF_NAME"

    if [ -f "$target" ]; then
        if is_ours "$target" || [ "$FORCE" -eq 1 ]; then
            if [ "$DRY_RUN" -eq 1 ]; then
                info "[dry-run] wuerde entfernen: $target"
            else
                remove_file "$target"
                info "Entfernt: $target"
            fi
            removed=1
        else
            warn "$target wurde nicht von diesem Tool erstellt und wird nicht entfernt (--force zum Erzwingen)."
        fi
    fi

    if is_legacy "$legacy"; then
        if [ "$DRY_RUN" -eq 1 ]; then
            info "[dry-run] wuerde alte Konfiguration entfernen: $legacy"
        else
            remove_file "$legacy"
            info "Entfernt (alte Konfiguration): $legacy"
        fi
        removed=1
    fi

    if [ "$removed" -eq 0 ]; then
        info "Keine Konfiguration von fedora-pipewire-raop-volume-fix gefunden in $conf_dir."
        return 0
    fi

    restart_services
    info "Fertig."
}

do_check() {
    local rc=0 file found=0
    info "== Konfiguration =="
    for file in \
        "$SYSTEM_CONF_DIR/$CONF_NAME" \
        "$SYSTEM_CONF_DIR/$LEGACY_CONF_NAME" \
        "$USER_CONF_DIR/$CONF_NAME" \
        "$USER_CONF_DIR/$LEGACY_CONF_NAME"; do
        if [ -f "$file" ]; then
            found=1
            if is_ours "$file"; then
                if grep -q 'raop.disable-volume = true' "$file"; then
                    info "  $file (Modus: soft)"
                else
                    info "  $file (Modus: disable)"
                fi
            elif is_legacy "$file"; then
                info "  $file (alte Konfiguration, deaktiviert RAOP)"
            else
                info "  $file (fremde Konfiguration)"
            fi
        fi
    done
    if [ "$found" -eq 0 ]; then
        info "  keine Konfiguration gefunden"
    fi

    info "== Paketstatus =="
    if command -v rpm >/dev/null 2>&1; then
        if rpm -q pipewire-config-raop >/dev/null 2>&1; then
            info "  pipewire-config-raop installiert"
        else
            info "  pipewire-config-raop nicht installiert"
        fi
    else
        info "  rpm nicht gefunden (kein Fedora?)"
    fi

    info "== Geladene RAOP-Module =="
    if command -v pactl >/dev/null 2>&1; then
        local mods
        mods="$(pactl list modules short 2>/dev/null | grep -i raop || true)"
        if [ -n "$mods" ]; then
            printf '%s\n' "$mods"
            rc=1
        else
            info "  keine"
        fi

        info "== Audio-Sinks =="
        local sinks
        sinks="$(pactl list sinks short 2>/dev/null || true)"
        if [ -n "$sinks" ]; then
            printf '%s\n' "$sinks"
        else
            info "  keine"
        fi
    else
        info "  pactl nicht gefunden"
    fi

    info "== Ergebnis =="
    if [ "$rc" -eq 0 ]; then
        info "  OK: kein RAOP-Modul geladen."
    else
        warn "RAOP-Modul ist noch geladen - ggf. PipeWire/WirePlumber neu starten."
    fi
    return "$rc"
}

main() {
    parse_args "$@"

    case "$ACTION" in
        install) do_install ;;
        uninstall) do_uninstall ;;
        check) do_check ;;
        *) die "Unbekannte Aktion: $ACTION" ;;
    esac
}

main "$@"
