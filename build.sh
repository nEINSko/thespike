#!/bin/sh
# Baut dist/TheSpike-<version>.zip (Version aus Datei VERSION)
exec python3 "$(dirname "$0")/build.py" "$@"
