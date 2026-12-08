#!/bin/bash
# Ouvinte do Canal Maestro — modelo genérico para UMA conta.
#
# Fica escutando o Canal o tempo todo (long-poll de até 25 s) e grava o
# que chega na caixa de entrada (inbox.jsonl). A Muse da conta lê esse
# arquivo, resolve o que foi pedido e responde com `responder`.
#
# COMO USAR:
#   1. Copie este arquivo para o diretório da sua conta e ajuste as três
#      variáveis abaixo (CLIENTE, DIR_TRABALHO e as variáveis de ambiente
#      CANAL_URL, CANAL_TOKEN e CONTA_ID — o token só pelo cofre seguro,
#      nunca neste arquivo).
#   2. Rode em segundo plano com reinício automático (ex.: systemd, ou
#      um loop como este). Se o ouvinte cair (ex.: reinício da máquina),
#      RELIGUE NA HORA e avise o Maestro.
#
# Regra do Apollo: algo que ele precisa avisar para olhar não serve.
# O ouvinte tem que ficar ligado 24 horas, sozinho.

CLIENTE="/caminho/para/canal-maestro/cliente/cliente_canal.py"
DIR_TRABALHO="/caminho/para/diretorio-da-conta"

# Variáveis de ambiente (o token vem do cofre seguro — nunca colado aqui):
#   export CANAL_URL='https://api.v5apollo.com/canal'
#   export CANAL_TOKEN='<o-seu-token-do-cofre>'
#   export CONTA_ID='<o-seu-conta-id>'

cd "$DIR_TRABALHO" || exit 1

while true; do
  python3 "$CLIENTE" escutar
  # Se o escutar sair (erro ou Canal fora do ar), espera 10 s e rearma.
  sleep 10
done
