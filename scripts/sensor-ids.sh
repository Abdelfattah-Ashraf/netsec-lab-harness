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
    if apt-get install -y zeek > /tmp/zeek.log 2>&1; then echo "zeek installed from $rel"; break; fi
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
  PCAP=${1:-/tmp/st.pcap}
  D=/tmp/selftest; rm -rf "$D"; mkdir -p "$D"
  [ -s "$PCAP" ] || { echo "SELFTEST no pcap at $PCAP"; return 1; }
  cp "$PCAP" "$D/st.pcap"
  snort -A fast -q -c /etc/snort/snort.conf -r "$D/st.pcap" -l "$D" > "$D/snort.out" 2>&1
  suricata -r "$D/st.pcap" -c /etc/suricata/suricata.yaml -S /etc/suricata/rules/cne417.rules -l "$D" > "$D/suricata.out" 2>&1
  ( cd "$D" && /opt/zeek/bin/zeek -r st.pcap local > zeek.out 2>&1 )
  SN=$(grep -c . "$D/alert" 2>/dev/null || echo 0)
  SU=$(grep -c . "$D/fast.log" 2>/dev/null || echo 0)
  ZK=$(grep -c . "$D/conn.log" 2>/dev/null || echo 0)
  echo "selftest lines: snort=$SN suricata=$SU zeek_conn=$ZK"
  echo "SELFTEST snort=$([ "$SN" -gt 0 ] && echo PASS || echo FAIL) suricata=$([ "$SU" -gt 0 ] && echo PASS || echo FAIL) zeek=$([ "$ZK" -gt 0 ] && echo PASS || echo FAIL)"
  [ "$SN" -gt 0 ] && [ "$SU" -gt 0 ] && [ "$ZK" -gt 0 ]
}

start() {
  D=${1:-/tmp/ids}
  IF=$(iface)
  ip link set dev "$IF" promisc on
  rm -rf "$D"; mkdir -p "$D"; chmod 777 "$D"
  nohup snort -A fast -q -c /etc/snort/snort.conf -i "$IF" -l "$D" > "$D/snort-console.log" 2>&1 &
  echo $! > "$D/snort.pid"
  nohup suricata -i "$IF" -c /etc/suricata/suricata.yaml -S /etc/suricata/rules/cne417.rules -l "$D" > "$D/suricata-console.log" 2>&1 &
  echo $! > "$D/suricata.pid"
  ( cd "$D" && nohup /opt/zeek/bin/zeek -i "$IF" local > "$D/zeek-console.log" 2>&1 & echo $! > "$D/zeek.pid" )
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
  status) IF=$(iface); echo "iface=$IF"; ps -eo pid,cmd | grep -E 'snort|suricata|zeek' | grep -v grep ;;
  *) echo "usage: $0 setup|selftest PCAP|start DIR|stop DIR|status" ;;
esac
