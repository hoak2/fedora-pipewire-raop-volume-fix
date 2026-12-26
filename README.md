# Fedora: PipeWire RAOP/AirPlay setzt Lautsprecher auf 100 % Lautstärke

Workaround für das Problem, dass Fedora-Rechner AirPlay-/RAOP-Lautsprecher
(z. B. Sonos, WiiM, HomePods) ungefragt auf maximale Lautstärke stellen –
besonders beim Herunterfahren oder Neustart, teils auch beim Wechsel des
Energieprofils.

> **English summary:** On Fedora, `pipewire-config-raop` enables AirPlay/RAOP
> discovery by default. PipeWire discovers network speakers via mDNS and sends
> volume commands even when the sink is not selected. On shutdown/session
> teardown some receivers jump to 100 % volume. This repo disables RAOP
> discovery system-wide (default) or keeps AirPlay but disables hardware
> volume control (`--mode soft`).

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

## Optionen

| Option | Verhalten | AirPlay bleibt? | Empfehlung |
|---|---|---|---|
| `--mode disable` (Standard) | RAOP-Erkennung komplett aus (`module.raop = false`) | nein | sicherste Wahl, wenn du kein AirPlay vom Linux-Rechner brauchst |
| `--mode soft` | AirPlay bleibt, aber `raop.disable-volume = true` (Lautstärke nur in Software) | ja | wenn du AirPlay nutzen willst – bitte nach dem Neustart testen |
| Paket entfernen (`dnf remove pipewire-config-raop`) | gleiche Wirkung wie `disable`, aber weniger update-sicher | nein | einfache Alternative |
| Sonos Volume Limit | Lautstärke-Obergrenze in der Sonos-App | – | zusätzliche Absicherung, keine Ursachenbehebung |

### Dateien

- Systemweit: `/etc/pipewire/pipewire.conf.d/90-raop-fix.conf`
- Pro Benutzer: `~/.config/pipewire/pipewire.conf.d/90-raop-fix.conf`

Die alte Version dieses Repos nutzte `90-no-raop.conf`; `install.sh` migriert
diese Datei automatisch, wenn sie unverändert ist.

## Installation

### Systemweit (Standard)

```bash
./install.sh
```

### AirPlay behalten (Soft-Modus)

```bash
./install.sh --mode soft
```

### Nur für den eigenen Benutzer

```bash
./install.sh --user
```

### Weitere Optionen

```bash
./install.sh --help
```

| Flag | Bedeutung |
|---|---|
| `--mode disable\|soft` | Modus wählen |
| `--user` | Benutzerkonfiguration statt `/etc` (ohne `sudo` ausführen) |
| `--system` | Systemweit (Standard) |
| `--check` | Zustand prüfen; Exit-Code 1, wenn RAOP noch aktiv ist |
| `--uninstall` | Konfiguration entfernen |
| `--dry-run`, `-n` | nur anzeigen, was gemacht würde |
| `--no-restart` | PipeWire/WirePlumber nicht neu starten |
| `--force` | fremde/abweichende Konfigurationsdatei überschreiben |

Nach der Installation werden `pipewire`, `pipewire-pulse` und `wireplumber`
neu gestartet. Bei `sudo ./install.sh` übernimmt das Skript den Benutzerbus
über `SUDO_USER`; als reines `root` ohne Sitzung wird nur ein Hinweis
ausgegeben.

### Rückgängig machen

```bash
./uninstall.sh
# oder benutzerspezifisch:
./uninstall.sh --user
```

## Prüfen & Diagnose

```bash
./install.sh --check
./diagnose.sh
```

Manuell:

```bash
pactl list modules short | grep -i raop   # sollte leer sein
pactl list sinks short                    # kein Sonos-/RAOP-Sink mehr
journalctl --user -b --no-pager | grep -i raop
```

## Einschränkung

Im Standardmodus ist die AirPlay-/RAOP-Ausgabe vom Linux-Rechner komplett
deaktiviert. Im Soft-Modus bleibt sie nutzbar, aber die Lautstärke wird nur
auf dem Rechner geregelt; die physischen Lautstärketasten des Sonos wirken
unter PipeWire ohnehin nicht.

## Getestet mit

- Fedora Linux 45 (KDE Plasma Edition)
- PipeWire 1.6.12
- WirePlumber 0.5.19
- Sonos One (AirPlay 2 / RAOP)

## Entwicklung

```bash
bash tests/test.sh
shellcheck install.sh uninstall.sh diagnose.sh tests/test.sh
```

## Lizenz

MIT – siehe [LICENSE](LICENSE).
