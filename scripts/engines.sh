#!/bin/bash
# start|stop the three engines on the sensor as root, interface enp0s8
IF=$(ip -o link show | grep -oE "(ens33|enp0s8)" | head -1); [ -z "$IF" ] && IF=enp0s8
case "$1" in
start)
  ip link set dev $IF promisc on
  rm -rf /tmp/ids; mkdir -p /tmp/ids; chmod 777 /tmp/ids
  rm -f /var/log/suricata/fast.log /var/log/suricata/eve.json
  nohup snort -A fast -q -c /etc/snort/snort.conf -i $IF -l /tmp/ids > /tmp/ids/snort-console.log 2>&1 &
  echo $! > /tmp/ids/snort.pid
  nohup suricata -i $IF -S /etc/suricata/rules/cne417.rules -c /etc/suricata/suricata.yaml -l /var/log/suricata > /tmp/ids/suricata-console.log 2>&1 &
  echo $! > /tmp/ids/suricata.pid
  cd /tmp/ids && nohup /opt/zeek/bin/zeek -i $IF /opt/zeek/share/zeek/site/local.zeek > /tmp/ids/zeek-console.log 2>&1 &
  echo $! > /tmp/ids/zeek.pid
  sleep 22
  echo "--- snort"; tail -3 /tmp/ids/snort-console.log
  echo "--- suricata"; tail -3 /tmp/ids/suricata-console.log
  echo "--- zeek"; tail -3 /tmp/ids/zeek-console.log
  echo "--- interface"; ip -o link show dev $IF | grep -o PROMISC || echo NO_PROMISC
  ps -eo pid,cmd | grep -E 'snort|suricata|zeek' | grep -v grep ;;
stop)
  for p in snort suricata zeek; do [ -f /tmp/ids/$p.pid ] && kill -INT "$(cat /tmp/ids/$p.pid)" 2>/dev/null; done
  sleep 8; pkill -INT snort; pkill -INT suricata; pkill -INT zeek; sleep 4
  echo "--- snort alerts"; wc -l /tmp/ids/alert 2>/dev/null; head -30 /tmp/ids/alert 2>/dev/null
  echo "--- suricata fast.log"; wc -l /var/log/suricata/fast.log 2>/dev/null; head -30 /var/log/suricata/fast.log 2>/dev/null
  echo "--- zeek logs"; ls /tmp/ids ;;
esac
