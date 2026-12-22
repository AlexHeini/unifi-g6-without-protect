# UniFi G6 Bullet ohne Protect-Konsole

🇬🇧 [English guide](README.md)

Eine UniFi-G6-Kamera mit **go2rtc, Home Assistant, Frigate und Apple Home** nutzen, ganz ohne UniFi-Protect-Konsole. 4K und 720p, alles lokal.

Getestet mit **einer UVC G6 Bullet, Firmware 4.74.1.67**, und einem Raspberry Pi 5. Andere G6-Modelle oder Firmware-Versionen können sich anders verhalten.

> [!WARNING]
> Kein offizielles Ubiquiti-Projekt. Die Kamera weist beim Anmelden selbst darauf hin, dass Änderungen über die Kommandozeile die Garantie kosten können. Nur an der eigenen Kamera und auf eigenes Risiko.

## So funktioniert es

```
G6-Kamera --FLV über TCP--> go2rtc --RTSP--> Home Assistant / Frigate / Apple Home
   ^                          :9552 = 4K
   |                          :9553 = 720p
   +-- ein Timer prüft alle 2 Minuten und setzt die Einstellung nach einem Neustart neu
```

- Der Videodienst `ubnt_streamer` der Kamera liest zuerst `/etc/ubnt_streamer.json`, falls es die Datei gibt.
- Wir nehmen die Standarddatei der Kamera, stellen Spur 0 und 1 von `extendedFlv` auf normales `flv` um und tragen den eigenen Server als Ziel ein.
- Die Firmware wird nicht verändert, und hier liegen keine Dateien von Ubiquiti.

### Was fest in der Kamera bleibt und was nicht

| Teil | Wo | Übersteht einen Neustart? |
|---|---|---|
| SSH-Schlüssel | `/etc/persistent/system.cfg` | **ja** |
| Stream-Einstellung | `/etc/ubnt_streamer.json` | **nein**, `/etc` liegt im RAM |

Ich habe auch versucht, das Ziel in `/etc/persistent/ubnt_encoder.conf` einzutragen. Der Videodienst hat das ignoriert. Deshalb kommt der Schlüssel fest in die Kamera, und ein Timer auf dem Server setzt die Stream-Einstellung neu. In meinem Test war das Bild nach einem Neustart in etwa 3 Minuten wieder da.

## Das brauchst du

- Eine G6-Kamera, die **nicht an einer Protect-Konsole angemeldet** ist, mit SSH-Zugang
- PoE-Switch oder Injektor mit **mindestens 802.3af**. Ein passiver 24-V-Injektor reicht nicht.
- Einen Linux-Rechner, der immer läuft, mit Docker (samt Compose-Plugin), `python3` und `ssh`
- Feste IP-Adressen für die Kamera und den Rechner (im Router einstellen)

## Einrichten

**1. Dateien holen**

```bash
git clone https://github.com/AlexHeini/unifi-g6-without-protect.git
cd unifi-g6-without-protect
cp g6.env.example g6.env
nano g6.env
```

Trage die IP der Kamera und die IP dieses Rechners ein.

**2. SSH-Schlüssel fest in die Kamera einbauen**

```bash
./g6.sh key
```

Du wirst nach dem Kamera-Passwort gefragt. Bei einer Kamera, die nie angemeldet war, versuch `ubnt` / `ubnt`. Die ursprüngliche Datei bleibt auf der Kamera als `/etc/persistent/system.cfg.before-g6` erhalten.

**3. go2rtc starten**

```bash
docker compose up -d
```

**4. Stream-Einstellung erzeugen und übertragen**

```bash
./g6.sh config
./g6.sh apply
```

**5. Testen.** In VLC öffnen, mit der IP deines Servers:

```
rtsp://SERVER-IP:8554/g6        4K
rtsp://SERVER-IP:8554/g6_sub    720p
```

**6. Einstellung nach einem Neustart automatisch wiederherstellen**

Benutzer und Pfad in `systemd/g6-watch.service` anpassen, dann:

```bash
sudo cp systemd/g6-watch.* /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now g6-watch.timer
```

Zieh die Kamera danach einmal vom Strom und prüfe, ob das Bild wiederkommt.

## Home Assistant und Apple Home

- **Home Assistant:** Integration „Generic Camera“ mit `rtsp://SERVER-IP:8554/g6` anlegen.
- **Apple Home:** eine zweite Generic Camera mit `g6_sub` (720p) anlegen und dafür einen HomeKit-Bridge-Eintrag im *Zubehörmodus*. Video und Ton auf `copy` stellen.
- Zeigt Apple Home nur ein Standbild und lädt endlos, fehlt `-bsf:v h264_mp4toannexb` in der `go2rtc.yaml`. Hier ist es schon drin.

## Aufnahme und Erkennung mit Frigate (optional)

Server-IP in `frigate/config/config.yml` eintragen, dann:

```bash
docker compose --profile frigate up -d
docker logs frigate 2>&1 | grep -i password
```

Öffne `https://SERVER-IP:8971`. Erkannt wird auf dem 720p-Bild, aufgenommen in 4K, 3 Tage lang. Auf einem Pi 5 braucht die Erkennung über den Prozessor etwa 70 ms pro Bild, das reicht für eine Kamera. Für Home Assistant gibt es die [Frigate-Integration](https://github.com/blakeblackshear/frigate-hass-integration).

## Wenn etwas nicht klappt

| Problem | Prüfen |
|---|---|
| Kein Bild | `./g6.sh status`: Steht in beiden `tcp://`-Zeilen die IP deines Servers? |
| „Connect failed“ im Kamera-Protokoll | Normal, solange niemand zuschaut: go2rtc öffnet den Port erst bei Bedarf |
| Board id not found | `SYSID` in `g6.env` eintragen |
| Bild weg nach einem Firmware-Update | Das Update kann diesen Weg entfernt haben. Keine Updates machen und die Kamera nicht an Protect anmelden. |

## Rückgängig machen

```bash
sudo systemctl disable --now g6-watch.timer
./g6.sh revert
./g6.sh remove-key
```

Alternativ die Kamera auf Werkseinstellungen zurücksetzen.

## Sicherheit

- **Diese Ports nie ins Internet freigeben.** Von unterwegs ein VPN wie Tailscale oder WireGuard nutzen.
- Das Bild läuft unverschlüsselt durchs Heimnetz, und RTSP hat ab Werk kein Passwort. In der `go2rtc.yaml` kannst du unter `rtsp:` `username` und `password` setzen.
- Die Weboberfläche von go2rtc hat keine Anmeldung und ist hier deshalb nur auf `127.0.0.1` erreichbar.
- Der Schlüssel `~/.ssh/g6_camera` hat keine Passphrase, weil der Timer ihn braucht. Sichere den Rechner entsprechend.
- Achte auf den Datenschutz: keine öffentlichen Wege und keine Nachbarn filmen.

## Was getestet ist

Meine eigene Kamera läuft mit dieser Methode. Die Befehle `config`, `apply`, `watch` und `status` habe ich daran geprüft. Den Schlüssel habe ich dort von Hand eingebaut, die Skript-Version davon ist nur in einem Container getestet. Die Compose-Datei ist aus meinen `docker run`-Befehlen abgeleitet und so noch nicht gelaufen. Wenn etwas nicht klappt, schreib gern ein Issue.

## Lizenz

[MIT](LICENSE). UniFi und Ubiquiti sind Marken von Ubiquiti Inc.
