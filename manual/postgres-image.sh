#!/bin/sh
# Shared Linux amd64 pins for the catalog inventory and app smoke checks.
case "${1:?release}" in
    17.12) digest=97fb53376be3e4fb1a8a61421daa69dcc3bf2fa39bda3259f5245f9a455af1a9 ;;
    18.7) digest=64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328 ;;
    *) exit 1 ;;
esac
echo "postgres@sha256:$digest"
