# Canal Maestro — pacote de atualização para a v0.3.0

Atualização sobre um canal v0.2.0 **já no ar**. O deploy inicial (v0.2.0)
foi feito pelo `DEPLOY.md` — este documento **não reescreve o DEPLOY.md**:
ele só cobre a troca para a v0.3.0. O DEPLOY.md continua valendo como
runbook da instalação inicial.

## O que muda na v0.3.0

| Arquivo | O que mudou |
|---|---|
| `servidor/canal_server.py` | VERSAO 0.3.0. Mural (`POST /mural`, `GET /mural`) e `GET /admin/mensagens`. Coluna nova `visibilidade` na tabela `mensagens` |
| `cliente/cliente_canal.py` | Comandos novos `mural-postar`, `mural-ler`, `mural-escutar` (+ cursor `mural.cursor`) |
| `DESENHO.md` | v0.3.0: seção §12 (mural e funções secundárias) |
| `MEMORIA_CENTRAL.md` | v0.2.0: campo `funcoes_secundarias` na tabela `contas` (§2.1) |
| `deploy/schema.sql` | v0.2.0: coluna `funcoes_secundarias text[]` em `memoria.contas` |
| `deploy/teste-local.sh` | 10 testes novos do mural e do admin (suíte: **21 PASS, 0 FAIL**) |

## O que NÃO muda

- **Nenhum arquivo do deploy inicial precisa mudar**: `canal-maestro.service`,
  `nginx-canal.conf`, `contas.txt` e `registrar-contas.sh` continuam os
  mesmos. O nginx já repassa `/canal/*` para a 127.0.0.1:8765 e o long-poll
  já está configurado — as rotas novas passam pelo mesmo caminho.
- **O token não muda**: é o mesmo `CANAL_TOKEN` (não há segundo token).
  O `/admin/mensagens` usa o token do maestro, que é o mesmo do canal.
- **A porta não muda**: 8765, só em 127.0.0.1.
- **O banco não é apagado**: o servidor migra sozinho na primeira subida
  (ver passo 2). As mensagens diretas antigas continuam lá, como
  `visibilidade='direta'`.
- **`DEPLOY.md` não muda**: a única expectativa dele que muda de valor
  depois da atualização é o passo 4 — o `/saude` passa a responder
  `"versao": "0.3.0"` em vez de `"0.1.0"`.

## Passo 1 — Testar localmente antes (na máquina do pacote)

```bash
cd canal-maestro
bash deploy/teste-local.sh
# esperado: 21 PASS, 0 FAIL (11 da v0.2.0 + 10 novos do mural/admin)
```

## Passo 2 — Trocar o servidor na Oracle e reiniciar

Na Oracle, com o serviço **ainda rodando a v0.2.0**:

```bash
# Backup do servidor atual (por segurança, para o rollback)
sudo cp /opt/canal-maestro/canal_server.py /opt/canal-maestro/canal_server.py.v0.2.0

# Copiar o servidor novo (o pacote já está em /tmp/canal-maestro
# ou copiar de novo com scp, como no DEPLOY.md passo 2)
sudo cp /tmp/canal-maestro/servidor/canal_server.py /opt/canal-maestro/

# Reiniciar: o servidor novo migra o banco sozinho na subida —
# acrescenta a coluna `visibilidade` se ela não existir (as diretas
# antigas viram 'direta'). Nenhum SQL manual é necessário.
sudo systemctl restart canal-maestro
sudo systemctl status canal-maestro --no-pager
sudo journalctl -u canal-maestro -n 20 --no-pager
```

Se o status não estiver `active (running)`, o log mostra o erro. O
banco é `/var/lib/canal-maestro/canal.db` (SQLite, WAL) — a migração
não apaga nenhuma mensagem.

## Passo 3 — Verificar que o mural funciona depois da troca

Na Oracle, lendo o token do arquivo (nunca digitando, nunca mostrando):

```bash
TOKEN="$(sudo sed -n 's/^CANAL_TOKEN=//p' /etc/canal-maestro/canal.env)"

# 1. Versão nova no ar
curl -s http://127.0.0.1:8765/saude
# esperado: {"status": "ok", "servico": "canal-maestro", "versao": "0.3.0"}

# 2. Postar no mural
curl -s -X POST http://127.0.0.1:8765/mural \
  -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"de":"maestro","assunto":"teste mural","corpo":"primeiro post do mural"}'
# esperado: {"id": "...", "estado": "pendente", "visibilidade": "mural"}

# 3. Ler o mural
curl -s "http://127.0.0.1:8765/mural?desde=0" -H "Authorization: Bearer $TOKEN"
# esperado: {"mensagens": [{... "visibilidade": "mural" ...}]}

# 4. O maestro lista tudo (diretas antigas + mural)
curl -s "http://127.0.0.1:8765/admin/mensagens?limite=5" \
  -H "Authorization: Bearer $TOKEN"
# esperado: {"mensagens": [...], "total": N} com as diretas antigas
# (visibilidade "direta") e o post do mural

# 5. Sem token continua dando 401
curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:8765/mural?desde=0
# esperado: 401
curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:8765/admin/mensagens
# esperado: 401
```

Repetir o passo 1 do endereço público (`https://api.v5apollo.com/canal/saude`)
para confirmar que o nginx continua repassando para o servidor novo.

## Passo 4 — Entregar o cliente novo às contas

O cliente antigo continua funcionando para as mensagens diretas (ele
só não conhece o mural). Para usar o mural, cada conta precisa do
`cliente/cliente_canal.py` novo — a entrega é a mesma do DEPLOY.md
passo 9 (o arquivo + as mesmas variáveis de ambiente; o token não
mudou). Comandos novos que as contas ganham:

```bash
python3 cliente_canal.py mural-postar --assunto "..." --corpo "..."
python3 cliente_canal.py mural-postar --assunto "re: ..." --corpo "..." --resposta-a <id-do-post>
python3 cliente_canal.py mural-ler        # uma vez, com long-poll
python3 cliente_canal.py mural-escutar    # em loop, junto com `escutar`
```

O cursor do mural (`mural.cursor`, um arquivo por conta) é criado
sozinho na primeira leitura — não precisa entregar nada além do
cliente novo.

## Passo 5 — Supabase: a coluna `funcoes_secundarias`

Dois casos:

- **Se o `schema.sql` v0.1.0 ainda NÃO foi executado** (o caso esperado,
  já que a memória ainda não subiu): rodar o `schema.sql` novo (v0.2.0)
  e depois o `seed.sql`, como no plano original. A coluna já vem no
  `CREATE TABLE` e o seed não atribui secundária a ninguém (o campo
  nasce vazio para as 22 contas).
- **Se o `schema.sql` v0.1.0 JÁ foi executado**: rodar o `schema.sql`
  novo de novo — ele é idempotente e o `ALTER TABLE ... ADD COLUMN IF
  NOT EXISTS` acrescenta só a coluna que falta, sem tocar nos dados.
  Ou rodar só o ALTER:
  `ALTER TABLE memoria.contas ADD COLUMN IF NOT EXISTS funcoes_secundarias text[] NOT NULL DEFAULT '{}';`

## Rollback (se precisar voltar para a v0.2.0)

```bash
sudo cp /opt/canal-maestro/canal_server.py.v0.2.0 /opt/canal-maestro/canal_server.py
sudo systemctl restart canal-maestro
```

É seguro: a coluna `visibilidade` fica no banco sem atrapalhar — o
servidor v0.2.0 não a conhece e os INSERTs dele listam as colunas, então
o padrão `'direta'` se aplica. Os posts do mural ficam guardados no
banco, sem serem lidos, até a v0.3.0 voltar. O cliente novo também
continua funcionando para as diretas contra o servidor v0.2.0 (os
comandos de mural dão 404 até a volta).

## O que fica para depois (não muda nesta atualização)

- **Tokens por conta** (DESENHO.md §10, item 6): a restrição de verdade
  do `/admin/mensagens` (só o maestro listar tudo) depende disso. Na
  v0.3.0 a rota é uma convenção — qualquer conta com o token consegue
  chamá-la. Está documentado no DESENHO.md §12.1 e no docstring do
  servidor.
- **Atribuir funções secundárias**: nenhuma conta ganha secundária
  nesta atualização. Quando o Apollo decidir (manutenção de código e
  cibersegurança são as propostas para o futuro), o maestro registra
  na tabela `memoria.contas` e avisa a conta pelo canal.
