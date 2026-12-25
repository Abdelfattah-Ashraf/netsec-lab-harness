#!/bin/bash
# engines.sh start|stop - thin wrapper so the workflow keeps one interface.
HERE=$(cd "$(dirname "$0")" && pwd)
S=$HERE/sensor-ids.sh
[ -f "$S" ] || S=/tmp/sensor-ids.sh
exec bash "$S" "$@"
