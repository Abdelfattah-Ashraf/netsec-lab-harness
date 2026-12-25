#!/bin/bash
# Metasploitable 2: eth1 on the lab segment at 192.168.175.135/24
if ! grep -q "auto eth1" /etc/network/interfaces; then
cat >> /etc/network/interfaces <<'IF'
auto eth1
iface eth1 inet static
    address 192.168.175.135
    netmask 255.255.255.0
IF
fi
ifup eth1 2>/dev/null || /sbin/ifup eth1
ip -brief addr 2>/dev/null || ifconfig -a
