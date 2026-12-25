#!/bin/bash
# sensor-ids.sh - install, configure and self-test Snort 2.9, Suricata 7 and Zeek on the sensor.
# Usage: sensor-ids.sh setup | selftest PCAP | start DIR | stop DIR | status
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
export DEBIAN_FRONTEND=noninteractive

iface() {
  for i in $(ls /sys/class/net); do
    case "$i" in lo) continue;; esac
    if ip -o -4 addr show dev "$i" 2>/dev/null | grep -q '192\.168\.175\.133'; then echo "$i"; return; fi
  done
  for i in ens33 enp0s8 eth1 eth0; do [ -e "/sys/class/net/$i" ] && { echo "$i"; return; }; done
  echo eth0
}

write_confs() {
  mkdir -p /etc/snort/rules /etc/suricata/rules /var/log/snort /var/log/suricata
  cat > /etc/snort/snort.conf <<'CONF'
# Minimal Snort 2.9 configuration for the CNE417 lab segment.
var HOME_NET 192.168.175.0/24
var EXTERNAL_NET any
var RULE_PATH /etc/snort/rules

config daq: pcap
config daq_mode: passive
config checksum_mode: none
config detection: search-method ac-split
config event_queue: max_queue 8 log 3

include $RULE_PATH/cne417-local.rules
include $RULE_PATH/cne417-scan.rules
CONF
  chmod 644 /etc/snort/snort.conf

  cat > /etc/suricata/suricata.yaml <<'YAML'
%YAML 1.1
---
default-log-dir: /var/log/suricata
vars:
  address-groups:
    HOME_NET: "[192.168.175.0/24]"
    EXTERNAL_NET: "!$HOME_NET"
  port-groups:
    HTTP_PORTS: "80"
    SHELLCODE_PORTS: "!80"
default-rule-path: /etc/suricata/rules
rule-files:
  - cne417.rules
outputs:
  - fast:
      enabled: yes
      filename: fast.log
  - eve-log:
      enabled: yes
      filetype: regular
      filename: eve.json
      types:
        - alert
        - http
        - dns
        - tls
        - files
        - ftp
        - smtp
        - ssh
        - flow
YAML
  chmod 644 /etc/suricata/suricata.yaml
}

setup() {
  echo "### interface: $(iface)"
  apt-get update -qq 2>&1 | tail -2
  for p in snort suricata tshark; do
    apt-get install -y --reinstall "$p" > /tmp/apt-$p.log 2>&1; echo "install $p rc=$?"
  done
  echo "### zeek"
  for rel in xUbuntu_24.04 xUbuntu_22.04; do
    curl -fsSL "https://download.opensuse.org/repositories/security:/zeek/$rel/Release.key" 2>/dev/null \
      | gpg --dearmor > /usr/share/keyrings/zeek.gpg 2>/dev/null
    echo "deb [signed-by=/usr/share/keyrings/zeek.gpg] http://download.opensuse.org/repositories/security:/zeek/$rel/ /" \
      > /etc/apt/sources.list.d/zeek.list
    apt-get update -qq 2>/dev/null
    if apt-get install -y zeek-core zeekctl > /tmp/zeek.log 2>&1; then echo "zeek-core installed from $rel"; break; fi
    apt-get -f install -y > /tmp/zeek-fix.log 2>&1; apt-get install -y zeek-core zeekctl > /tmp/zeek2.log 2>&1 && { echo "zeek-core installed from $rel after fix-broken"; break; }
    echo "zeek from $rel failed: $(tail -2 /tmp/zeek.log | tr '\n' ' ')"
  done
  ls -l /opt/zeek/bin/zeek 2>/dev/null || echo "ZEEK MISSING"

  write_confs
  echo "### versions"
  snort -V 2>&1 | grep -i version | head -1
  suricata -V 2>&1 | head -1
  /opt/zeek/bin/zeek --version 2>&1 | head -1
  echo "### snort validate"
  snort -T -c /etc/snort/snort.conf 2>&1 | grep -E 'successfully validated|ERROR|Fatal' | tail -3
  echo "### suricata validate"
  suricata -T -c /etc/suricata/suricata.yaml -S /etc/suricata/rules/cne417.rules 2>&1 | tail -2
}

selftest() {
  PCAP=${1:-}
  D=/tmp/selftest; rm -rf "$D"; mkdir -p "$D"
  IF=$(iface)
  # Generate the test capture on the lab segment itself, so the real HOME_NET and the real rules apply.
  ip link set dev "$IF" promisc on 2>/dev/null
  timeout 12 tcpdump -i "$IF" -w "$D/st.pcap" icmp > "$D/tcpdump.out" 2>&1 &
  sleep 2
  ping -c 3 -W 1 192.168.175.135 > "$D/ping.out" 2>&1
  sleep 3; wait 2>/dev/null
  WIDE=0
  if [ ! -s "$D/st.pcap" ] || ! grep -q ' 0% packet loss' "$D/ping.out"; then
    echo "live capture unusable, falling back to the stored pcap with HOME_NET any"
    [ -n "$PCAP" ] && [ -s "$PCAP" ] && cp "$PCAP" "$D/st.pcap" && WIDE=1
  fi
  CONF=/etc/snort/snort.conf; SURCONF=/etc/suricata/suricata.yaml
  if [ "$WIDE" = 1 ]; then
    sed 's|^var HOME_NET.*|var HOME_NET any|' /etc/snort/snort.conf > "$D/snort-test.conf"; CONF="$D/snort-test.conf"
    sed 's|HOME_NET: "[^"]*"|HOME_NET: "any"|; s|EXTERNAL_NET: "!\$HOME_NET"|EXTERNAL_NET: "any"|' \
        /etc/suricata/suricata.yaml > "$D/suricata-test.yaml"; SURCONF="$D/suricata-test.yaml"
  fi
  echo "--- capture: $(ls -l "$D/st.pcap" 2>/dev/null | awk '{print $5}') bytes, ping: $(tail -1 "$D/ping.out")"
  snort -A fast -q -k none -c "$CONF" -r "$D/st.pcap" -l "$D" > "$D/snort.out" 2>&1
  echo "snort rc=$?"; head -6 "$D/snort.out"
  suricata -r "$D/st.pcap" -c "$SURCONF" -S /etc/suricata/rules/cne417.rules -l "$D" -k none > "$D/suricata.out" 2>&1
  echo "suricata rc=$?"; head -4 "$D/suricata.out"
  ( cd "$D" && /opt/zeek/bin/zeek -C -r st.pcap local > zeek.out 2>&1 )
  echo "zeek rc=$?"; head -3 "$D/zeek.out" 2>/dev/null
  SN=$(wc -l < "$D/alert" 2>/dev/null | tr -d ' '); SN=${SN:-0}
  SU=$(wc -l < "$D/fast.log" 2>/dev/null | tr -d ' '); SU=${SU:-0}
  ZK=$(wc -l < "$D/conn.log" 2>/dev/null | tr -d ' '); ZK=${ZK:-0}
  echo "selftest lines: snort=$SN suricata=$SU zeek_conn=$ZK"
  echo "SELFTEST snort=$([ "${SN:-0}" -gt 0 ] && echo PASS || echo FAIL) suricata=$([ "${SU:-0}" -gt 0 ] && echo PASS || echo FAIL) zeek=$([ "${ZK:-0}" -gt 0 ] && echo PASS || echo FAIL)"
  [ "${SN:-0}" -gt 0 ] && [ "${SU:-0}" -gt 0 ] && [ "${ZK:-0}" -gt 0 ]
}

start() {
  D=${1:-/tmp/ids}
  IF=$(iface)
  ip link set dev "$IF" promisc on
  rm -rf "$D"; mkdir -p "$D"; chmod 777 "$D"
  nohup snort -A fast -q -k none -c /etc/snort/snort.conf -i "$IF" -l "$D" > "$D/snort-console.log" 2>&1 &
  echo $! > "$D/snort.pid"
  nohup suricata -i "$IF" -k none -c /etc/suricata/suricata.yaml -S /etc/suricata/rules/cne417.rules -l "$D" > "$D/suricata-console.log" 2>&1 &
  echo $! > "$D/suricata.pid"
  ( cd "$D" && nohup /opt/zeek/bin/zeek -C -i "$IF" local > "$D/zeek-console.log" 2>&1 & echo $! > "$D/zeek.pid" )
  sleep 20
  echo "--- interface $IF"; ip -o link show dev "$IF" | grep -o PROMISC || echo NO_PROMISC
  echo "--- snort"; tail -2 "$D/snort-console.log"
  echo "--- suricata"; tail -2 "$D/suricata-console.log"
  echo "--- zeek"; tail -2 "$D/zeek-console.log"
  ps -eo pid,cmd | grep -E 'snort|suricata|zeek' | grep -v grep
}

stop() {
  D=${1:-/tmp/ids}
  for p in snort suricata zeek; do [ -f "$D/$p.pid" ] && kill -INT "$(cat "$D/$p.pid")" 2>/dev/null; done
  sleep 8; pkill -INT snort 2>/dev/null; pkill -INT suricata 2>/dev/null; pkill -INT zeek 2>/dev/null; sleep 4
  echo "--- files in $D"; ls -l "$D" | head -30
  echo "--- snort alerts: $(grep -c . "$D/alert" 2>/dev/null || echo 0) lines"
  head -12 "$D/alert" 2>/dev/null
  echo "--- suricata fast.log: $(grep -c . "$D/fast.log" 2>/dev/null || echo 0) lines"
  head -12 "$D/fast.log" 2>/dev/null
  echo "--- zeek logs"; ls "$D"/*.log 2>/dev/null | head -20
}

p3conf() {
  # Part 3 is a capture from an unfamiliar network, so the offline pass runs with HOME_NET any.
  sed 's|^var HOME_NET.*|var HOME_NET any|' /etc/snort/snort.conf > /etc/snort/snort-p3.conf
  sed 's|HOME_NET: "[^"]*"|HOME_NET: "any"|; s|EXTERNAL_NET: "!\$HOME_NET"|EXTERNAL_NET: "any"|' \
      /etc/suricata/suricata.yaml > /etc/suricata/suricata-p3.yaml
  chmod 644 /etc/snort/snort-p3.conf /etc/suricata/suricata-p3.yaml
  echo "P3CONF ready"; grep -n 'HOME_NET' /etc/snort/snort-p3.conf /etc/suricata/suricata-p3.yaml | head -4
}

promisc() {
  IF=$(iface)
  ip link set dev "$IF" promisc on
  echo "interface $IF"
  ip -o -4 addr show dev "$IF"
  ip -o link show dev "$IF" | grep -o PROMISC || echo NO_PROMISC
}

case "${1:-}" in
  setup) setup ;;
  configs) write_confs; echo "### snort validate"; snort -T -c /etc/snort/snort.conf 2>&1 | grep -E 'successfully validated|ERROR|Fatal' | tail -2; echo "### suricata validate"; suricata -T -c /etc/suricata/suricata.yaml -S /etc/suricata/rules/cne417.rules 2>&1 | tail -2 ;;
  selftest) shift; selftest "${1:-/tmp/st.pcap}" ;;
  start) shift; start "${1:-/tmp/ids}" ;;
  stop) shift; stop "${1:-/tmp/ids}" ;;
  promisc) promisc ;;
  p3conf) p3conf ;;
  status) IF=$(iface); echo "iface=$IF"; ps -eo pid,cmd | grep -E 'snort|suricata|zeek' | grep -v grep ;;
  *) echo "usage: $0 setup|selftest PCAP|start DIR|stop DIR|status" ;;
esac
