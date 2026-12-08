#!/usr/bin/env bash
# Teste local do protótipo do Canal Maestro.
# Reproduz o fluxo do DESENHO.md §8 (maestro -> v5apollo -> maestro),
# mais as verificações de autenticação. Nada aqui vai para produção e
# nenhum token é salvo em arquivo: o token é gerado na hora e morre com
# o teste. Uso:
#   bash deploy/teste-local.sh
# Saída: PASS/FAIL por etapa e um resumo no fim. Código de saída 0 só
# se todas as etapas passarem.

set -u
BASE="$(cd "$(dirname "$0")/.." && pwd)"
PORTA=18765
DB="/tmp/canal-teste.db"
INBOX_MAESTRO="/tmp/inbox-maestro.jsonl"
INBOX_V5="/tmp/inbox-v5apollo.jsonl"
CURSOR_MURAL_MAESTRO="/tmp/cursor-mural-maestro.txt"
CURSOR_MURAL_V5="/tmp/cursor-mural-v5apollo.txt"
PASS=0
FALHA=0

ok()   { echo "PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1"; FALHA=$((FALHA + 1)); }

# --- 0. O servidor não sobe sem CANAL_TOKEN ---
if CANAL_DB="$DB" python3 "$BASE/servidor/canal_server.py" 2>/dev/null; then
    fail "servidor subiu sem CANAL_TOKEN (deveria recusar)"
else
    ok "servidor recusa subir sem CANAL_TOKEN"
fi

# --- 1. Sobe o servidor com token gerado na hora ---
TOKEN="$(python3 -c 'import secrets; print(secrets.token_hex(16))')"
rm -f "$DB" "$DB-wal" "$DB-shm" "$INBOX_MAESTRO" "$INBOX_V5" \
    "$CURSOR_MURAL_MAESTRO" "$CURSOR_MURAL_V5"
CANAL_TOKEN="$TOKEN" CANAL_DB="$DB" CANAL_PORT="$PORTA" \
    python3 "$BASE/servidor/canal_server.py" > /tmp/canal-teste.log 2>&1 &
SRV_PID=$!
trap 'kill $SRV_PID 2>/dev/null; rm -f "$DB" "$DB-wal" "$DB-shm"' EXIT
sleep 1
if kill -0 $SRV_PID 2>/dev/null; then
    ok "servidor subiu na porta $PORTA"
else
    fail "servidor não subiu (ver /tmp/canal-teste.log)"; exit 1
fi

export CANAL_URL="http://127.0.0.1:$PORTA"
CLI="python3 $BASE/cliente/cliente_canal.py"

# --- 2. /saude sem autenticação ---
if curl -s -o /dev/null -w "%{http_code}" "$CANAL_URL/saude" | grep -q "^200$"; then
    ok "GET /saude responde 200 sem token"
else
    fail "GET /saude não respondeu 200"
fi

# --- 3. /mensagens sem token tem que dar 401 ---
CODIGO="$(curl -s -o /dev/null -w "%{http_code}" "$CANAL_URL/mensagens?para=maestro")"
if [ "$CODIGO" = "401" ]; then
    ok "GET /mensagens sem token responde 401"
else
    fail "GET /mensagens sem token respondeu $CODIGO (esperado 401)"
fi

# --- 4. Maestro pergunta à conta v5apollo ---
export CANAL_TOKEN="$TOKEN" CONTA_ID="maestro" CANAL_INBOX="$INBOX_MAESTRO"
if $CLI enviar --para v5apollo --assunto "status do site" \
    --corpo "Me passa o status do v5apollo.com agora: site no ar, api e router." \
    > /tmp/envio-maestro.json 2>/tmp/envio-maestro.err; then
    ok "maestro enviou a pergunta para v5apollo"
    ID_PERGUNTA="$(python3 -c 'import json; print(json.load(open("/tmp/envio-maestro.json"))["id"])')"
else
    fail "maestro não conseguiu enviar a pergunta"; cat /tmp/envio-maestro.err
    exit 1
fi

# --- 5. Conta v5apollo escuta e recebe ---
export CONTA_ID="v5apollo" CANAL_INBOX="$INBOX_V5"
if $CLI escutar --uma-vez > /tmp/escuta-v5.log 2>&1; then
    ok "v5apollo escutou o canal"
else
    fail "v5apollo não conseguiu escutar"; cat /tmp/escuta-v5.log
fi
if grep -q "status do site" "$INBOX_V5" 2>/dev/null; then
    ok "pergunta chegou na caixa de entrada da v5apollo"
else
    fail "pergunta não chegou na caixa de entrada da v5apollo"
fi

# --- 6. Conta v5apollo responde ---
if $CLI responder --para maestro --id "$ID_PERGUNTA" \
    --corpo "v5apollo.com 200, api.v5apollo.com online, router online. Tudo verde." \
    > /dev/null 2>/tmp/resposta-v5.err; then
    ok "v5apollo respondeu ao maestro"
else
    fail "v5apollo não conseguiu responder"; cat /tmp/resposta-v5.err
fi

# --- 7. Maestro escuta e recebe a resposta ---
export CONTA_ID="maestro" CANAL_INBOX="$INBOX_MAESTRO"
if $CLI escutar --uma-vez > /tmp/escuta-maestro.log 2>&1; then
    ok "maestro escutou o canal"
else
    fail "maestro não conseguiu escutar"; cat /tmp/escuta-maestro.log
fi
if grep -q "Tudo verde" "$INBOX_MAESTRO" 2>/dev/null; then
    ok "resposta chegou na caixa de entrada do maestro"
else
    fail "resposta não chegou na caixa de entrada do maestro"
fi

# --- 8. Presença: as duas contas se registram e aparecem ---
export CONTA_ID="maestro"
$CLI presenca > /dev/null 2>&1
export CONTA_ID="v5apollo"
$CLI presenca > /dev/null 2>&1
PRESENCA="$(CANAL_TOKEN="$TOKEN" curl -s "$CANAL_URL/presenca" \
    -H "Authorization: Bearer $TOKEN")"
if echo "$PRESENCA" | grep -q "maestro" && echo "$PRESENCA" | grep -q "v5apollo"; then
    ok "presença lista maestro e v5apollo online"
else
    fail "presença não lista as duas contas: $PRESENCA"
fi

# --- 9. /mural sem token tem que dar 401 ---
CODIGO="$(curl -s -o /dev/null -w "%{http_code}" "$CANAL_URL/mural?desde=0")"
if [ "$CODIGO" = "401" ]; then
    ok "GET /mural sem token responde 401"
else
    fail "GET /mural sem token respondeu $CODIGO (esperado 401)"
fi

# --- 10. /admin/mensagens sem token tem que dar 401 ---
CODIGO="$(curl -s -o /dev/null -w "%{http_code}" "$CANAL_URL/admin/mensagens")"
if [ "$CODIGO" = "401" ]; then
    ok "GET /admin/mensagens sem token responde 401"
else
    fail "GET /admin/mensagens sem token respondeu $CODIGO (esperado 401)"
fi

# --- 11. Maestro posta no mural ---
export CANAL_TOKEN="$TOKEN" CONTA_ID="maestro" CANAL_INBOX="$INBOX_MAESTRO" \
    CANAL_MURAL_CURSOR="$CURSOR_MURAL_MAESTRO"
if $CLI mural-postar --assunto "ajuda no pixdrop" \
    --corpo "Alguem pode ajudar a conta do pixdrop com o webhook de pagamento?" \
    > /tmp/mural-maestro.json 2>/tmp/mural-maestro.err; then
    ok "maestro postou no mural"
    ID_MURAL="$(python3 -c 'import json; print(json.load(open("/tmp/mural-maestro.json"))["id"])')"
else
    fail "maestro não conseguiu postar no mural"; cat /tmp/mural-maestro.err
    exit 1
fi

# --- 12. Conta v5apollo lê o mural e o post chega ---
export CONTA_ID="v5apollo" CANAL_INBOX="$INBOX_V5" \
    CANAL_MURAL_CURSOR="$CURSOR_MURAL_V5"
if $CLI mural-ler > /tmp/mural-v5.log 2>&1; then
    ok "v5apollo leu o mural"
else
    fail "v5apollo não conseguiu ler o mural"; cat /tmp/mural-v5.log
fi
if grep -q "ajuda no pixdrop" "$INBOX_V5" 2>/dev/null; then
    ok "post do mural chegou na caixa de entrada da v5apollo"
else
    fail "post do mural não chegou na caixa de entrada da v5apollo"
fi

# --- 13. Conta v5apollo responde no mural (resposta_a) ---
if $CLI mural-postar --assunto "re: ajuda no pixdrop" \
    --corpo "Posso ajudar: ja vi esse webhook, e o retorno do PIX que nao chegou." \
    --resposta-a "$ID_MURAL" > /dev/null 2>/tmp/mural-v5.err; then
    ok "v5apollo respondeu no mural"
else
    fail "v5apollo não conseguiu responder no mural"; cat /tmp/mural-v5.err
fi

# --- 14. Maestro lê o mural e vê a resposta com resposta_a ---
export CONTA_ID="maestro" CANAL_INBOX="$INBOX_MAESTRO" \
    CANAL_MURAL_CURSOR="$CURSOR_MURAL_MAESTRO"
if $CLI mural-ler > /tmp/mural-maestro.log 2>&1; then
    ok "maestro leu o mural"
else
    fail "maestro não conseguiu ler o mural"; cat /tmp/mural-maestro.log
fi
if grep -q "\"resposta_a\": \"$ID_MURAL\"" "$INBOX_MAESTRO" 2>/dev/null; then
    ok "resposta no mural carrega resposta_a do post do maestro"
else
    fail "resposta no mural não carrega resposta_a do post do maestro"
fi

# --- 15. Maestro lista tudo em /admin/mensagens ---
ADMIN="$(CANAL_TOKEN="$TOKEN" curl -s "$CANAL_URL/admin/mensagens?limite=100" \
    -H "Authorization: Bearer $TOKEN")"
if echo "$ADMIN" | grep -q "status do site" \
    && echo "$ADMIN" | grep -q "ajuda no pixdrop"; then
    ok "maestro lista diretas e mural em /admin/mensagens"
else
    fail "maestro não lista diretas e mural em /admin/mensagens: $ADMIN"
fi
ADMIN_MURAL="$(CANAL_TOKEN="$TOKEN" curl -s \
    "$CANAL_URL/admin/mensagens?visibilidade=mural&limite=100" \
    -H "Authorization: Bearer $TOKEN")"
if echo "$ADMIN_MURAL" | grep -q "ajuda no pixdrop" \
    && ! echo "$ADMIN_MURAL" | grep -q "status do site"; then
    ok "filtro visibilidade=mural só traz o mural"
else
    fail "filtro visibilidade=mural não filtrou: $ADMIN_MURAL"
fi

echo "----------------------------------------"
echo "Teste local: $PASS PASS, $FALHA FAIL"
[ "$FALHA" -eq 0 ]
