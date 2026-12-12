#!/usr/bin/env bash
# Deploy automático do HapMap (VPS srv2235132). Roda a cada minuto pelo cron (/etc/cron.d/hapmap-autodeploy).
# Compara o último commit da main do GitHub com o último publicado e, se mudou, aciona o webhook de deploy
# do app hapmap-frontend no Dokploy. A chave do webhook é lida do banco do Dokploy aqui mesmo e não sai do servidor.
set -u
REPO="https://github.com/medneeds/hapvidinha"
APP="hapmap-frontend"
STATE_DIR="/var/lib/hapmap-autodeploy"
LOG="/var/log/hapmap-autodeploy.log"
mkdir -p "$STATE_DIR"
exec 9>"$STATE_DIR/lock"; flock -n 9 || exit 0

log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

HEAD=$(git ls-remote "$REPO" refs/heads/main 2>/dev/null | cut -c1-40)
[ -n "$HEAD" ] || { log "erro: não consegui ler a main do GitHub"; exit 0; }
LAST=$(cat "$STATE_DIR/last" 2>/dev/null || true)
[ "$HEAD" = "$LAST" ] && exit 0

P=$(docker ps -q -f name=dokploy-postgres | head -1)
[ -n "$P" ] || { log "erro: banco do Dokploy fora do ar"; exit 0; }
q() { docker exec "$P" psql -U dokploy -d dokploy -At -c "$1"; }
STATUS=$(q "select d.status from deployment d join application a on a.\"applicationId\"=d.\"applicationId\" where a.\"appName\" like '${APP}%' order by d.\"createdAt\" desc limit 1")
[ "$STATUS" = "running" ] && { log "deploy em andamento; tento de novo no próximo minuto"; exit 0; }
TOKEN=$(q "select \"refreshToken\" from application where \"appName\" like '${APP}%'")
[ -n "$TOKEN" ] || { log "erro: app ${APP} não encontrado no Dokploy"; exit 0; }

BODY=$(printf '{"ref":"refs/heads/main","head_commit":{"id":"%s","message":"deploy automatico"}}' "$HEAD")
RESP=$(curl -s -m 30 -X POST -H 'Content-Type: application/json' -H 'X-GitHub-Event: push' -d "$BODY" "https://dokploy.hapmap.com.br/api/deploy/${TOKEN}")
if echo "$RESP" | grep -q "deployed successfully"; then
  echo "$HEAD" > "$STATE_DIR/last"; log "deploy disparado para ${HEAD:0:8}"
else
  log "erro ao disparar deploy de ${HEAD:0:8}: ${RESP:0:200}"
fi
