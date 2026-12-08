#!/usr/bin/env bash
# Registra as contas funcionárias no Canal Maestro (presença online).
# Só leitura de lista + chamadas POST /presenca. Não cria conta Muse,
# não envia mensagem, não guarda segredo: o token vem da variável de
# ambiente CANAL_TOKEN, nunca deste arquivo.
#
# Uso (na Oracle, depois do canal no ar):
#   CANAL_TOKEN='<token-do-canal>' \
#     CANAL_URL='https://api.v5apollo.com/canal' \
#     bash registrar-contas.sh [caminho-da-lista]
#
# A lista padrão é deploy/contas.txt (um CONTA_ID por linha; linhas
# com # são ignoradas). No fim, mostra quem está online no canal.
# Código de saída 0 só se todas as contas foram registradas.

set -euo pipefail

CANAL_URL="${CANAL_URL:-https://api.v5apollo.com/canal}"
LISTA="${1:-$(dirname "$0")/contas.txt}"

if [ -z "${CANAL_TOKEN:-}" ]; then
    echo "ERRO: defina CANAL_TOKEN no ambiente." >&2
    echo "Exemplo: CANAL_TOKEN='<token-do-canal>' bash registrar-contas.sh" >&2
    exit 2
fi
if [ ! -f "$LISTA" ]; then
    echo "ERRO: lista de contas não encontrada: $LISTA" >&2
    exit 2
fi

CANAL_URL="${CANAL_URL%/}"
OK=0
FALHA=0
FALHARAM=""

while IFS= read -r CONTA || [ -n "$CONTA" ]; do
    # Ignora linhas em branco e comentários.
    case "$CONTA" in
        ""|\#*) continue ;;
    esac
    CODIGO="$(curl -s -o /dev/null -w "%{http_code}" \
        -X POST "$CANAL_URL/presenca" \
        -H "Authorization: Bearer $CANAL_TOKEN" \
        -H "Content-Type: application/json" \
        --data "{\"conta\": \"$CONTA\", \"estado\": \"online\"}")"
    if [ "$CODIGO" = "200" ]; then
        echo "OK: $CONTA"
        OK=$((OK + 1))
    else
        echo "FAIL: $CONTA (HTTP $CODIGO)"
        FALHA=$((FALHA + 1))
        FALHARAM="$FALHARAM $CONTA"
    fi
done < "$LISTA"

echo "----------------------------------------"
echo "Registradas: $OK OK, $FALHA FAIL"
if [ "$FALHA" -gt 0 ]; then
    echo "Falharam:$FALHARAM" >&2
    exit 1
fi

echo "Presença no canal agora:"
curl -s "$CANAL_URL/presenca" -H "Authorization: Bearer $CANAL_TOKEN"
echo
