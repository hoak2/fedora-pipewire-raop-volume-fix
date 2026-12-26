# Fedora: PipeWire RAOP/AirPlay setzt Lautsprecher auf 100 % Lautstärke

Workaround für das Problem, dass Fedora-Rechner AirPlay-/RAOP-Lautsprecher
(z. B. Sonos, WiiM, HomePods) ungefragt auf maximale Lautstärke stellen –
besonders beim Herunterfahren oder Neustart, teils auch beim Wechsel des
Energieprofils.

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

## Fix

Die RAOP-Erkennung per PipeWire-Konfiguration abschalten:

```ini
# /etc/pipewire/pipewire.conf.d/90-no-raop.conf
context.properties = {
    module.raop = false
}
```

Danach die Audio-Dienste des Benutzers neu starten:

```bash
systemctl --user restart pipewire pipewire-pulse wireplumber
```

### Automatisch mit Skript

```bash
./install.sh
```

### Rückgängig machen

```bash
./uninstall.sh
```

### Prüfen

```bash
pactl list modules short | grep -i raop   # sollte leer sein
pactl list sinks short                    # kein Sonos-/RAOP-Sink mehr
journalctl --user -b --no-pager | grep -i raop
```

## Alternative

Wenn du die AirPlay-Ausgabe vom Fedora-Rechner nicht brauchst, kannst du
statt der Konfigurationsdatei auch das Paket entfernen:

```bash
sudo dnf remove pipewire-config-raop
```

Die Konfigurationsdatei ist jedoch update-sicherer, weil installierte Pakete
bei einem Upgrade nicht automatisch wieder aktiviert werden.

## Einschränkung

Dieser Fix deaktiviert die AirPlay-/RAOP-Ausgabe vom Linux-Rechner
vollständig. Wenn du sie weiter nutzen willst, hilft dieser Workaround nicht;
dann braucht es eine Anpassung, die die Hardware-Lautstärkesteuerung von RAOP
abschaltet (`raop.disable-volume`).

## Getestet mit

- Fedora Linux 45 (KDE Plasma Edition)
- PipeWire 1.6.12
- WirePlumber 0.5.19
- Sonos One (AirPlay 2 / RAOP)
