#!/usr/bin/env bash
CMD="${1:-show running-config}"
OUT="backup_$(date +%Y%m%d_%H%M)"
mkdir -p "$OUT"

while read -r name port; do
  [[ -z "$name" || "$name" == \#* ]] && continue
  echo "Backing up $name (port $port)..."
  {
    sleep 1; printf '\r\n'
    sleep 1; printf '\r\n'
    sleep 1; printf 'terminal length 0\r\n'
    sleep 2; printf '%s\r\n' "$CMD"
    sleep 6
  } | nc -q 2 -w 20 127.0.0.1 "$port" \
    | tr -cd '\11\12\40-\176' \
    | sed 's/ --More-- *//g' \
    | sed '/^[A-Za-z0-9-]*#$/d' \
    | cat -s > "$OUT/$name.txt"
done < routers.txt

echo "Done: $OUT"
