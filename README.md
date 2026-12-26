# Fedora: PipeWire RAOP/AirPlay setzt Lautsprecher auf 100 % Lautstärke

> **Problem:** Ein Sonos-/AirPlay-Lautsprecher springt beim Herunterfahren oder
> Neustart eines Fedora-Rechners auf 100 % Lautstärke – auch wenn er gar nicht
> als Ausgabegerät ausgewählt ist.
>
> **Fix in 10 Sekunden:**
> ```bash
> curl -fsSL https://raw.githubusercontent.com/hoak2/fedora-pipewire-raop-volume-fix/main/install.sh | bash
> ```
>
> **Rückgängig:**
> ```bash
> curl -fsSL https://raw.githubusercontent.com/hoak2/fedora-pipewire-raop-volume-fix/main/install.sh | bash -s -- --uninstall
> ```
>
> Skript vorher ansehen: `curl -fsSL https://raw.githubusercontent.com/hoak2/fedora-pipewire-raop-volume-fix/main/install.sh | less`
> (für reproduzierbare Installationen einen Tag in der URL verwenden, z. B. `v1.4.0`).

> **English summary:** On Fedora, `pipewire-config-raop` enables AirPlay/RAOP
> discovery by default. PipeWire discovers network speakers via mDNS and sends
> volume commands even when the sink is not selected. On shutdown/session
> teardown some receivers jump to 100 % volume. This repo disables RAOP
> discovery system-wide (default), keeps AirPlay with software-only volume
> (`--mode soft`), provides an interactive wizard, a `raop-fix` CLI, backup/
> restore, multi-host deploy via SSH, diagnostics and an RPM spec.

## Inhaltsverzeichnis

- [Welche Option passt zu mir?](#welche-option-passt-zu-mir)
- [Symptom](#symptom)
- [Ursache](#ursache)
- [Schnellstart](#schnellstart)
  - [Einzeiler ohne Klonen](#einzeiler-ohne-klonen)
  - [Aus dem geklonten Repo](#aus-dem-geklonten-repo)
  - [Dateien](#dateien)
- [Befehle & Optionen](#befehle--optionen)
  - [`raop-fix`-CLI](#raop-fix-cli)
- [Backup & Rollback](#backup--rollback)
- [Audio-Zustand nach dem Neustart](#audio-zustand-nach-dem-neustart)
- [Prüfen & Diagnose](#prüfen--diagnose)
- [Mehrere Rechner per SSH](#mehrere-rechner-per-ssh)
- [RPM-Paket](#rpm-paket)
- [Problem melden](#problem-melden)
- [Einschränkung](#einschränkung)
- [Getestet mit](#getestet-mit)
- [Entwicklung](#entwicklung)
- [Lizenz](#lizenz)

## Welche Option passt zu mir?

| Option | Verhalten | AirPlay bleibt? | Empfehlung |
|---|---|---|---|
| `--mode disable` (Standard) | RAOP-Erkennung komplett aus (`module.raop = false`) | nein | sicherste Wahl, wenn du kein AirPlay vom Linux-Rechner brauchst |
| `--mode soft` | AirPlay bleibt, aber `raop.disable-volume = true` (Lautstärke nur in Software) | ja | wenn du AirPlay nutzen willst – nach dem Neustart testen |
| `--wizard` | fragt interaktiv nach Modus und Geltungsbereich | je nach Wahl | für den Einstieg ohne Flags |
| `--user` | nur `~/.config/pipewire` statt `/etc/pipewire` | je nach Modus | wenn nur ein Benutzer betroffen ist |
| RPM-Paket | konfiguriert per Paketinstallation | nein | auf mehreren Fedora-Rechnern |
| `dnf remove pipewire-config-raop` | gleiche Wirkung wie `disable` | nein | einfache Alternative, weniger update-sicher |
| Sonos Volume Limit | Lautstärke-Obergrenze in der Sonos-App | – | zusätzliche Absicherung, keine Ursachenbehebung |

## Symptom

- Ein Netzwerk-Lautsprecher (z. B. Sonos One) springt auf 100 % Lautstärke.
- Tritt beim Herunterfahren/Neustart eines Fedora-Rechners auf.
- Betrifft auch Rechner, auf denen der Lautsprecher nicht als Ausgabegerät
  ausgewählt oder in den Soundeinstellungen stummgeschaltet ist.
- Nur manche Rechner sind betroffen.

## Ursache

Das Paket `pipewire-config-raop` aktiviert auf Fedora standardmäßig die
AirPlay-/RAOP-Erkennung in PipeWire:

```text
/usr/share/pipewire/pipewire.conf.d/50-raop.conf
  -> ../pipewire.conf.avail/50-raop.conf
```

Darin wird `libpipewire-module-raop-discover` geladen. PipeWire findet
AirPlay-fähige Geräte per mDNS/Avahi und legt für jedes Gerät einen RAOP-Sink
an – auch ohne dass er ausgewählt ist. Beim Öffnen und Schließen einer
RAOP-Session sendet PipeWire Lautstärkebefehle an das Gerät. Beim
Herunterfahren (Session-Teardown) interpretiert der Lautsprecher das
resultierende Signal als 100 % Lautstärke.

Betroffen sind Rechner, auf denen `pipewire-config-raop` installiert ist.
Prüfen mit:

```bash
rpm -q pipewire-config-raop
```

Bekannte Berichte:

- Fedora Discussion: „Airplay raop sets speaker volume to max“
  <https://discussion.fedoraproject.org/t/airplay-raop-sets-speaker-volume-to-max/200137>
- Fedora Discussion: „Airplay audio outputs discovery enabled by default“
  <https://discussion.fedoraproject.org/t/airplay-audio-outputs-discovery-enabled-by-default/166328>
- Fedora Discussion: „Fedora 45 KDE changes WiiM amp volume to 100%“
  <https://discussion.fedoraproject.org/t/fedora-45-kde-changes-wiim-amp-volume-to-100/209887>

## Schnellstart

### Einzeiler ohne Klonen

```bash
# Standard: RAOP/AirPlay deaktivieren
curl -fsSL https://raw.githubusercontent.com/hoak2/fedora-pipewire-raop-volume-fix/main/install.sh | bash

# Soft-Modus: AirPlay behalten, nur Hardware-Lautstärke aus
curl -fsSL https://raw.githubusercontent.com/hoak2/fedora-pipewire-raop-volume-fix/main/install.sh | bash -s -- --mode soft

# Status prüfen
curl -fsSL https://raw.githubusercontent.com/hoak2/fedora-pipewire-raop-volume-fix/main/install.sh | bash -s -- --check

# Rückgängig
curl -fsSL https://raw.githubusercontent.com/hoak2/fedora-pipewire-raop-volume-fix/main/install.sh | bash -s -- --uninstall
```

### Aus dem geklonten Repo

```bash
git clone https://github.com/hoak2/fedora-pipewire-raop-volume-fix.git
cd fedora-pipewire-raop-volume-fix

./install.sh                  # systemweit, Modus disable
./install.sh --mode soft      # systemweit, AirPlay bleibt (Soft-Modus)
./install.sh --wizard         # interaktiv: Modus + Geltungsbereich wählen
./install.sh --user           # nur für den eigenen Benutzer
```

Nach der Installation werden `pipewire`, `pipewire-pulse` und `wireplumber`
neu gestartet, gefundene AirPlay-/RAOP-Geräte angezeigt und der Zustand
automatisch geprüft. Bei `sudo ./install.sh` übernimmt das Skript den
Benutzerbus über `SUDO_USER`; als reines `root` ohne Sitzung wird nur ein
Hinweis ausgegeben.

### Dateien

- Systemweit: `/etc/pipewire/pipewire.conf.d/90-raop-fix.conf`
- Pro Benutzer: `~/.config/pipewire/pipewire.conf.d/90-raop-fix.conf`

Die alte Version dieses Repos nutzte `90-no-raop.conf`; `install.sh` migriert
diese Datei automatisch, wenn sie unverändert ist.

## Befehle & Optionen

```bash
./install.sh [BEFEHL] [OPTIONEN]
```

| Befehl | Bedeutung |
|---|---|
| `install` | Fix installieren (Standard) |
| `disable` | RAOP/AirPlay-Erkennung komplett abschalten |
| `soft` | AirPlay behalten, Hardware-Lautstärke abschalten |
| `uninstall` | Konfiguration entfernen (Backup wird wiederhergestellt) |
| `restore` | Gesicherte Konfiguration wiederherstellen |
| `status`, `check` | Zustand prüfen; Exit-Code 1, wenn RAOP unerwartet aktiv ist |
| `diagnose` | ausführliche Diagnose ausgeben |
| `remove-cli` | installierte `raop-fix`-CLI entfernen |

| Flag | Bedeutung |
|---|---|
| `--mode disable\|soft` | Modus wählen |
| `--wizard` | interaktiv nach Modus und Geltungsbereich fragen |
| `--user` | Benutzerkonfiguration statt `/etc` (ohne `sudo` ausführen) |
| `--system` | systemweit (Standard) |
| `--install-cli` | `raop-fix` und `raop-fix-diagnose` installieren (Repo-Checkout nötig) |
| `--remove-cli` | installierte CLI entfernen (allein oder mit `uninstall` kombiniert) |
| `--check` | Zustand prüfen |
| `--uninstall` | Konfiguration entfernen |
| `--restore` | Backup wiederherstellen |
| `--dry-run`, `-n` | nur anzeigen, was gemacht würde |
| `--no-restart` | PipeWire/WirePlumber nicht neu starten |
| `--force` | fremde/abweichende Konfigurationsdatei überschreiben (Backup als `.bak`) |
| `--verbose`, `-v` | Debug-Ausgaben (`RAOP_FIX_DEBUG=1` geht auch) |

### `raop-fix`-CLI

Mit `--install-cli` (im geklonten Repo) stehen danach kurze Befehle bereit:

```bash
raop-fix status
raop-fix disable
raop-fix soft
raop-fix uninstall
raop-fix restore
raop-fix diagnose
raop-fix remove-cli
```

Ziel: `~/.local/bin/raop-fix` bei `--user`, sonst `/usr/local/bin/raop-fix`
(plus `raop-fix-diagnose`). `uninstall` entfernt standardmäßig nur die
PipeWire-Konfiguration und lässt die CLI stehen; mit `uninstall --remove-cli`
wird beides entfernt. Wenn bereits ein RPM-Paket mit `/usr/bin/raop-fix`
installiert ist, weist `--install-cli` auf die Überlagerung durch
`/usr/local/bin/raop-fix` hin.

## Backup & Rollback

Wenn mit `--force` eine fremde Konfigurationsdatei überschrieben wird, legt
das Skript vorher `<ziel>.bak` an. `--restore` stellt sie wieder her;
`--uninstall` stellt sie ebenfalls automatisch wieder her und entfernt das
Backup. Nach einem Neustart prüft das Skript, ob PipeWire läuft, und weist bei
Problemen auf `--uninstall` hin.

## Audio-Zustand nach dem Neustart

Beim Neustart von PipeWire/WirePlumber kann es vorkommen, dass ein aktives
Ausgabegerät (z. B. ein Bluetooth-Headset unter GNOME) stummgeschaltet wird
oder seine Lautstärke verliert. Das Skript merkt sich deshalb vor dem
Neustart den Standard-Sink, dessen Stummschaltung und Lautstärke und stellt
beides danach wieder her. Bei Bluetooth-Sinks wartet es kurz, ob das Gerät
wieder auftaucht; falls nicht, gibt es einen Hinweis zum erneuten Verbinden.
Mit `RAOP_FIX_RESTORE_WAIT=10` lässt sich die Wartezeit in Sekunden erhöhen
(Standard: 5).

## Prüfen & Diagnose

```bash
./install.sh --check
./diagnose.sh
./diagnose.sh --verbose
```

Manuell:

```bash
pactl list modules short | grep -i raop   # im Modus disable leer
pactl list sinks short
journalctl --user -b --no-pager | grep -i raop
```

Der Installer erkennt per `avahi-browse -rtp _raop._tcp`, welche
AirPlay-/RAOP-Geräte im Netz sichtbar sind. Ist `pipewire-config-raop` nicht
installiert und kein RAOP-Modul geladen, meldet er „nichts zu tun“ und legt
keine unnötige Konfiguration an (außer mit `--force`).

## Mehrere Rechner per SSH

```bash
./deploy.sh --mode disable ano@vm1 ano@vm2
./deploy.sh --check ano@vm1
./deploy.sh --uninstall ano@vm1
./deploy.sh --dry-run --mode soft host1 host2
```

Benoetigt SSH-Zugriff und passwortloses `sudo -n` auf den Zielhosts. Der
Installer wird über stdin übertragen; das Repo muss auf den Hosts nicht
vorhanden sein. Für eigene Schlüssel/SSH-Optionen gibt es `--identity`/`-i`
und `--ssh-option`/`-o` (wiederholbar), z. B.:

```bash
./deploy.sh --identity ~/.ssh/swg-test_ed25519 \
    --ssh-option StrictHostKeyChecking=accept-new --check swgtest@192.168.122.63
```

## RPM-Paket

Direkt aus einem GitHub-Release installieren (Fedora-Version im Dateinamen
beachten, z. B. `fc45` oder `fc44`):

```bash
sudo dnf install https://github.com/hoak2/fedora-pipewire-raop-volume-fix/releases/download/v1.4.0/fedora-pipewire-raop-volume-fix-1.4.0-1.fc45.noarch.rpm
raop-fix status
```

Oder lokal bauen (Voraussetzung: `rpm-build`, also `sudo dnf install rpm-build`):

```bash
./packaging/build-rpm.sh
sudo dnf install rpmbuild/RPMS/noarch/fedora-pipewire-raop-volume-fix-1.4.0-1.fc*.noarch.rpm
raop-fix status
```

Der CI-Workflow hängt das gebaute RPM bei jedem Tag `vX.Y.Z` automatisch an
das GitHub-Release an.

Das Paket installiert die Deaktivierungs-Konfiguration nach
`/etc/pipewire/pipewire.conf.d/90-raop-fix.conf` sowie `raop-fix` und
`raop-fix-diagnose` nach `/usr/bin/`. Der Spec liegt unter
`packaging/fedora-pipewire-raop-volume-fix.spec` und eignet sich auch für ein
COPR-Repo (COPR-Projekt anlegen und SCM-Build bzw. SRPM hochladen).

## Problem melden

Wenn ein Lautsprecher trotz Fix auf 100 % springt oder etwas anderes nicht
funktioniert:

1. `./diagnose.sh` (oder `raop-fix-diagnose`) ausführen und die Ausgabe
   kopieren.
2. Neues Issue anlegen: <https://github.com/hoak2/fedora-pipewire-raop-volume-fix/issues/new>
   (die Vorlage fragt nach Fedora-/PipeWire-Version, Gerät und Diagnose).
3. Modus, Installationsweg (Skript/RPM) und ob `--mode soft` getestet wurde
   angeben.

## Einschränkung

Im Standardmodus ist die AirPlay-/RAOP-Ausgabe vom Linux-Rechner komplett
deaktiviert. Im Soft-Modus bleibt sie nutzbar, aber die Lautstärke wird nur
auf dem Rechner geregelt; die physischen Lautstärketasten des Sonos wirken
unter PipeWire ohnehin nicht.

## Getestet mit

- Fedora Linux 45 (KDE Plasma Edition)
- Fedora Workstation 45 (GNOME)
- PipeWire 1.6.12
- WirePlumber 0.5.19
- Sonos One (AirPlay 2 / RAOP)

Der Soft-Modus wurde live mit einem Sonos One geprüft: Der RAOP-Sink wurde
mit `raop.disable-volume: true` angelegt, die Sonos-Lautstärke blieb vor und
nach einem PipeWire-Neustart unverändert.

## Entwicklung

```bash
bash tests/test.sh
shellcheck install.sh uninstall.sh diagnose.sh deploy.sh release.sh packaging/build-rpm.sh tests/test.sh
```

GitHub Actions führt Tests, ShellCheck und einen RPM-Build aus; bei Tags wird
das RPM ans Release gehängt.

Release vorbereiten (Version in `install.sh`, Spec und README hochziehen,
Commit, Tag, optional Push + GitHub-Release):

```bash
./release.sh 1.4.0 --dry-run
./release.sh 1.4.0 --push
```

## Lizenz

MIT – siehe [LICENSE](LICENSE).
