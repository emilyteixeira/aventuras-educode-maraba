#!/bin/bash
# Mac: puxa os backups cifrados da VPS, confere o mais recente e poda os antigos.
# Roda pelo launchd (~/Library/LaunchAgents/br.educodemaraba.aventuras-backup.plist), todo dia às 09h;
# se o Mac estava dormindo, roda ao acordar. Falha → notificação do macOS + linha no log.
set -euo pipefail

VPS="${VPS:?defina VPS (ex.: root@IP-DA-VPS) no LaunchAgent}"
DEST="${DEST:-$HOME/Backups/aventuras}"
KEY="${KEY:-$HOME/.config/aventuras-backup/age-key.txt}"
KEEP_DAYS="${KEEP_DAYS:-30}"
MAX_IDADE_H="${MAX_IDADE_H:-50}"   # cron da VPS roda a cada 24 h; acima disso, algo parou

falhar() {
  echo "$(date '+%F %T') ERRO $*"
  osascript -e "display notification \"$*\" with title \"Backup do Aventuras falhou\"" >/dev/null 2>&1 || true
  exit 1
}

# Apaga os arquivos cifrados (aventuras-*.dump.age e env-*.age) com mais de KEEP_DAYS dias.
# O dump e o env mais recentes ficam sempre, qualquer que seja KEEP_DAYS.
# A idade vem do mtime, que o rsync -a preserva da VPS. -mmin e não -mtime: o find do macOS
# e o GNU arredondam dias de forma diferente.
podar_antigos() {
  local dir="$1" ultimo_dump ultimo_env
  ultimo_dump="$(ls -t "$dir"/aventuras-*.dump.age 2>/dev/null | head -1 || true)"
  ultimo_env="$(ls -t "$dir"/env-*.age 2>/dev/null | head -1 || true)"
  find "$dir" -maxdepth 1 -type f \( -name 'aventuras-*.dump.age' -o -name 'env-*.age' \) \
    ! -name "$(basename "$ultimo_dump")" ! -name "$(basename "$ultimo_env")" \
    -mmin +"$((KEEP_DAYS * 24 * 60))" -delete || falhar "não consegui apagar backups antigos em $dir"
}

umask 077
mkdir -p "$DEST"

/usr/bin/rsync -a --exclude '*.part' -e "ssh -o BatchMode=yes -o ConnectTimeout=20" \
  "$VPS:/root/backups/aventuras/cifrado/" "$DEST/" || falhar "rsync não conseguiu baixar da VPS"

latest="$(ls -t "$DEST"/aventuras-*.dump.age 2>/dev/null | head -1 || true)"
[ -n "$latest" ] || falhar "nenhum dump em $DEST"

# Decifra só o começo: um dump do pg_dump -Fc começa com "PGDMP".
magic="$( (age -d -i "$KEY" "$latest" 2>/dev/null || true) | head -c 5)"
[ "$magic" = "PGDMP" ] || falhar "$(basename "$latest") não decifra como dump do Postgres"

idade_h=$(( ( $(date +%s) - $(stat -f %m "$latest") ) / 3600 ))
[ "$idade_h" -le "$MAX_IDADE_H" ] || falhar "último dump tem ${idade_h} h; o cron da VPS parou?"

podar_antigos "$DEST"

echo "$(date '+%F %T') ok $(basename "$latest") (${idade_h} h), $(ls "$DEST"/aventuras-*.dump.age | wc -l | tr -d ' ') dumps no Mac"
