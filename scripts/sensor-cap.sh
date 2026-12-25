#!/bin/bash
# sensor capture control: sensor-cap.sh start <file> | stop
IF=$(ip -o link show | grep -oE "(ens33|enp0s8)" | head -1); [ -z "$IF" ] && IF=enp0s8
case "$1" in
  start)
    rm -f "$2"
    nohup tcpdump -i $IF -s 0 -U -w "$2" > /tmp/tcpdump.log 2>&1 &
    echo $! > /tmp/tcpdump.pid
    sleep 3; cat /tmp/tcpdump.log; ls -l "$2" ;;
  stop)
    [ -f /tmp/tcpdump.pid ] && kill -INT "$(cat /tmp/tcpdump.pid)" 2>/dev/null
    sleep 4; tail -3 /tmp/tcpdump.log; ls -l "$2" ;;
esac
