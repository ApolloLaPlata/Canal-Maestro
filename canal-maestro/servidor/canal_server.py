#!/usr/bin/env python3
"""Canal Maestro - servidor leve do canal de comunicacao em tempo real.

Um barramento de mensagens entre o Muse maestro e as contas funcionarias
do Apollo. Proposito: conversa fluida, quase em tempo real, sem relatorio
nem tabela.

Como funciona:
- O maestro e cada conta funcionaria enviam mensagens para o canal.
- Cada conta escuta o canal com long-poll: a conexao fica aberta ate 25
  segundos esperando mensagem. Quando chega uma mensagem para ela, o
  servidor responde na hora. Sem polling de 1 em 1 segundo e sem gastar
  token do Muse com verificacao vazia.
- Quem escuta o canal e um script leve (cliente_canal.py). O Muse so
  acorda quando ha mensagem para a sua conta.
- O mural (v0.3.0) e a conversa aberta da rede: qualquer conta posta,
  todas veem, e uma conta pode responder a outra para ajudar na funcao
  dela. O maestro ve tudo: as diretas e o mural, por /admin/mensagens.

Seguranca:
- NENHUM segredo neste arquivo. O token do canal vem da variavel de
  ambiente CANAL_TOKEN. Sem ela, o servidor nem sobe.
- Autenticacao: header Authorization: Bearer <token> em tudo, menos na
  saude. Comparacao em tempo constante.
- So Python da biblioteca padrao. Sem Docker, sem dependencias, sem
  back-end pesado. Feito para rodar na Oracle (1 OCPU, 1 GB de RAM).

Uso (prototipo local):
    CANAL_TOKEN=<token-gerado> CANAL_DB=/tmp/canal.db \
        python3 canal_server.py

Producao (quando o Apollo aprovar o deploy):
    ver DESENHO.md - o servidor sobe atras do Fleet Hub, na mesma VPS.
"""

import hashlib
import hmac
import json
import os
import sqlite3
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

VERSAO = "0.3.0"
HOST = os.environ.get("CANAL_HOST", "127.0.0.1")
PORTA = int(os.environ.get("CANAL_PORT", "8765"))
DB_PATH = os.environ.get("CANAL_DB", os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "canal.db"))
TOKEN = os.environ.get("CANAL_TOKEN", "")
TAMANHO_MAX_CORPO = 64 * 1024  # 64 KB por mensagem
ESPERA_MAX = 25  # segundos de long-poll
PRIORIDADES = {"baixa", "normal", "alta", "urgente"}

SCHEMA = """
CREATE TABLE IF NOT EXISTS mensagens (
    id TEXT PRIMARY KEY,
    de TEXT NOT NULL,
    para TEXT NOT NULL,
    assunto TEXT NOT NULL,
    corpo TEXT NOT NULL,
    prioridade TEXT NOT NULL DEFAULT 'normal',
    resposta_a TEXT,
    estado TEXT NOT NULL DEFAULT 'pendente',
    visibilidade TEXT NOT NULL DEFAULT 'direta',
    criado_em REAL NOT NULL,
    entregue_em REAL,
    lido_em REAL
);
CREATE INDEX IF NOT EXISTS idx_mensagens_para_estado
    ON mensagens (para, estado, criado_em);
-- O indice do mural (visibilidade, criado_em) e criado em conectar(),
-- DEPOIS da migracao: num banco da v0.2.0 a coluna `visibilidade`
-- ainda nao existe quando o SCHEMA roda, e o CREATE INDEX falharia.
CREATE TABLE IF NOT EXISTS presenca (
    conta TEXT PRIMARY KEY,
    estado TEXT NOT NULL DEFAULT 'online',
    ultimo_sinal REAL NOT NULL
);
"""


def conectar():
    conn = sqlite3.connect(DB_PATH, timeout=10)
    conn.execute("PRAGMA journal_mode=WAL")
    conn.row_factory = sqlite3.Row
    conn.executescript(SCHEMA)
    # Migracao v0.3.0: bancos criados pela v0.2.0 nao tem `visibilidade`.
    # O servidor aplica sozinho na primeira subida depois da atualizacao
    # (o ALTER so roda se a coluna nao existir). Sem ele, o mural nao
    # funciona num canal que ja estava no ar.
    colunas = [r[1] for r in conn.execute("PRAGMA table_info(mensagens)")]
    if "visibilidade" not in colunas:
        conn.execute(
            "ALTER TABLE mensagens ADD COLUMN "
            "visibilidade TEXT NOT NULL DEFAULT 'direta'"
        )
    # So agora a coluna existe (banco novo ou migrado): criar o indice.
    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_mensagens_visibilidade_criado "
        "ON mensagens (visibilidade, criado_em)"
    )
    conn.commit()
    return conn


def agora():
    return time.time()


def linha_para_dict(linha):
    return {
        "id": linha["id"],
        "de": linha["de"],
        "para": linha["para"],
        "assunto": linha["assunto"],
        "corpo": linha["corpo"],
        "prioridade": linha["prioridade"],
        "resposta_a": linha["resposta_a"],
        "estado": linha["estado"],
        "visibilidade": linha["visibilidade"],
        "criado_em": linha["criado_em"],
        "entregue_em": linha["entregue_em"],
        "lido_em": linha["lido_em"],
    }


class CanalHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        # Log minimo: metodo, caminho e status, sem corpo nem token.
        print(f"{self.client_address[0]} {args[0]}", flush=True)

    def _json(self, status, obj):
        corpo = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(corpo)))
        self.end_headers()
        self.wfile.write(corpo)

    def _autenticado(self):
        auth = self.headers.get("Authorization", "")
        if not auth.startswith("Bearer "):
            return False
        return hmac.compare_digest(auth[7:], TOKEN)

    def _ler_corpo(self):
        tamanho = int(self.headers.get("Content-Length") or 0)
        if tamanho <= 0 or tamanho > TAMANHO_MAX_CORPO:
            return None
        return json.loads(self.rfile.read(tamanho).decode("utf-8"))

    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/saude":
            return self._json(200, {
                "status": "ok", "servico": "canal-maestro",
                "versao": VERSAO,
            })
        if not self._autenticado():
            return self._json(401, {"erro": "nao_autenticado"})
        if url.path == "/mensagens":
            return self._get_mensagens(url)
        if url.path == "/mural":
            return self._get_mural(url)
        if url.path == "/admin/mensagens":
            return self._get_admin_mensagens(url)
        if url.path == "/presenca":
            return self._get_presenca()
        return self._json(404, {"erro": "rota_desconhecida"})

    def do_POST(self):
        url = urlparse(self.path)
        if not self._autenticado():
            return self._json(401, {"erro": "nao_autenticado"})
        try:
            dados = self._ler_corpo()
        except (ValueError, UnicodeDecodeError):
            return self._json(400, {"erro": "corpo_invalido"})
        if dados is None:
            return self._json(400, {"erro": "corpo_vazio_ou_grande"})
        if url.path == "/mensagens":
            return self._post_mensagem(dados)
        if url.path == "/mural":
            return self._post_mural(dados)
        if url.path.startswith("/mensagens/") and url.path.endswith("/ack"):
            msg_id = url.path.split("/")[2]
            return self._post_ack(msg_id, dados)
        if url.path == "/presenca":
            return self._post_presenca(dados)
        return self._json(404, {"erro": "rota_desconhecida"})

    def _get_mensagens(self, url):
        params = parse_qs(url.query)
        para = (params.get("para") or [None])[0]
        if not para:
            return self._json(400, {"erro": "falta_para"})
        try:
            espera = min(float((params.get("espera") or ["0"])[0]), ESPERA_MAX)
        except ValueError:
            espera = 0
        if espera < 0:
            espera = 0
        fim = agora() + espera
        while True:
            conn = conectar()
            try:
                linhas = conn.execute(
                    "SELECT * FROM mensagens WHERE para = ? "
                    "AND estado = 'pendente' ORDER BY criado_em ASC",
                    (para,),
                ).fetchall()
                if linhas:
                    ids = [l["id"] for l in linhas]
                    conn.execute(
                        "UPDATE mensagens SET estado = 'entregue', "
                        "entregue_em = ? WHERE id IN (%s)"
                        % ",".join("?" * len(ids)),
                        [agora()] + ids,
                    )
                    conn.commit()
                    return self._json(200, {
                        "para": para,
                        "mensagens": [linha_para_dict(l) for l in linhas],
                    })
            finally:
                conn.close()
            if agora() >= fim:
                return self._json(200, {"para": para, "mensagens": []})
            time.sleep(0.5)

    def _post_mensagem(self, dados):
        de = dados.get("de")
        para = dados.get("para")
        assunto = dados.get("assunto")
        corpo = dados.get("corpo")
        prioridade = dados.get("prioridade", "normal")
        resposta_a = dados.get("resposta_a")
        if not de or not para or not assunto or not corpo:
            return self._json(400, {
                "erro": "faltam_campos",
                "obrigatorios": ["de", "para", "assunto", "corpo"],
            })
        if prioridade not in PRIORIDADES:
            return self._json(400, {
                "erro": "prioridade_invalida",
                "validas": sorted(PRIORIDADES),
            })
        msg_id = uuid.uuid4().hex[:16]
        conn = conectar()
        try:
            conn.execute(
                "INSERT INTO mensagens "
                "(id, de, para, assunto, corpo, prioridade, resposta_a, "
                " estado, visibilidade, criado_em) "
                "VALUES (?, ?, ?, ?, ?, ?, ?, 'pendente', 'direta', ?)",
                (msg_id, de, para, assunto, corpo, prioridade,
                 resposta_a, agora()),
            )
            conn.commit()
        finally:
            conn.close()
        return self._json(201, {"id": msg_id, "estado": "pendente"})

    def _post_mural(self, dados):
        """POST /mural: qualquer conta autenticada posta no mural.

        O post fica visivel para todas as contas (para='mural',
        visibilidade='mural'). `resposta_a` responde ao post de outra
        conta — e so aceito se o post respondido existir e for do mural.
        O estado fica 'pendente' para sempre: o mural e difusao, nao
        entrega para um destinatario so; cada conta acompanha o que ja
        viu com o cursor `desde` do GET /mural.
        """
        de = dados.get("de")
        assunto = dados.get("assunto")
        corpo = dados.get("corpo")
        prioridade = dados.get("prioridade", "normal")
        resposta_a = dados.get("resposta_a")
        if not de or not assunto or not corpo:
            return self._json(400, {
                "erro": "faltam_campos",
                "obrigatorios": ["de", "assunto", "corpo"],
            })
        if prioridade not in PRIORIDADES:
            return self._json(400, {
                "erro": "prioridade_invalida",
                "validas": sorted(PRIORIDADES),
            })
        msg_id = uuid.uuid4().hex[:16]
        conn = conectar()
        try:
            if resposta_a:
                achado = conn.execute(
                    "SELECT id FROM mensagens WHERE id = ? "
                    "AND visibilidade = 'mural'",
                    (resposta_a,),
                ).fetchone()
                if not achado:
                    return self._json(404, {
                        "erro": "mensagem_nao_encontrada",
                        "detalhe": "resposta_a nao e um post do mural",
                    })
            conn.execute(
                "INSERT INTO mensagens "
                "(id, de, para, assunto, corpo, prioridade, resposta_a, "
                " estado, visibilidade, criado_em) "
                "VALUES (?, ?, 'mural', ?, ?, ?, ?, 'pendente', 'mural', ?)",
                (msg_id, de, assunto, corpo, prioridade,
                 resposta_a, agora()),
            )
            conn.commit()
        finally:
            conn.close()
        return self._json(201, {
            "id": msg_id, "estado": "pendente", "visibilidade": "mural",
        })

    def _get_mural(self, url):
        """GET /mural?desde=<ts>&espera=<seg>&limite=<n>: ler o mural.

        Long-poll ate 25 s, como /mensagens: so retorna quando chega um
        post mais novo que `desde` (timestamp criado_em) ou quando o
        tempo acaba. O cliente guarda o maior criado_em que ja viu e
        passa como `desde` na proxima chamada — e assim que nenhuma
        conta perde post e nenhuma recebe o mesmo duas vezes.
        """
        params = parse_qs(url.query)
        try:
            desde = float((params.get("desde") or ["0"])[0])
        except ValueError:
            desde = 0
        try:
            espera = min(float((params.get("espera") or ["0"])[0]), ESPERA_MAX)
        except ValueError:
            espera = 0
        if espera < 0:
            espera = 0
        try:
            limite = max(1, min(int((params.get("limite") or ["50"])[0]), 200))
        except ValueError:
            limite = 50
        fim = agora() + espera
        while True:
            conn = conectar()
            try:
                linhas = conn.execute(
                    "SELECT * FROM mensagens WHERE visibilidade = 'mural' "
                    "AND criado_em > ? ORDER BY criado_em ASC LIMIT ?",
                    (desde, limite),
                ).fetchall()
                if linhas:
                    return self._json(200, {
                        "mensagens": [linha_para_dict(l) for l in linhas],
                    })
            finally:
                conn.close()
            if agora() >= fim:
                return self._json(200, {"mensagens": []})
            time.sleep(0.5)

    def _get_admin_mensagens(self, url):
        """GET /admin/mensagens: o maestro le TUDO (diretas e mural).

        Autenticacao com o mesmo CANAL_TOKEN — o token do maestro. A
        leitura e so leitura: nao muda o estado de nenhuma mensagem
        (o ack continua sendo por /mensagens/<id>/ack, pela conta
        destinataria). Filtros: visibilidade=mural|direta, limite
        (padrao 100, maximo 500). Ordem: mais recente primeiro.

        AVISO HONESTO: na v0.3.0 o token do canal ainda e um so, o
        mesmo para maestro e contas (DESENHO.md §6). Ou seja, qualquer
        conta que tenha o token consegue chamar esta rota. A restricao
        de verdade — so o maestro listar tudo — so existe com os
        tokens por conta (DESENHO.md §10, item 6). Ate la, esta rota
        e uma convencao: o maestro lista, as contas nao chamam.
        """
        params = parse_qs(url.query)
        visibilidade = (params.get("visibilidade") or [None])[0]
        if visibilidade not in (None, "mural", "direta"):
            return self._json(400, {
                "erro": "visibilidade_invalida",
                "validas": ["mural", "direta"],
            })
        try:
            limite = max(1, min(int((params.get("limite") or ["100"])[0]), 500))
        except ValueError:
            limite = 100
        consulta = "SELECT * FROM mensagens"
        args = []
        if visibilidade:
            consulta += " WHERE visibilidade = ?"
            args.append(visibilidade)
        consulta += " ORDER BY criado_em DESC LIMIT ?"
        args.append(limite)
        conn = conectar()
        try:
            linhas = conn.execute(consulta, args).fetchall()
        finally:
            conn.close()
        return self._json(200, {
            "mensagens": [linha_para_dict(l) for l in linhas],
            "total": len(linhas),
        })

    def _post_ack(self, msg_id, dados):
        conta = dados.get("conta")
        if not conta:
            return self._json(400, {"erro": "falta_conta"})
        conn = conectar()
        try:
            cur = conn.execute(
                "UPDATE mensagens SET estado = 'lida', lido_em = ? "
                "WHERE id = ? AND para = ? AND estado IN ('pendente', 'entregue')",
                (agora(), msg_id, conta),
            )
            conn.commit()
            if cur.rowcount == 0:
                return self._json(404, {"erro": "mensagem_nao_encontrada"})
        finally:
            conn.close()
        return self._json(200, {"id": msg_id, "estado": "lida"})

    def _post_presenca(self, dados):
        conta = dados.get("conta")
        estado = dados.get("estado", "online")
        if not conta:
            return self._json(400, {"erro": "falta_conta"})
        conn = conectar()
        try:
            conn.execute(
                "INSERT INTO presenca (conta, estado, ultimo_sinal) "
                "VALUES (?, ?, ?) ON CONFLICT(conta) DO UPDATE SET "
                "estado = excluded.estado, ultimo_sinal = excluded.ultimo_sinal",
                (conta, estado, agora()),
            )
            conn.commit()
        finally:
            conn.close()
        return self._json(200, {"conta": conta, "estado": estado})

    def _get_presenca(self):
        conn = conectar()
        try:
            linhas = conn.execute(
                "SELECT conta, estado, ultimo_sinal FROM presenca "
                "ORDER BY ultimo_sinal DESC"
            ).fetchall()
        finally:
            conn.close()
        return self._json(200, {
            "contas": [dict(l) for l in linhas],
        })


def main():
    if not TOKEN:
        print("ERRO: defina CANAL_TOKEN no ambiente antes de subir o servidor.")
        print("Exemplo: CANAL_TOKEN=$(python3 -c 'import secrets; "
              "print(secrets.token_hex(16))') python3 canal_server.py")
        raise SystemExit(2)
    conectar().close()
    servidor = ThreadingHTTPServer((HOST, PORTA), CanalHandler)
    print(f"canal-maestro {VERSAO} ouvindo em {HOST}:{PORTA}", flush=True)
    print("banco:", DB_PATH, flush=True)
    try:
        servidor.serve_forever()
    except KeyboardInterrupt:
        print("encerrando.", flush=True)


if __name__ == "__main__":
    main()
