#!/usr/bin/env bash
# Workaround for PipeWire RAOP/AirPlay discovery setting speakers to 100% volume.
set -euo pipefail

VERSION="1.3.0"
CONF_NAME="90-raop-fix.conf"
LEGACY_CONF_NAME="90-no-raop.conf"
MARKER="# Managed by fedora-pipewire-raop-volume-fix"
SELF_PATH="${BASH_SOURCE[0]:-$0}"
if [ -f "$SELF_PATH" ]; then
    SCRIPT_DIR="$(cd "$(dirname "$SELF_PATH")" && pwd)"
else
    SCRIPT_DIR="$PWD"
fi

DEBUG="${RAOP_FIX_DEBUG:-0}"
SKIP_DETECT="${RAOP_FIX_SKIP_DETECT:-0}"
SETTLE_SECONDS="${RAOP_FIX_SETTLE_SECONDS:-2}"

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
ACTION_SET=0
DRY_RUN=0
NO_RESTART=0
FORCE=0
WIZARD=0
INSTALL_CLI=0
REMOVE_CLI=0
TMP_FILE=""
AUDIO_SINK=""
AUDIO_MUTE=""
AUDIO_VOLUME=""

cleanup() {
    if [ -n "$TMP_FILE" ] && [ -f "$TMP_FILE" ]; then
        rm -f "$TMP_FILE"
    fi
}
trap cleanup EXIT

info() { printf '%s\n' "$*"; }
warn() { printf 'Warnung: %s\n' "$*" >&2; }
die() { printf 'Fehler: %s\n' "$*" >&2; exit 1; }
debug() {
    if [ "$DEBUG" -eq 1 ]; then
        printf '[debug] %s\n' "$*" >&2
    fi
}

usage() {
    cat <<'EOF'
Fedora/PipeWire RAOP-Lautstaerke-Fix

Verwendung:
  ./install.sh [BEFEHL] [OPTIONEN]
  raop-fix [BEFEHL] [OPTIONEN]

Befehle:
  install             Fix installieren (Standard)
  disable             RAOP/AirPlay-Erkennung komplett abschalten
  soft                AirPlay behalten, Hardware-Lautstaerke abschalten
  uninstall           Konfiguration entfernen (Backup wird wiederhergestellt)
  restore             Gesicherte Konfiguration wiederherstellen
  status, check       Aktuellen Zustand pruefen (Exit 1, wenn RAOP aktiv ist)
  diagnose            Ausfuehrliche Diagnose ausgeben
  remove-cli          Installierte raop-fix-CLI wieder entfernen

Optionen:
  --mode disable    RAOP/AirPlay-Erkennung komplett abschalten (Standard)
  --mode soft       AirPlay behalten, aber Hardware-Lautstaerke abschalten
                    (raop.disable-volume = true, Lautstaerke nur in Software)
  --wizard          Interaktiv nach Modus und Geltungsbereich fragen
  --user            Konfiguration im Benutzerverzeichnis (~/.config/pipewire)
                    statt systemweit (/etc/pipewire) ablegen
  --system          Systemweite Konfiguration (Standard)
  --install-cli     Zusaetzlich die Befehle raop-fix und raop-fix-diagnose
                    installieren (benoetigt einen geklonten Repo-Checkout)
  --remove-cli      Installierte CLI entfernen; mit uninstall kombinierbar
                    fuer Konfiguration + CLI
  --dry-run, -n     Nur anzeigen, was gemacht wuerde
  --no-restart      PipeWire/WirePlumber nicht neu starten
  --force           Fremde/abweichende Konfigurationsdatei ueberschreiben
                    (vorher wird ein Backup als .bak angelegt)
  --verbose, -v     Debug-Ausgaben aktivieren (oder RAOP_FIX_DEBUG=1)
  -h, --help        Diese Hilfe anzeigen
  --version         Version anzeigen

Beispiele:
  ./install.sh
  ./install.sh --mode soft
  ./install.sh --wizard
  ./install.sh --user --install-cli
  sudo ./install.sh --uninstall
  raop-fix status
EOF
}

parse_args() {
    while [ "$#" -gt 0 ]; do
        case "$1" in
            install)
                ACTION="install"
                ACTION_SET=1
                shift
                ;;
            disable)
                MODE="disable"
                ACTION="install"
                ACTION_SET=1
                shift
                ;;
            soft)
                MODE="soft"
                ACTION="install"
                ACTION_SET=1
                shift
                ;;
            uninstall)
                ACTION="uninstall"
                ACTION_SET=1
                shift
                ;;
            restore)
                ACTION="restore"
                ACTION_SET=1
                shift
                ;;
            status|check)
                ACTION="check"
                ACTION_SET=1
                shift
                ;;
            diagnose|diag)
                ACTION="diagnose"
                ACTION_SET=1
                shift
                ;;
            remove-cli)
                ACTION="remove-cli"
                ACTION_SET=1
                shift
                ;;
            --mode)
                [ "$#" -ge 2 ] || die "--mode benoetigt einen Wert (disable|soft)"
                MODE="$2"
                shift 2
                ;;
            --mode=*)
                MODE="${1#*=}"
                shift
                ;;
            --wizard)
                WIZARD=1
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
                ACTION_SET=1
                shift
                ;;
            --uninstall)
                ACTION="uninstall"
                ACTION_SET=1
                shift
                ;;
            --restore)
                ACTION="restore"
                ACTION_SET=1
                shift
                ;;
            --install-cli)
                INSTALL_CLI=1
                shift
                ;;
            --remove-cli)
                REMOVE_CLI=1
                if [ "$ACTION_SET" -eq 0 ]; then
                    ACTION="remove-cli"
                fi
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
            --verbose|-v)
                DEBUG=1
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
    if [ "$REMOVE_CLI" -eq 1 ] && [ "$ACTION" != "uninstall" ] && [ "$ACTION" != "remove-cli" ]; then
        die "--remove-cli kann nur allein oder zusammen mit uninstall verwendet werden."
    fi
    if [ "$INSTALL_CLI" -eq 1 ] && [ "$REMOVE_CLI" -eq 1 ]; then
        die "--install-cli und --remove-cli koennen nicht kombiniert werden."
    fi
    debug "Aktion=$ACTION Modus=$MODE Bereich=$SCOPE Benutzer=$REAL_USER Home=$REAL_HOME"
}

run_wizard() {
    local choice scope_choice
    info "Modus:"
    info "  1) AirPlay/RAOP komplett deaktivieren (empfohlen)"
    info "  2) AirPlay behalten, Hardware-Lautstaerke abschalten (Soft-Modus)"
    read -r -p "Auswahl [1]: " choice || choice=""
    case "${choice:-1}" in
        1) MODE="disable" ;;
        2) MODE="soft" ;;
        *) die "Ungueltige Auswahl: $choice" ;;
    esac

    info "Geltungsbereich:"
    info "  1) Systemweit /etc/pipewire (empfohlen)"
    info "  2) Nur fuer meinen Benutzer (~/.config/pipewire)"
    read -r -p "Auswahl [1]: " scope_choice || scope_choice=""
    case "${scope_choice:-1}" in
        1) SCOPE="system" ;;
        2) SCOPE="user" ;;
        *) die "Ungueltige Auswahl: $scope_choice" ;;
    esac
    debug "Wizard: Modus=$MODE Bereich=$SCOPE"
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

raop_modules_loaded() {
    command -v pactl >/dev/null 2>&1 || return 1
    pactl list modules short 2>/dev/null | grep -qi 'raop'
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

list_airplay_devices() {
    command -v avahi-browse >/dev/null 2>&1 || return 0
    timeout 3 avahi-browse -rtp _raop._tcp 2>/dev/null | awk -F';' '
        $1 == "=" {
            name = $4
            gsub(/\\064/, "@", name)
            gsub(/\\032/, " ", name)
            sub(/^[^@]*@/, "", name)
            addr = $8
            if (!(name in best) || addr !~ /:/) {
                best[name] = addr
            }
        }
        END {
            for (n in best) {
                print n " (" best[n] ")"
            }
        }
    ' | sort || true
}

show_airplay_devices() {
    if [ "$SKIP_DETECT" = "1" ]; then
        return 0
    fi
    local devices line
    devices="$(list_airplay_devices)"
    if [ -n "$devices" ]; then
        info "Gefundene AirPlay-/RAOP-Geraete:"
        while IFS= read -r line; do
            info "  - $line"
        done <<<"$devices"
    else
        info "Keine AirPlay-/RAOP-Geraete im Netzwerk gefunden (oder avahi-browse fehlt)."
    fi
}

check_install_hint() {
    if command -v rpm >/dev/null 2>&1 && ! rpm -q pipewire-config-raop >/dev/null 2>&1; then
        warn "pipewire-config-raop ist nicht installiert; der Fix ist hier vermutlich nicht noetig."
    fi
}

user_systemctl() {
    if [ "$(id -u)" -eq 0 ]; then
        local uid
        uid="$(id -u "$SUDO_USER")"
        runuser -u "$SUDO_USER" -- env \
            XDG_RUNTIME_DIR="/run/user/$uid" \
            DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
            systemctl --user "$@"
    else
        systemctl --user "$@"
    fi
}

user_pactl() {
    if [ "$(id -u)" -eq 0 ]; then
        local uid
        uid="$(id -u "$SUDO_USER")"
        runuser -u "$SUDO_USER" -- env \
            XDG_RUNTIME_DIR="/run/user/$uid" \
            DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
            LC_ALL=C pactl "$@"
    else
        LC_ALL=C pactl "$@"
    fi
}

capture_audio_state() {
    command -v pactl >/dev/null 2>&1 || return 0
    if [ "$(id -u)" -eq 0 ] && { [ -z "${SUDO_USER:-}" ] || [ "$SUDO_USER" = "root" ]; }; then
        return 0
    fi
    AUDIO_SINK="$(user_pactl get-default-sink 2>/dev/null || true)"
    if [ -z "$AUDIO_SINK" ]; then
        return 0
    fi
    if ! user_pactl list short sinks 2>/dev/null | awk '{print $2}' | grep -qxF "$AUDIO_SINK"; then
        debug "Standard-Sink $AUDIO_SINK nicht in der Sink-Liste, Audio-Status wird nicht gesichert"
        AUDIO_SINK=""
        return 0
    fi
    AUDIO_MUTE="$(user_pactl get-sink-mute "$AUDIO_SINK" 2>/dev/null || true)"
    AUDIO_VOLUME="$(user_pactl get-sink-volume "$AUDIO_SINK" 2>/dev/null || true)"
    debug "Audio-Status gesichert: Sink=$AUDIO_SINK Mute=$AUDIO_MUTE"
}

restore_audio_state() {
    if [ -z "$AUDIO_SINK" ]; then
        return 0
    fi
    command -v pactl >/dev/null 2>&1 || return 0

    local wait="${RAOP_FIX_RESTORE_WAIT:-5}" i=0
    while [ "$i" -lt "$wait" ]; do
        if user_pactl list short sinks 2>/dev/null | awk '{print $2}' | grep -qxF "$AUDIO_SINK"; then
            break
        fi
        sleep 1
        i=$((i + 1))
    done

    if ! user_pactl list short sinks 2>/dev/null | awk '{print $2}' | grep -qxF "$AUDIO_SINK"; then
        warn "Der vorherige Standard-Ausgang ($AUDIO_SINK) ist nach dem Neustart nicht verfuegbar."
        case "$AUDIO_SINK" in
            bluez_output.*)
                warn "Bluetooth-Headset ggf. in den Bluetooth-Einstellungen neu verbinden."
                ;;
        esac
        return 0
    fi

    local current_default
    current_default="$(user_pactl get-default-sink 2>/dev/null || true)"
    if [ -n "$current_default" ] && [ "$current_default" != "$AUDIO_SINK" ]; then
        user_pactl set-default-sink "$AUDIO_SINK" >/dev/null 2>&1 || true
    fi

    if printf '%s\n' "$AUDIO_MUTE" | grep -q 'Mute: no'; then
        user_pactl set-sink-mute "$AUDIO_SINK" 0 >/dev/null 2>&1 || \
            warn "Konnte die Stummschaltung fuer $AUDIO_SINK nicht aufheben."
    elif printf '%s\n' "$AUDIO_MUTE" | grep -q 'Mute: yes'; then
        user_pactl set-sink-mute "$AUDIO_SINK" 1 >/dev/null 2>&1 || true
    fi

    if [ -n "$AUDIO_VOLUME" ]; then
        local raw
        raw="$(printf '%s\n' "$AUDIO_VOLUME" | sed -n 's/.*front-left: *\([0-9][0-9]*\).*/\1/p' | head -n 1)"
        if [ -n "$raw" ]; then
            user_pactl set-sink-volume "$AUDIO_SINK" "$raw" >/dev/null 2>&1 || true
        fi
    fi
    debug "Audio-Status wiederhergestellt fuer $AUDIO_SINK"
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

    if [ "$(id -u)" -eq 0 ] && { [ -z "${SUDO_USER:-}" ] || [ "$SUDO_USER" = "root" ]; }; then
        warn "Als root ohne Benutzersitzung koennen die Audio-Dienste nicht neu gestartet werden."
        info "Bitte nach dem Login manuell ausfuehren: systemctl --user restart pipewire pipewire-pulse wireplumber"
        return 0
    fi

    capture_audio_state

    local rc=0
    debug "Starte PipeWire/WirePlumber neu"
    user_systemctl restart pipewire pipewire-pulse wireplumber || rc=$?

    if [ "$rc" -ne 0 ]; then
        warn "Audio-Dienste konnten nicht neu gestartet werden."
        info "Bitte manuell ausfuehren: systemctl --user restart pipewire pipewire-pulse wireplumber"
        return 0
    fi

    info "PipeWire/WirePlumber neu gestartet."
    if ! user_systemctl is-active --quiet pipewire; then
        warn "PipeWire scheint nach dem Neustart nicht zu laufen."
        info "Bei Problemen hilft: ./install.sh --uninstall (oder raop-fix uninstall)"
    fi
    restore_audio_state
}

post_install_check() {
    if ! command -v pactl >/dev/null 2>&1; then
        info "Kontrolle: pactl nicht gefunden - bitte './install.sh --check' nutzen."
        return 0
    fi
    if [ "$SETTLE_SECONDS" -gt 0 ] 2>/dev/null; then
        sleep "$SETTLE_SECONDS"
    fi

    local modules
    modules="$(pactl list modules short 2>/dev/null || true)"
    if [ "$MODE" = "soft" ]; then
        if ! printf '%s\n' "$modules" | grep -qi 'raop'; then
            warn "Soft-Modus konfiguriert, aber noch kein RAOP-Modul geladen (ggf. Dienste neu starten)."
            return 0
        fi
        if printf '%s\n' "$modules" | grep -i 'module-raop-sink' | grep -qv 'raop.disable-volume'; then
            warn "RAOP-Sink ohne raop.disable-volume gefunden - bitte './install.sh --check' pruefen."
            return 0
        fi
        info "OK: Soft-Modus aktiv (RAOP-Discovery laeuft, Hardware-Lautstaerke ist aus)."
    else
        if printf '%s\n' "$modules" | grep -qi 'raop'; then
            warn "RAOP-Modul ist nach dem Neustart noch geladen - bitte './install.sh --check' pruefen."
            return 0
        fi
        info "OK: RAOP ist deaktiviert (kein RAOP-Modul geladen)."
    fi
}

resolve_conf_dir() {
    if [ "$SCOPE" = "user" ]; then
        [ "$(id -u)" -ne 0 ] || die "Bitte --user ohne sudo ausfuehren."
        printf '%s' "$USER_CONF_DIR"
    else
        printf '%s' "$SYSTEM_CONF_DIR"
    fi
}

remove_file() {
    if [ "$SCOPE" = "system" ]; then
        as_root rm -f "$1"
    else
        rm -f "$1"
    fi
}

install_file_from() {
    local src="$1" dest="$2"
    if [ "$SCOPE" = "system" ]; then
        as_root install -Dm644 "$src" "$dest"
    else
        install -Dm644 "$src" "$dest"
    fi
}

restore_backup() {
    local target="$1" backup="$1.bak"
    if [ ! -f "$backup" ]; then
        return 1
    fi
    if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] wuerde Backup wiederherstellen: $backup -> $target"
        return 0
    fi
    install_file_from "$backup" "$target"
    remove_file "$backup"
    info "Backup wiederhergestellt: $target"
    return 0
}

install_cli() {
    local cli_dir cli_src diag_src
    cli_src="$SCRIPT_DIR/install.sh"
    diag_src="$SCRIPT_DIR/diagnose.sh"

    if [ "$SCOPE" = "user" ]; then
        cli_dir="$HOME/.local/bin"
    else
        cli_dir="/usr/local/bin"
    fi

    if [ "$SCOPE" = "system" ] && [ -x /usr/bin/raop-fix ]; then
        warn "/usr/bin/raop-fix existiert (z. B. aus dem RPM-Paket); /usr/local/bin/raop-fix wuerde diese Datei ueberschatten."
    fi

    if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] wuerde CLI installieren: $cli_dir/raop-fix, $cli_dir/raop-fix-diagnose"
        return 0
    fi

    if [ ! -f "$cli_src" ] || [ ! -f "$diag_src" ]; then
        warn "--install-cli benoetigt einen geklonten Repo-Checkout (install.sh und diagnose.sh im selben Verzeichnis)."
        return 0
    fi

    if [ "$SCOPE" = "user" ]; then
        mkdir -p "$cli_dir"
        install -m755 "$cli_src" "$cli_dir/raop-fix"
        install -m755 "$diag_src" "$cli_dir/raop-fix-diagnose"
    else
        as_root install -Dm755 "$cli_src" "$cli_dir/raop-fix"
        as_root install -Dm755 "$diag_src" "$cli_dir/raop-fix-diagnose"
    fi
    info "CLI installiert: $cli_dir/raop-fix (und raop-fix-diagnose)"
    case ":$PATH:" in
        *":$cli_dir:"*) ;;
        *) info "Hinweis: $cli_dir ist nicht in PATH." ;;
    esac
}

remove_cli() {
    local cli_dir target found=0
    if [ "$SCOPE" = "user" ]; then
        [ "$(id -u)" -ne 0 ] || die "Bitte --remove-cli mit --user ohne sudo ausfuehren."
        cli_dir="$HOME/.local/bin"
    else
        cli_dir="/usr/local/bin"
    fi

    if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] wuerde CLI entfernen: $cli_dir/raop-fix, $cli_dir/raop-fix-diagnose"
        return 0
    fi

    for target in "$cli_dir/raop-fix" "$cli_dir/raop-fix-diagnose"; do
        if [ -f "$target" ]; then
            if grep -qF 'fedora-pipewire-raop-volume-fix' "$target" || [ "$FORCE" -eq 1 ]; then
                remove_file "$target"
                info "CLI entfernt: $target"
                found=1
            else
                warn "$target wurde nicht von diesem Tool erstellt und wird nicht entfernt (--force zum Erzwingen)."
            fi
        fi
    done
    if [ "$found" -eq 0 ]; then
        info "Keine CLI von fedora-pipewire-raop-volume-fix gefunden in $cli_dir."
    fi
}

do_install() {
    local conf_dir target legacy backup
    conf_dir="$(resolve_conf_dir)"
    target="$conf_dir/$CONF_NAME"
    legacy="$conf_dir/$LEGACY_CONF_NAME"
    backup="$target.bak"
    debug "Konfigurationsziel: $target"

    if [ "$FORCE" -ne 1 ] && [ ! -f "$target" ] \
        && [ -f /etc/fedora-release ] \
        && command -v rpm >/dev/null 2>&1 \
        && ! rpm -q pipewire-config-raop >/dev/null 2>&1 \
        && ! raop_modules_loaded; then
        info "pipewire-config-raop ist nicht installiert und kein RAOP-Modul geladen - nichts zu tun."
        info "Mit --force kann der Fix trotzdem installiert werden."
        if [ "$INSTALL_CLI" -eq 1 ]; then
            install_cli
        fi
        return 0
    fi

    if [ -f "$target" ] && ! is_ours "$target" && [ "$FORCE" -ne 1 ]; then
        die "$target existiert und wurde nicht von diesem Tool erstellt. Mit --force ueberschreiben."
    fi

    if [ -f "$target" ] && ! is_ours "$target" && [ "$FORCE" -eq 1 ]; then
        if [ "$DRY_RUN" -eq 1 ]; then
            info "[dry-run] wuerde bestehende Datei sichern: $target -> $backup"
        else
            if [ "$SCOPE" = "system" ]; then
                as_root cp -a "$target" "$backup"
            else
                cp -a "$target" "$backup"
            fi
            info "Bestehende Datei gesichert: $backup"
        fi
    fi

    check_install_hint
    show_airplay_devices

    TMP_FILE="$(mktemp)"
    chmod 644 "$TMP_FILE"
    write_config_content "$TMP_FILE"

    if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] wuerde schreiben: $target (Modus: $MODE)"
        sed 's/^/    /' "$TMP_FILE"
        if is_legacy "$legacy"; then
            info "[dry-run] wuerde alte Konfiguration entfernen: $legacy"
        fi
        if [ "$INSTALL_CLI" -eq 1 ]; then
            install_cli
        fi
        restart_services
        return 0
    fi

    install_file_from "$TMP_FILE" "$target"
    info "Konfiguration geschrieben: $target (Modus: $MODE)"

    if is_legacy "$legacy"; then
        remove_file "$legacy"
        info "Alte Konfiguration entfernt: $legacy"
    fi

    if [ "$MODE" = "soft" ]; then
        warn "Soft-Modus aktiv: AirPlay bleibt nutzbar, aber bitte nach dem Neustart pruefen, ob der Lautsprecher seine Lautstaerke behaelt."
    fi

    if [ "$INSTALL_CLI" -eq 1 ]; then
        install_cli
    fi

    restart_services
    post_install_check
}

do_uninstall() {
    local conf_dir target legacy backup removed=0
    conf_dir="$(resolve_conf_dir)"
    target="$conf_dir/$CONF_NAME"
    legacy="$conf_dir/$LEGACY_CONF_NAME"
    backup="$target.bak"
    debug "Entferne Konfiguration in $conf_dir"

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

    if [ -f "$backup" ]; then
        if restore_backup "$target"; then
            info "Vorherige Konfiguration aus Backup wiederhergestellt."
        fi
        removed=1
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

    if [ "$REMOVE_CLI" -eq 1 ]; then
        remove_cli
    fi

    if [ "$removed" -eq 0 ]; then
        info "Keine Konfiguration von fedora-pipewire-raop-volume-fix gefunden in $conf_dir."
        return 0
    fi

    restart_services
    info "Fertig."
}

do_restore() {
    local conf_dir target backup
    conf_dir="$(resolve_conf_dir)"
    target="$conf_dir/$CONF_NAME"
    backup="$target.bak"

    if [ ! -f "$backup" ]; then
        die "Kein Backup gefunden: $backup"
    fi

    restore_backup "$target" || die "Backup konnte nicht wiederhergestellt werden."
    restart_services
    info "Fertig."
}

do_check() {
    local rc=0 file found=0 config_mode="" modules raop_mods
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
                    config_mode="soft"
                else
                    info "  $file (Modus: disable)"
                    if [ -z "$config_mode" ]; then
                        config_mode="disable"
                    fi
                fi
            elif is_legacy "$file"; then
                info "  $file (alte Konfiguration, deaktiviert RAOP)"
                if [ -z "$config_mode" ]; then
                    config_mode="disable"
                fi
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
        modules="$(pactl list modules short 2>/dev/null || true)"
        raop_mods="$(printf '%s\n' "$modules" | grep -i raop || true)"
        if [ -n "$raop_mods" ]; then
            printf '%s\n' "$raop_mods"
            if [ "$config_mode" = "soft" ]; then
                if printf '%s\n' "$raop_mods" | grep -i 'module-raop-sink' | grep -qv 'raop.disable-volume'; then
                    rc=1
                else
                    info "  (Soft-Modus: Hardware-Lautstaerke ist aus)"
                fi
            else
                rc=1
            fi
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
        info "  OK: kein unerwartetes RAOP-Modul geladen."
    else
        warn "RAOP ist noch aktiv - ggf. PipeWire/WirePlumber neu starten."
    fi
    return "$rc"
}

run_diagnose() {
    local diag=""
    if [ -x "$SCRIPT_DIR/raop-fix-diagnose" ]; then
        diag="$SCRIPT_DIR/raop-fix-diagnose"
    elif [ -x "$SCRIPT_DIR/diagnose.sh" ]; then
        diag="$SCRIPT_DIR/diagnose.sh"
    else
        die "diagnose.sh nicht gefunden. Bitte aus dem Repo-Checkout ausfuehren."
    fi
    if [ "$DEBUG" -eq 1 ]; then
        exec "$diag" --verbose
    else
        exec "$diag"
    fi
}

main() {
    parse_args "$@"

    if [ "$ACTION" = "diagnose" ]; then
        run_diagnose
    fi

    if [ "$WIZARD" -eq 1 ]; then
        if [ "$ACTION" != "install" ]; then
            die "--wizard ist nur fuer die Installation gedacht."
        fi
        run_wizard
    fi

    case "$ACTION" in
        install) do_install ;;
        uninstall) do_uninstall ;;
        restore) do_restore ;;
        check) do_check ;;
        remove-cli) remove_cli ;;
        *) die "Unbekannte Aktion: $ACTION" ;;
    esac
}

main "$@"
