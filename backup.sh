#!/usr/bin/env bash
# OWNER: Ruolo 7 - Security / DevSecOps. Backup notturno (affidabilita del sistema).
set -euo pipefail
STAMP=$(date +%F)
DEST="/opt/backups/$STAMP"
mkdir -p "$DEST"

tar czf "$DEST/data.tar.gz" ./data
cp docker-compose.yml "$DEST/"

find /opt/backups -maxdepth 1 -type d -mtime +7 -exec rm -rf {} +
