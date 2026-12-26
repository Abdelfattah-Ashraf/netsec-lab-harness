#!/bin/bash
# Keep NetworkManager off the lab interface and re-apply the address if it drops.
mkdir -p /etc/NetworkManager/conf.d
printf '[keyfile]\nunmanaged-devices=interface-name:eth1\n' > /etc/NetworkManager/conf.d/99-lab.conf
service network-manager restart 2>/dev/null
pkill -f 'ms3-watch-loop' 2>/dev/null
nohup bash -c 'while true; do ip addr show eth1 | grep -q 192.168.175.135 || (ifdown eth1 2>/dev/null; ifup eth1 2>/dev/null); sleep 20; done' >/dev/null 2>&1 &
echo watchdog_started
ip -brief addr show eth1 2>/dev/null || ifconfig eth1
