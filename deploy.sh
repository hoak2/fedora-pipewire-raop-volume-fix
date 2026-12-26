#!/usr/bin/env bash
# Deploy the RAOP volume fix to multiple hosts via SSH.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALLER="$SCRIPT_DIR/install.sh"

MODE="disable"
REMOTE_ACTION=""
NO_RESTART=0
DRY_RUN=0
HOSTS=()
SSH_OPTS=()

usage() {
    cat <<'EOF'
RAOP-Fix per SSH auf mehrere Hosts ausrollen

Verwendung:
  ./deploy.sh [OPTIONEN] user@host [user@host ...]

Optionen:
  --mode disable|soft   Modus fuer die Installation (Standard: disable)
  --check               Nur pruefen (install.sh --check)
  --uninstall           Fix auf den Hosts entfernen
  --no-restart          Audio-Dienste nicht neu starten
  --dry-run, -n         Nur anzeigen, was ausgefuehrt wuerde
  --identity FILE, -i FILE
                        SSH-Identitaetsdatei (wie ssh -i)
  --ssh-option OPTION   Zusaetzliche SSH-Option (wie ssh -o), wiederholbar
  -h, --help            Diese Hilfe anzeigen

Hinweis:
  Benoetigt SSH-Zugriff und passwortloses sudo (-n) auf den Zielhosts.
  Der Installer wird ueber stdin uebertragen, das Repo muss lokal nicht
  auf den Hosts vorhanden sein.

Beispiele:
  ./deploy.sh --mode disable ano@vm1 ano@vm2
  ./deploy.sh --check ano@vm1 anno@host3
  ./deploy.sh --uninstall ano@vm1
EOF
}

parse_args() {
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --mode)
                [ "$#" -ge 2 ] || { echo "Fehler: --mode benoetigt einen Wert" >&2; exit 1; }
                MODE="$2"
                shift 2
                ;;
            --mode=*)
                MODE="${1#*=}"
                shift
                ;;
            --check)
                REMOTE_ACTION="check"
                shift
                ;;
            --uninstall)
                REMOTE_ACTION="uninstall"
                shift
                ;;
            --no-restart)
                NO_RESTART=1
                shift
                ;;
            --dry-run|-n)
                DRY_RUN=1
                shift
                ;;
            --identity|-i)
                [ "$#" -ge 2 ] || { echo "Fehler: --identity benoetigt eine Datei" >&2; exit 1; }
                SSH_OPTS+=(-i "$2")
                shift 2
                ;;
            --ssh-option|-o)
                [ "$#" -ge 2 ] || { echo "Fehler: --ssh-option benoetigt einen Wert" >&2; exit 1; }
                SSH_OPTS+=(-o "$2")
                shift 2
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            --)
                shift
                while [ "$#" -gt 0 ]; do
                    HOSTS+=("$1")
                    shift
                done
                ;;
            -*)
                usage >&2
                echo "Fehler: Unbekannte Option: $1" >&2
                exit 1
                ;;
            *)
                HOSTS+=("$1")
                shift
                ;;
        esac
    done

    case "$MODE" in
        disable|soft) ;;
        *) echo "Fehler: Ungueltiger Modus: $MODE (erlaubt: disable, soft)" >&2; exit 1 ;;
    esac
    if [ "${#HOSTS[@]}" -eq 0 ]; then
        usage >&2
        echo "Fehler: mindestens einen Host angeben." >&2
        exit 1
    fi
    if [ ! -f "$INSTALLER" ]; then
        echo "Fehler: $INSTALLER nicht gefunden." >&2
        exit 1
    fi
}

parse_args "$@"

REMOTE_ARGS=""
case "$REMOTE_ACTION" in
    check) REMOTE_ARGS="--check" ;;
    uninstall) REMOTE_ARGS="--uninstall" ;;
    "") REMOTE_ARGS="--mode $MODE" ;;
esac
if [ "$NO_RESTART" -eq 1 ]; then
    REMOTE_ARGS="$REMOTE_ARGS --no-restart"
fi

failed=0
for host in "${HOSTS[@]}"; do
    printf '== %s ==\n' "$host"
    if [ "$DRY_RUN" -eq 1 ]; then
        printf '[dry-run] ssh %s "sudo -n bash -s -- %s" < install.sh\n' "$host" "$REMOTE_ARGS"
        continue
    fi
    # REMOTE_ARGS contains only validated flags and runs on the remote side.
    # shellcheck disable=SC2029
    if ssh "${SSH_OPTS[@]}" "$host" "sudo -n bash -s -- $REMOTE_ARGS" <"$INSTALLER"; then
        printf 'OK: %s\n' "$host"
    else
        printf 'FEHLER: %s\n' "$host" >&2
        failed=1
    fi
done

exit "$failed"
