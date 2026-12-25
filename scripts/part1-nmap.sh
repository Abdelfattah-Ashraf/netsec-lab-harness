#!/bin/bash
# Kali: capture on the lab interface while nmap runs with -sV and -O
T=192.168.175.135
mkdir -p /home/kali/cne417/pcaps
sudo chown -R kali:kali /home/kali/cne417
IFACE=$(ip -o route get $T | sed -n 's/.* dev \([^ ]*\).*/\1/p')
echo "lab_interface=$IFACE"
echo "capture_start_utc=$(date -u +%FT%TZ)"
sudo pkill -INT tcpdump 2>/dev/null; sleep 2
sudo rm -f /home/kali/cne417/pcaps/part1-nmap.pcap
sudo nohup tcpdump -i "$IFACE" -s 0 -U -w /home/kali/cne417/pcaps/part1-nmap.pcap > /tmp/tcpdump-nmap.log 2>&1 &
sleep 4
sudo nmap -sS -sV -O -T4 -Pn -p- $T -oN /home/kali/cne417/pcaps/part1-nmap-scan.txt -oX /home/kali/cne417/pcaps/part1-nmap-scan.xml 2>&1 | tee /tmp/part1-nmap.txt
echo "scan_end_utc=$(date -u +%FT%TZ)"
sleep 4
sudo pkill -INT tcpdump 2>/dev/null; sleep 5
sudo chown kali:kali /home/kali/cne417/pcaps/part1-nmap.pcap
ls -l /home/kali/cne417/pcaps/part1-nmap.pcap
capinfos /home/kali/cne417/pcaps/part1-nmap.pcap 2>/dev/null | head -12
echo "--- tcpdump"
tail -4 /tmp/tcpdump-nmap.log
