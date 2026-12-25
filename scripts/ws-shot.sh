#!/bin/bash
# ws-shot.sh <pcap> <display-filter> <title> <out.png>
PCAP=$1; FILT=$2; TITLE=$3; OUT=$4
export DISPLAY=:97
pkill -f 'wireshark -r' 2>/dev/null; pkill Xvfb 2>/dev/null; sleep 2
Xvfb :97 -screen 0 1500x950x24 > /tmp/xvfb-ws.log 2>&1 &
sleep 4
openbox > /tmp/ob.log 2>&1 &
sleep 2
wireshark -r "$PCAP" -Y "$FILT" -o "gui.window_title:$TITLE" > /tmp/wireshark.log 2>&1 &
WID=""
for i in $(seq 1 40); do
  sleep 3
  WID=$(xdotool search --name "$TITLE" 2>/dev/null | head -1)
  [ -n "$WID" ] && break
done
echo "window=$WID"
if [ -n "$WID" ]; then
  xdotool windowsize "$WID" 1500 950 2>/dev/null
  xdotool windowactivate "$WID" 2>/dev/null; sleep 4
  import -window "$WID" "$OUT"; echo "shot_rc=$?"
else
  import -window root "$OUT"; echo "root_shot_rc=$?"
fi
ls -l "$OUT" 2>/dev/null
tail -3 /tmp/wireshark.log
pkill -f 'wireshark -r' 2>/dev/null; pkill Xvfb 2>/dev/null
