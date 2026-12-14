#!/bin/bash
# Copy to repo root before use: cp scripts/autobackup.sample.sh autobackup.sh

set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"

dir="$(dirname "$(realpath "$0")")"

echo "Directory is ${dir}"

cd "$dir"

echo "Starting n8n backup..."

fuelrod-backup n8n-backup --no-interactive && \

echo "Starting PostgreSQL backup..."
fuelrod-backup backup --db-type postgres --no-interactive && \

echo "Starting MariaDB backup..."
fuelrod-backup backup --db-type mariadb --no-interactive

# Sync backups to Google Drive via rclone
# Uncomment to include in the chain:
# fuelrod-backup gdrive-sync

echo "All backups completed successfully."