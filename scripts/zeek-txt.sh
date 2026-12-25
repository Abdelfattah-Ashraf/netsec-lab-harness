#!/bin/bash
# zeek-txt.sh <zeek-log-dir> <output-file>: one text file from the zeek logs
cd "$1" || exit 1
: > "$2"
for f in conn.log http.log ssh.log ftp.log smb.log smb_files.log irc.log dns.log files.log notice.log weird.log known_hosts.log known_services.log software.log stats.log capture_loss.log packet_filter.log; do
  [ -f "$f" ] && { echo "===== $f ====="; cat "$f"; echo; }
done >> "$2"
wc -l "$2"
