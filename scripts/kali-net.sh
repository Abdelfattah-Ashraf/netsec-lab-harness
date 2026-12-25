#!/bin/bash
# Kali: lab interface gets 192.168.175.131/24, the NAT adapter stays on DHCP.
IFACE=$(ip -o link show | awk -F': ' '{print $2}' | grep -E '^eth[1-9]' | head -1)
if [ -z "$IFACE" ]; then IFACE=$(ip -o -4 addr show | awk '{print $2}' | grep -vE '^(lo|eth0|docker)' | head -1); fi
echo "lab_iface=$IFACE"
nmcli con delete labnet >/dev/null 2>&1
nmcli con add type ethernet ifname "$IFACE" con-name labnet ipv4.method manual ipv4.addresses 192.168.175.131/24 ipv4.never-default yes
nmcli con up labnet
ip -brief addr
ip route
