#!/usr/bin/env python3
"""Cliente leve do Canal Maestro.

E o script que fica escutando o canal por uma conta funcionaria (ou pelo
maestro). Ele e leve de proposito: faz long-poll no servidor e so acorda
o Muse quando chega uma mensagem para a sua conta. Nao fica gastando
token com verificacao vazia.

Configuracao - so por variavel de ambiente, nunca neste arquivo:
    CANAL_URL    URL base do canal (ex.: https://api.v5apollo.com/canal)
    CANAL_TOKEN  token do canal (o mesmo do servidor)
    CONTA_ID     id desta conta (ex.: v5apollo, descarga-news, pixdrop)

Uso:
    # Escutar sem parar (o modo normal da conta funcionaria)
    python3 cliente_canal.py escutar

    # Buscar uma vez so e sair (util para testar)
    python3 cliente_canal.py escutar --uma-vez

    # Enviar uma mensagem
    python3 cliente_canal.py enviar --para descarga-news \\
        --assunto "ordem do dia" --corpo "Produzir 3 videos hoje."

    # Responder a uma mensagem (mantem o fio da conversa)
    python3 cliente_canal.py responder --para maestro --id <id> \\
        --corpo "Feito. 3 videos no ar."

    # Postar no mural (todas as contas veem)
    python3 cliente_canal.py mural-postar --assunto "ajuda no pixdrop" \\
        --corpo "Alguem pode ajudar a conta do pixdrop com o webhook?"

    # Responder a um post do mural (ajudar outra conta)
    python3 cliente_canal.py mural-postar --assunto "re: ajuda no pixdrop" \\
        --corpo "Posso ajudar." --resposta-a <id-do-post>

    # Ler o mural (uma vez, com long-poll; o cursor do que ja viu fica
    # em CANAL_MURAL_CURSOR, padrao ./mural.cursor)
    python3 cliente_canal.py mural-ler

    # Escutar o mural sem parar (o modo normal, junto com `escutar`)
    python3 cliente_canal.py mural-escutar

    # Dizer que estou online
    python3 cliente_canal.py presenca

    # Ver se o canal esta no ar
    python3 cliente_canal.py saude

Quando chega mensagem, ela vai para a tela e para o arquivo de caixa de
entrada (CANAL_INBOX, padrao ./inbox.jsonl), uma linha JSON por mensagem.
O mesmo vale para o mural: os posts vao para a mesma caixa de entrada,
com "visibilidade": "mural" — o Muse da conta le esse arquivo, resolve
o que foi pedido e responde com o comando `responder` (direta) ou
`mural-postar --resposta-a` (mural).
"""

import argparse
import json
import os
import sys
import time
import urllib.parse
import urllib.request
import urllib.error

CANAL_URL = os.environ.get("CANAL_URL", "http://127.0.0.1:8765")
CANAL_TOKEN = os.environ.get("CANAL_TOKEN", "")
CONTA_ID = os.environ.get("CONTA_ID", "")
INBOX = os.environ.get("CANAL_INBOX", "./inbox.jsonl")
# Cursor do mural: o maior criado_em ja visto por esta conta. Um arquivo
# por conta (cada conta roda o cliente no seu diretorio); sem ele, o
# cliente leria o mural inteiro desde o comeco a cada vez.
CURSOR_MURAL = os.environ.get("CANAL_MURAL_CURSOR", "./mural.cursor")


def _req(metodo, caminho, dados=None, espera=None, params=None):
    url = CANAL_URL.rstrip("/") + caminho
    query = dict(params or {})
    if espera is not None:
        query["para"] = CONTA_ID
        query["espera"] = espera
    if query:
        url += "?" + urllib.parse.urlencode(query)
    corpo = None
    # Cloudflare na frente de api.v5apollo.com bloqueia o User-Agent padrão do
    # urllib (Python-urllib/3.12) com HTTP 403 (error code: 1010). (Correção
    # aplicada pelo Antigravity no deploy; espelhada aqui no cliente do maestro.)
    headers = {"Content-Type": "application/json; charset=utf-8",
               "User-Agent": "CanalMaestro-Cliente/0.3.0"}
    if CANAL_TOKEN:
        headers["Authorization"] = f"Bearer {CANAL_TOKEN}"
    if dados is not None:
        corpo = json.dumps(dados, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(url, data=corpo, headers=headers,
                                 method=metodo)
    timeout = (espera or 0) + 10
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        detalhe = e.read().decode("utf-8", "replace")
        print(f"erro HTTP {e.code}: {detalhe}", file=sys.stderr)
        return e.code, None
    except Exception as e:
        print(f"erro de rede: {e}", file=sys.stderr)
        return 0, None


def cmd_saude():
    status, dados = _req("GET", "/saude")
    if dados:
        print(json.dumps(dados, ensure_ascii=False))
    return 0 if status == 200 else 1


def cmd_presenca():
    status, dados = _req("POST", "/presenca",
                         {"conta": CONTA_ID, "estado": "online"})
    if dados:
        print(json.dumps(dados, ensure_ascii=False))
    return 0 if status == 200 else 1


def cmd_enviar(para, assunto, corpo, prioridade="normal", resposta_a=None):
    dados = {"de": CONTA_ID, "para": para, "assunto": assunto,
             "corpo": corpo, "prioridade": prioridade}
    if resposta_a:
        dados["resposta_a"] = resposta_a
    status, resp = _req("POST", "/mensagens", dados)
    if resp:
        print(json.dumps(resp, ensure_ascii=False))
    return 0 if status == 201 else 1


def cmd_ack(msg_id):
    status, resp = _req("POST", f"/mensagens/{msg_id}/ack",
                        {"conta": CONTA_ID})
    return 0 if status == 200 else 1


def _entregar(mensagens):
    """Grava as mensagens na caixa de entrada e mostra na tela."""
    for msg in mensagens:
        linha = json.dumps(msg, ensure_ascii=False)
        print(linha, flush=True)
        with open(INBOX, "a", encoding="utf-8") as f:
            f.write(linha + "\n")
    return len(mensagens)


def cmd_escutar(uma_vez=False):
    """Long-poll em loop. So retorna mensagem quando ha algo para a conta."""
    while True:
        status, dados = _req("GET", "/mensagens", espera=25)
        if status == 0:
            # Canal fora do ar: espera e tenta de novo (backoff simples).
            print("canal fora do ar, tentando de novo em 10s...",
                  file=sys.stderr, flush=True)
            time.sleep(10)
            continue
        if dados and dados.get("mensagens"):
            total = _entregar(dados["mensagens"])
            for msg in dados["mensagens"]:
                cmd_ack(msg["id"])
            print(f"{total} mensagem(ns) entregue(s) para {CONTA_ID}.",
                  file=sys.stderr, flush=True)
        if uma_vez:
            return 0


def cmd_mural_postar(assunto, corpo, prioridade="normal", resposta_a=None):
    """Posta no mural (todas as contas veem) ou responde a um post."""
    dados = {"de": CONTA_ID, "assunto": assunto,
             "corpo": corpo, "prioridade": prioridade}
    if resposta_a:
        dados["resposta_a"] = resposta_a
    status, resp = _req("POST", "/mural", dados)
    if resp:
        print(json.dumps(resp, ensure_ascii=False))
    return 0 if status == 201 else 1


def _ler_cursor_mural():
    try:
        with open(CURSOR_MURAL, encoding="utf-8") as f:
            return float(f.read().strip() or 0)
    except (OSError, ValueError):
        return 0.0


def _salvar_cursor_mural(valor):
    try:
        with open(CURSOR_MURAL, "w", encoding="utf-8") as f:
            f.write(str(valor))
    except OSError as e:
        print(f"aviso: nao consegui salvar o cursor do mural: {e}",
              file=sys.stderr)


def cmd_mural_ler(uma_vez=False, desde=None, espera=25):
    """Le o mural: posts mais novos que o cursor, com long-poll.

    Sem --desde, usa o cursor salvo (o maior criado_em ja visto). Cada
    lote entregue atualiza o cursor, entao a conta nao perde post e nao
    recebe o mesmo duas vezes. Em loop, e o `mural-escutar`.
    """
    if desde is None:
        desde = _ler_cursor_mural()
    while True:
        # `limite=200`: o servidor devolve por padrao as 50 mensagens MAIS
        # ANTIGAS (ORDER BY criado_em ASC, LIMIT 50); sem limite alto, um
        # post novo alem dos 50 primeiros nunca aparece na leitura.
        status, dados = _req("GET", "/mural", espera=espera,
                             params={"desde": desde, "limite": 200})
        if status == 0:
            print("canal fora do ar, tentando de novo em 10s...",
                  file=sys.stderr, flush=True)
            time.sleep(10)
            continue
        if dados and dados.get("mensagens"):
            total = _entregar(dados["mensagens"])
            desde = max(m["criado_em"] for m in dados["mensagens"])
            _salvar_cursor_mural(desde)
            print(f"{total} post(s) do mural entregue(s) para {CONTA_ID}.",
                  file=sys.stderr, flush=True)
        if uma_vez:
            return 0


def main():
    parser = argparse.ArgumentParser(description="Cliente leve do Canal Maestro")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("saude")
    sub.add_parser("presenca")

    p_env = sub.add_parser("enviar")
    p_env.add_argument("--para", required=True)
    p_env.add_argument("--assunto", required=True)
    p_env.add_argument("--corpo", required=True)
    p_env.add_argument("--prioridade", default="normal",
                       choices=["baixa", "normal", "alta", "urgente"])

    p_resp = sub.add_parser("responder")
    p_resp.add_argument("--para", required=True)
    p_resp.add_argument("--id", required=True, help="id da mensagem respondida")
    p_resp.add_argument("--corpo", required=True)

    p_esc = sub.add_parser("escutar")
    p_esc.add_argument("--uma-vez", action="store_true")

    p_mural_post = sub.add_parser("mural-postar")
    p_mural_post.add_argument("--assunto", required=True)
    p_mural_post.add_argument("--corpo", required=True)
    p_mural_post.add_argument("--prioridade", default="normal",
                              choices=["baixa", "normal", "alta", "urgente"])
    p_mural_post.add_argument("--resposta-a", default=None,
                              help="id do post do mural respondido")

    p_mural_ler = sub.add_parser("mural-ler")
    p_mural_ler.add_argument("--desde", type=float, default=None,
                             help="timestamp criado_em; sem ele, usa o cursor salvo")
    p_mural_ler.add_argument("--espera", type=float, default=25)

    p_mural_esc = sub.add_parser("mural-escutar")
    p_mural_esc.add_argument("--uma-vez", action="store_true")

    args = parser.parse_args()

    if not CANAL_TOKEN and args.cmd != "saude":
        print("ERRO: defina CANAL_TOKEN no ambiente.", file=sys.stderr)
        return 2
    if not CONTA_ID and args.cmd not in ("saude",):
        print("ERRO: defina CONTA_ID no ambiente.", file=sys.stderr)
        return 2

    if args.cmd == "saude":
        return cmd_saude()
    if args.cmd == "presenca":
        return cmd_presenca()
    if args.cmd == "enviar":
        return cmd_enviar(args.para, args.assunto, args.corpo,
                          args.prioridade)
    if args.cmd == "responder":
        return cmd_enviar(args.para, "resposta", args.corpo,
                          resposta_a=args.id)
    if args.cmd == "escutar":
        return cmd_escutar(uma_vez=args.uma_vez)
    if args.cmd == "mural-postar":
        return cmd_mural_postar(args.assunto, args.corpo,
                                args.prioridade, args.resposta_a)
    if args.cmd == "mural-ler":
        return cmd_mural_ler(uma_vez=True, desde=args.desde,
                             espera=args.espera)
    if args.cmd == "mural-escutar":
        return cmd_mural_ler(uma_vez=args.uma_vez)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
