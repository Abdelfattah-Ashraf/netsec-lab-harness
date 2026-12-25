#!/bin/bash
# Kali: lab interface gets 192.168.175.131/24, the NAT adapter stays on DHCP.
IFACE=$(ip -o link show | awk -F': ' '{print $2}' | grep -E '^eth[1-9]' | head -1)
if [ -z "$IFACE" ]; then IFACE=$(ip -o -4 addr show | awk '{print $2}' | grep -vE '^(lo|eth0|docker)' | head -1); fi
echo "lab_iface=$IFACE"
if [ "$IFACE" != "eth0" ]; then
  sudo ip link set "$IFACE" down 2>/dev/null
  sudo ip link set "$IFACE" name eth0 2>/dev/null && IFACE=eth0
  sudo ip link set "$IFACE" up 2>/dev/null
  echo "renamed lab_iface=$IFACE"
fi
nmcli con delete labnet >/dev/null 2>&1
nmcli con add type ethernet ifname "$IFACE" con-name labnet ipv4.method manual ipv4.addresses 192.168.175.131/24 ipv4.never-default yes
nmcli con up labnet
ip -brief addr
ip route
