# UniFi G6 Bullet without a Protect console

🇩🇪 [Deutsche Anleitung](README.de.md)

Use a UniFi G6 camera with **go2rtc, Home Assistant, Frigate and Apple Home**, with no UniFi Protect console. 4K and 720p streams, all local.

Tested with **one UVC G6 Bullet, firmware 4.74.1.67**, and a Raspberry Pi 5. Other G6 models or firmware versions may behave differently.

> [!WARNING]
> Not an official Ubiquiti project. The camera's own login banner says that changes via the command line can void the warranty. Only use this on a camera you own, at your own risk.

## How it works

```
G6 camera --FLV over TCP--> go2rtc --RTSP--> Home Assistant / Frigate / Apple Home
   ^                          :9552 = 4K
   |                          :9553 = 720p
   +-- timer checks every 2 min and restores the setting after a reboot
```

- The camera's video service `ubnt_streamer` reads `/etc/ubnt_streamer.json` first, if it exists.
- We take the camera's own default file, change tracks 0 and 1 from `extendedFlv` to plain `flv`, and set our server as the destination.
- No firmware is modified and no Ubiquiti files are included here.

### What is permanent in the camera, and what is not

| Part | Where | Survives a reboot? |
|---|---|---|
| SSH key | `/etc/persistent/system.cfg` | **yes** |
| Stream settings | `/etc/ubnt_streamer.json` | **no**, `/etc` is in RAM |

I also tried putting the destination into `/etc/persistent/ubnt_encoder.conf`. The streamer ignored it. So the key goes into the camera permanently, and a timer on your server restores the stream settings. In my reboot test the picture was back after about 3 minutes.

## You need

- A G6 camera that is **not adopted** by a Protect console, with SSH access
- A PoE switch or injector with **802.3af or better**. A passive 24 V injector does not work.
- A Linux machine that is always on, with Docker (Compose plugin), `python3` and `ssh`
- Fixed IP addresses for the camera and that machine (set them in your router)

## Setup

**1. Get the files**

```bash
git clone https://github.com/AlexHeini/unifi-g6-without-protect.git
cd unifi-g6-without-protect
cp g6.env.example g6.env
nano g6.env
```

Enter the camera IP and the IP of this machine.

**2. Put the SSH key into the camera (permanent)**

```bash
./g6.sh key
```

It asks for the camera password. On a camera that was never adopted, try `ubnt` / `ubnt`. The original config is kept on the camera as `/etc/persistent/system.cfg.before-g6`.

**3. Start go2rtc**

```bash
docker compose up -d
```

**4. Create and apply the stream settings**

```bash
./g6.sh config
./g6.sh apply
```

**5. Test.** Open this in VLC, with the IP of your server:

```
rtsp://SERVER-IP:8554/g6        4K
rtsp://SERVER-IP:8554/g6_sub    720p
```

**6. Restore the settings automatically after a reboot**

Adjust user and path in `systemd/g6-watch.service`, then:

```bash
sudo cp systemd/g6-watch.* /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now g6-watch.timer
```

Now unplug the camera once and check that the picture comes back.

## Home Assistant and Apple Home

- **Home Assistant:** add the "Generic Camera" integration with `rtsp://SERVER-IP:8554/g6`.
- **Apple Home:** add a second Generic Camera with `g6_sub` (720p), then a HomeKit Bridge entry in *accessory mode* for it. Set video and audio to `copy`.
- If Apple Home shows a still image but loads forever, `-bsf:v h264_mp4toannexb` is missing in `go2rtc.yaml`. It is already included here.

## Recording and detection with Frigate (optional)

Enter your server IP in `frigate/config/config.yml`, then:

```bash
docker compose --profile frigate up -d
docker logs frigate 2>&1 | grep -i password
```

Open `https://SERVER-IP:8971`. Detection runs on the 720p stream and recording uses 4K, kept for 3 days. On a Pi 5 the CPU detector takes about 70 ms per image, which is enough for one camera. For Home Assistant, install the [Frigate integration](https://github.com/blakeblackshear/frigate-hass-integration).

## Troubleshooting

| Problem | Check |
|---|---|
| No picture | `./g6.sh status`: do both `tcp://` lines show your server's IP? |
| "Connect failed" in the camera log | Normal while nobody is watching: go2rtc only opens the port on demand |
| Board id not found | Set `SYSID` in `g6.env` |
| Picture gone after a firmware update | The update may have removed this method. Avoid updates and do not adopt the camera. |

## Undo

```bash
sudo systemctl disable --now g6-watch.timer
./g6.sh revert
./g6.sh remove-key
```

A factory reset of the camera is the other way back.

## Security

- **Never forward these ports to the internet.** From outside, use a VPN such as Tailscale or WireGuard.
- The video travels unencrypted in your network, and RTSP has no password by default. You can set `username` and `password` under `rtsp:` in `go2rtc.yaml`.
- The go2rtc web interface has no login, so it only listens on `127.0.0.1` here.
- The key in `~/.ssh/g6_camera` has no passphrase because the timer needs it. Protect that machine.
- Respect the privacy law in your country. Do not film public paths or your neighbours.

## Status of testing

My own camera runs with this method. The `config`, `apply`, `watch` and `status` commands were checked against it. The key step was done on it by hand, and the script version was only tested in a container. The Compose file is derived from my `docker run` commands and has not been run as is. Please open an issue if something does not work.

## License

[MIT](LICENSE). UniFi and Ubiquiti are trademarks of Ubiquiti Inc.
