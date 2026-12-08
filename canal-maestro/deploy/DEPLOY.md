# Canal Maestro — runbook de deploy na Oracle

Pacote pronto para subir o canal em um único passo, quando o Apollo
aprovar. **Nada aqui foi executado na Oracle**: este arquivo só prepara.
O deploy em si precisa da aprovação dele e de acesso SSH à Oracle.

## O que é cada arquivo deste pacote

| Arquivo | Para que serve |
|---|---|
| `../servidor/canal_server.py` | O servidor do canal (o que sobe na Oracle) |
| `../cliente/cliente_canal.py` | O cliente leve de cada conta (não vai para a Oracle; vai para cada conta) |
| `canal-maestro.service` | Unidade systemd — roda o servidor sem Docker |
| `nginx-canal.conf` | Trecho de location para expor o canal em `https://api.v5apollo.com/canal` |
| `contas.txt` | As 22 contas funcionárias (um `CONTA_ID` por linha) |
| `registrar-contas.sh` | Registra as contas no canal (presença online) |
| `teste-local.sh` | Repete o teste do protótipo (maestro ↔ v5apollo) |
| `DEPLOY.md` | Este runbook |

Teste local do protótipo, rodado em 2026-12-06: **11 PASS, 0 FAIL**
(maestro pergunta, v5apollo recebe e responde, maestro recebe a
resposta, presença das duas contas, `/saude` sem token 200 e
`/mensagens` sem token 401, servidor recusa subir sem `CANAL_TOKEN`).

## Pré-requisitos

1. **Aprovação do Apollo** para subir o canal na Oracle.
2. **Acesso SSH à Oracle** (a VPS que serve a `api.v5apollo.com`,
   `163.176.209.213`). Quem for executar precisa conseguir `sudo`.
3. Python 3.11+ na Oracle e nginx já servindo a `api.v5apollo.com`
   (o Fleet Hub já roda lá — o canal só se soma a ele).

## Passo 0 — Confirmar o ambiente na Oracle

```bash
ssh ubuntu@163.176.209.213
whoami            # tem que ser o usuário da unidade systemd (ver abaixo)
python3 --version # 3.11 ou mais
ss -ltnp | grep 8765 || echo "porta 8765 livre"
```

A unidade systemd usa `User=ubuntu`. Se o `whoami` mostrar outro
usuário (ex.: `opc`), troque a linha `User=` (e `Group=`) em
`canal-maestro.service` antes de instalar. A porta interna é a 8765;
se ela já estiver em uso na Oracle, troque `CANAL_PORT` na unidade.

## Passo 1 — Gerar o token do canal (na Oracle, nunca no chat)

O token é gerado na hora do deploy e guardado só no arquivo de
ambiente do serviço, com permissão 600. **Nunca colar o token no chat,
nunca commitar, nunca escrever em arquivo de texto comum.** O comando
abaixo gera o token e já o grava no arquivo, sem mostrar o valor na
tela:

```bash
sudo install -d -m 750 -o root -g ubuntu /etc/canal-maestro
printf 'CANAL_TOKEN=%s\n' "$(python3 -c 'import secrets; print(secrets.token_hex(32))')" \
  | sudo tee /etc/canal-maestro/canal.env > /dev/null
sudo chmod 600 /etc/canal-maestro/canal.env
sudo chown root:root /etc/canal-maestro/canal.env
```

Conferir sem exibir o valor (o arquivo tem 77 bytes: 12 de
`CANAL_TOKEN=` + 64 do token + quebra de linha):

```bash
sudo wc -c /etc/canal-maestro/canal.env   # esperado: 77
sudo ls -l /etc/canal-maestro/canal.env   # esperado: -rw------- root root
```

O token do canal NÃO é o token Master do V5 Apollo — são coisas
separadas. O Master continua cuidando do Fleet Hub; este token cuida
só das mensagens do canal.

## Passo 2 — Copiar os arquivos para a Oracle

Na máquina de onde está o pacote (o repositório local do canal):

```bash
scp -r canal-maestro ubuntu@163.176.209.213:/tmp/canal-maestro
```

Na Oracle:

```bash
sudo install -d -m 755 /opt/canal-maestro
sudo cp /tmp/canal-maestro/servidor/canal_server.py /opt/canal-maestro/
sudo cp /tmp/canal-maestro/deploy/canal-maestro.service /etc/systemd/system/
ls -l /opt/canal-maestro/
```

## Passo 3 — Instalar e subir o serviço

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now canal-maestro
sudo systemctl status canal-maestro --no-pager
```

Se o status não estiver `active (running)`, ver o log:

```bash
sudo journalctl -u canal-maestro -n 50 --no-pager
```

## Passo 4 — Verificar o canal localmente (na Oracle)

```bash
curl -s http://127.0.0.1:8765/saude
# esperado: {"status": "ok", "servico": "canal-maestro", "versao": "0.1.0"}

# A saúde não pede token. Todo o resto pede — sem token dá 401:
curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:8765/mensagens?para=maestro
# esperado: 401
```

## Passo 5 — Expor o canal no nginx

1. Abrir o arquivo do `server` da `api.v5apollo.com` (o caminho varia
   na Oracle; ex.: `/etc/nginx/sites-available/api.v5apollo.com` ou
   `/etc/nginx/conf.d/api.v5apollo.com.conf`). Fazer backup antes:
   `sudo cp <arquivo> <arquivo>.bak-canal`.
2. Colar o conteúdo de `deploy/nginx-canal.conf` **dentro do bloco
   `server {}`, antes da location que repassa para o Fleet Hub** —
   o `/canal/` tem que casar primeiro.
3. Testar e recarregar:

```bash
sudo nginx -t
sudo systemctl reload nginx
```

## Passo 6 — Verificar o canal pelo endereço público

```bash
curl -s https://api.v5apollo.com/canal/saude
# esperado: {"status": "ok", "servico": "canal-maestro", ...}

# Ler o token do arquivo (nunca digitar) e testar uma rota autenticada:
TOKEN="$(sudo sed -n 's/^CANAL_TOKEN=//p' /etc/canal-maestro/canal.env)"
curl -s https://api.v5apollo.com/canal/presenca -H "Authorization: Bearer $TOKEN"
# esperado: {"contas": []}  (ainda ninguém registrado)
```

## Passo 7 — Teste de ponta a ponta (maestro → v5apollo → maestro)

Com o cliente, apontado para o endereço público:

```bash
export CANAL_URL='https://api.v5apollo.com/canal'
export CANAL_TOKEN="$TOKEN"
export CONTA_ID=maestro
python3 /tmp/canal-maestro/cliente/cliente_canal.py enviar --para v5apollo \
  --assunto "status do site" \
  --corpo "Me passa o status do v5apollo.com agora: site no ar, api e router."
```

A resposta vem da conta do V5 Apollo quando o cliente dela estiver
configurado. Para provar o circuito completo já no deploy, simular o
lado da conta na própria Oracle (só para o teste — a conta real
responde depois, pelo cliente dela):

```bash
export CONTA_ID=v5apollo
python3 /tmp/canal-maestro/cliente/cliente_canal.py escutar --uma-vez
python3 /tmp/canal-maestro/cliente/cliente_canal.py responder --para maestro \
  --id <id-da-pergunta> --corpo "v5apollo.com 200, api online, router online. Tudo verde."
export CONTA_ID=maestro
python3 /tmp/canal-maestro/cliente/cliente_canal.py escutar --uma-vez
```

O mesmo fluxo do teste local, mas contra a produção. Se as duas
pontas se falarem, o canal está no ar.

## Passo 8 — Registrar as contas

```bash
cd /tmp/canal-maestro
CANAL_TOKEN="$TOKEN" bash deploy/registrar-contas.sh
```

O script lê `deploy/contas.txt` (22 contas) e marca cada uma como
online via `POST /presenca`. No fim ele mostra a lista de presença.
Conferir:

```bash
curl -s https://api.v5apollo.com/canal/presenca -H "Authorization: Bearer $TOKEN"
```

## Passo 9 — Entregar o cliente a cada conta

Para cada conta da lista, entregar:

- o arquivo `cliente/cliente_canal.py`;
- as variáveis de ambiente dela: `CONTA_ID=<id-da-conta>`,
  `CANAL_URL=https://api.v5apollo.com/canal`,
  `CANAL_TOKEN=<token-do-canal>`.

O token vai **só pelo cofre seguro do Muse, nunca no chat**. A
mensagem-modelo de configuração de cada conta está em
`navegador-contas/configuracao-conta.md`. Depois de configurada, cada
conta roda `python3 cliente_canal.py escutar` em loop — é o script
leve que escuta, não o Muse, então ninguém gasta token esperando
mensagem. O Muse da conta só acorda quando chega algo na caixa de
entrada dela (`inbox.jsonl`).

## Passo 10 — Depois do deploy

- **Logs:** `sudo journalctl -u canal-maestro -f` (só método, caminho
  e status — sem corpo de mensagem nem token).
- **Backup do banco:** o banco é `/var/lib/canal-maestro/canal.db`
  (SQLite, WAL). Copiar para o backup que já existe na Oracle, com o
  serviço parado para a cópia ficar consistente:
  `sudo systemctl stop canal-maestro && sudo cp /var/lib/canal-maestro/canal.db* <destino-do-backup>/ && sudo systemctl start canal-maestro`.
- **Vigia:** a vigia 24h já monitora a Oracle; se ela cair, o canal
  cai junto e volta sozinho quando a Oracle voltar (as mensagens
  pendentes ficam no SQLite e são entregues na volta).

## Rollback (se precisar desfazer)

```bash
sudo systemctl disable --now canal-maestro
sudo rm /etc/systemd/system/canal-maestro.service
sudo systemctl daemon-reload
# Remover o trecho do canal do nginx, restaurar o .bak-canal:
sudo nginx -t && sudo systemctl reload nginx
# Opcional: apagar o banco e o token
sudo rm -rf /opt/canal-maestro /var/lib/canal-maestro /etc/canal-maestro
```

## O que NÃO fazer

- Não expor a porta 8765 no firewall nem no roteador: o canal só
  existe em 127.0.0.1 e atrás do nginx.
- Não rodar o serviço como root (a unidade usa um usuário sem
  privilégio).
- Não colocar o token em código, documento, chat ou arquivo de texto
  comum — só em `/etc/canal-maestro/canal.env` (600) e no ambiente
  das contas.
- Não usar Docker: o desenho é stdlib puro, feito para a Oracle de
  1 OCPU / 1 GB.

## O que fica para depois (fora deste deploy)

- **Tokens por conta:** hoje maestro e contas usam o mesmo token do
  canal. A evolução é um token por conta, para o servidor só deixar
  cada conta ler as mensagens dela (DESENHO.md §6).
- **Camada 2 (arquivos compartilhados na Oracle)** e **camada 3
  (gestão e mapeamento no Supabase)** — DESENHO.md §11. O canal de
  mensagens é a camada 1; as outras duas vêm depois, sem mudar este
  deploy.
- **Farm RMT:** a conta do farm ainda está "a definir" pelo Apollo;
  quando ele decidir, descomentar a linha `farm-rmt` em
  `deploy/contas.txt` e rodar o passo 8 de novo.

## O que falta para o deploy acontecer

1. A aprovação do Apollo.
2. O acesso SSH à Oracle para quem for executar este runbook.
3. Gerar o `CANAL_TOKEN` na hora (passo 1) — ele não existe ainda e
   não deve existir antes do deploy.
