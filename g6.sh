#!/bin/sh
# Streams a UniFi G6 camera to your own server, without a Protect console.
# Usage: ./g6.sh key | config | apply | watch | status | revert | remove-key
set -eu
cd "$(dirname "$0")"
[ -f g6.env ] || { echo "Copy g6.env.example to g6.env and edit it first."; exit 1; }
. ./g6.env
: "${CAM_IP:?}" "${RECEIVER_IP:?}" "${CAM_USER:=ubnt}" "${KEY:=$HOME/.ssh/g6_camera}" "${PORT_HIGH:=9552}" "${PORT_MEDIUM:=9553}"
mkdir -p data
CONF=data/ubnt_streamer.json
cam() { ssh -i "$KEY" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=8 "$CAM_USER@$CAM_IP" "$@"; }

case "${1:-}" in
key)
  # Creates an SSH key and stores it permanently on the camera (asks for the camera password once).
  [ -f "$KEY" ] || ssh-keygen -q -t ecdsa -b 256 -N "" -C g6-camera -f "$KEY"
  read -r TYPE VALUE _ < "$KEY.pub"
  ssh "$CAM_USER@$CAM_IP" "TYPE='$TYPE' VALUE='$VALUE' sh -s" <<'REMOTE'
set -e
CFG=/etc/persistent/system.cfg
if grep -q '^sshd.auth.key.1.value=' $CFG && ! grep -q '^sshd.auth.key.1.comment=g6-camera$' $CFG; then
  echo "Key slot 1 is already used by another key. Nothing changed."; exit 1
fi
[ -f $CFG.before-g6 ] || cp $CFG $CFG.before-g6
grep -v '^sshd\.auth\.key\.1\.' $CFG > /tmp/system.cfg.new
printf 'sshd.auth.key.1.status=enabled\nsshd.auth.key.1.type=%s\nsshd.auth.key.1.value=%s\nsshd.auth.key.1.comment=g6-camera\n' "$TYPE" "$VALUE" >> /tmp/system.cfg.new
cat /tmp/system.cfg.new > $CFG
rm /tmp/system.cfg.new
# Active right now, without a reboot:
grep -qF "$VALUE" /etc/dropbear/authorized_keys 2>/dev/null || echo "$TYPE $VALUE g6-camera" >> /etc/dropbear/authorized_keys
sync
REMOTE
  cam true && echo "OK: key login works."
  ;;
config)
  # Reads the camera's own default file and changes only format and destination of tracks 0 and 1.
  S="${SYSID:-}"
  if [ -z "$S" ]; then
    S=$(cam 'cat /var/etc/board.info' | sed -n 's/^board\.sysid=\(0x\)\{0,1\}//p' | tr 'A-F' 'a-f' | tr -d '\r')
  fi
  [ -n "$S" ] || { echo "Board id not found. See: ls /usr/etc/ubnt_streamer_sysid_* on the camera, then set SYSID in g6.env."; exit 1; }
  cam "cat /usr/etc/ubnt_streamer_sysid_$S.json" > data/default.json
  python3 - data/default.json "$CONF" "$RECEIVER_IP" "$PORT_HIGH" "$PORT_MEDIUM" <<'PY'
import json, sys
src, dst, ip, high, medium = sys.argv[1:]
d = json.load(open(src))
videos = d["video"]["vins"]["0"]["videos"]
for track, port in (("0", high), ("1", medium)):
    s = videos[track]["avSerializer"]
    s["type"] = "flv"
    s["destinations"] = ["tcp://%s:%s" % (ip, port)]
    print("track %s: %sx%s -> %s" % (track, videos[track]["width"], videos[track]["height"], s["destinations"][0]))
json.dump(d, open(dst, "w"), indent=1)
PY
  ;;
apply|watch)
  # Uploads the file if it is missing or different, then restarts the video service.
  [ -s "$CONF" ] || { echo "Run ./g6.sh config first."; exit 1; }
  WANT=$(md5sum "$CONF" | cut -d' ' -f1)
  HAVE=$(cam 'md5sum /etc/ubnt_streamer.json 2>/dev/null || echo missing') || { echo "Camera not reachable"; [ "$1" = watch ] && exit 0; exit 1; }
  [ "$WANT" = "${HAVE%% *}" ] && { [ "$1" = watch ] || echo "Already active."; exit 0; }
  cam 'cat > /etc/ubnt_streamer.json' < "$CONF"
  cam 'pkill ubnt_streamer'
  echo "Settings applied, video service restarted."
  ;;
status)
  cam 'uptime; ls -l /etc/ubnt_streamer.json 2>&1; grep -o "tcp://[^\"]*" /etc/ubnt_streamer.json 2>/dev/null; logread | grep -i transporttcp | tail -5' || true
  ;;
revert)
  # Back to the factory video settings (stop the timer first, otherwise it applies them again).
  cam 'rm -f /etc/ubnt_streamer.json; pkill ubnt_streamer'; echo "Factory video settings active."
  ;;
remove-key)
  cam 'C=/etc/persistent/system.cfg; grep -q "^sshd.auth.key.1.comment=g6-camera$" $C || { echo "No g6-camera key found."; exit 1; }
       grep -v "^sshd\.auth\.key\.1\." $C > /tmp/s && cat /tmp/s > $C && rm -f /tmp/s && sync' && echo "Key removed. It stops working after the next camera reboot."
  ;;
*) sed -n '2,3s/^# //p' "$0"; exit 1 ;;
esac
