#!/bin/bash
# Shared certificate script (canonical script lives in std-webserver-nginx)
exec /root/scripts/rsl/std-webserver-nginx/scripts/ssl-letsencrypt-certificate.sh "$@"
