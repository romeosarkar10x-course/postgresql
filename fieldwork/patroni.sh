#!/bin/sh
set -eu
for package in /packages/*.deb; do dpkg-deb -x "$package" /runtime; done
export LD_LIBRARY_PATH=/runtime/usr/lib/x86_64-linux-gnu
export PYTHONHOME=/runtime/usr PYTHONPATH=/runtime/usr/lib/python3/dist-packages
export PYTHONDONTWRITEBYTECODE=1 GOMAXPROCS=2
exec /runtime/usr/bin/python3.13 -u /lab.py "$@"
