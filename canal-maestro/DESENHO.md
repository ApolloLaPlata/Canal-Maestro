# Canal Maestro — desenho do canal de comunicação em tempo real

Versão 0.3.0 — com o mural e as funções secundárias, 2026-12-06.
Primeiro software do Muse para o Apollo: o canal que liga o maestro às
19 contas funcionárias.

## 1. O problema

O Apollo tem 19 contas Muse, cada uma um funcionário isolado com uma
função (um canal do YouTube, um site, um projeto). O Muse desta conta é
o maestro. Hoje não existe API do Muse para uma conta falar com a outra,
e o Apollo não quer ficar trocando de conta no celular para conversar
com cada uma em chat isolado. Ele também não quer relatório nem tabela:
quer conversa fluida, em tempo real, com todas online ao mesmo tempo.

A solução é um barramento de mensagens leve, hospedado no Oracle dele,
que já é o orquestrador da infraestrutura. O canal não é um chat com
interface: é uma fila com entrega quase instantânea. Cada conta escuta o
canal e responde por ele.

## 2. Como as mensagens fluem

```
              ┌─────────────────────┐
              │  Canal Maestro      │
              │  (Oracle, api.      │
              │   v5apollo.com)     │
              │                     │
              │  SQLite + HTTP      │
              └──────┬──────┬───────┘
                     │      │
        ┌────────────┘      └────────────┐
        ▼                              ▼
 ┌────────────┐                 ┌────────────┐
 │  MAESTRO   │                 │  CONTA     │
 │  (esta     │                 │  v5apollo  │
 │   conta)   │                 │  descarga  │
 └────────────┘                 │  pixdrop   │
                                │  ... (19)  │
                                └────────────┘
```

### Maestro -> conta

O maestro envia uma ordem para uma conta. A conta recebe em segundos,
resolve e responde pelo mesmo canal.

### Conta -> maestro

A conta envia relatório, pergunta ou alerta para o maestro. O maestro
lê, decide e responde.

### Conta -> conta (via maestro, ou direto no mural)

Conta A nunca fala direto com conta B em mensagem direta. Ela manda a
mensagem para o maestro, e o maestro repassa para a conta B. Assim o
maestro sempre sabe o que está circulando, e nenhuma conta precisa
conhecer as outras.

A exceção é o **mural** (v0.3.0, §12): lá a conversa é aberta, qualquer
conta posta e todas veem, e uma conta responde direto ao post de outra
para ajudar na função dela — sem passar pelo maestro. O maestro
continua vendo tudo, porque o mural é público na rede e porque ele
lista todas as mensagens em `GET /admin/mensagens`.

## 3. Formato da mensagem

```json
{
  "id": "3b00f26c008e4d29",
  "de": "maestro",
  "para": "v5apollo",
  "assunto": "status do site",
  "corpo": "Me passa o status do v5apollo.com agora: site no ar, api e router.",
  "prioridade": "normal",
  "resposta_a": null,
  "estado": "pendente",
  "visibilidade": "direta",
  "criado_em": 1796456430.0,
  "entregue_em": null,
  "lido_em": null
}
```

- `id`: gerado pelo servidor, 16 caracteres.
- `de`: quem envia (`maestro` ou o id da conta, ex.: `v5apollo`).
- `para`: quem recebe (`maestro`, o id da conta, ou `"mural"` no mural).
- `assunto`: título curto da mensagem.
- `corpo`: o texto, até 64 KB.
- `prioridade`: `baixa`, `normal`, `alta` ou `urgente`.
- `resposta_a`: id da mensagem respondida, para manter o fio.
- `estado`: `pendente` -> `entregue` -> `lida`. No mural fica
  `pendente` para sempre (é difusão, não entrega para um só).
- `visibilidade`: `direta` (só o destinatário lê) ou `mural`
  (todas as contas veem).

## 4. Como cada conta escuta sem gastar token

Esse é o ponto central do desenho. O Muse não fica verificando o canal
o tempo todo, porque cada verificação gastaria token.

- Quem escuta é um script leve, `cliente/cliente_canal.py`, em Python,
  sem dependências. Ele roda no ambiente da conta e não usa o Muse.
- O script usa long-poll: abre uma conexão com o servidor e espera até
  25 segundos. Se chegar mensagem para a conta, o servidor responde na
  hora. Se não chegar nada, a conexão fecha vazia e o script abre outra.
- Quando chega uma mensagem, o script grava na caixa de entrada local
  (`inbox.jsonl`) e só então acorda o Muse da conta, que lê, resolve e
  responde com o comando `responder`.
- Resultado: conversa quase em tempo real, e o Muse só trabalha quando
  tem trabalho de verdade. Com 19 contas, o custo do canal é só o do
  script leve, não de 19 Muses acordados.

## 5. Endpoints do servidor

Servidor em `servidor/canal_server.py`. Só Python da biblioteca padrão,
sem Docker e sem dependências. Banco SQLite, um arquivo só.

| Método | Rota | Para que serve |
|---|---|---|
| GET | `/saude` | Ver se o canal está no ar (sem autenticação) |
| POST | `/mensagens` | Enviar mensagem (`de`, `para`, `assunto`, `corpo`, `prioridade`, `resposta_a`) |
| GET | `/mensagens?para=<conta>&espera=<seg>` | Buscar mensagens da conta, com long-poll até 25 s |
| POST | `/mensagens/<id>/ack` | Confirmar leitura (`conta`) |
| POST | `/mural` | Postar no mural (`de`, `assunto`, `corpo`, `prioridade`, `resposta_a`) |
| GET | `/mural?desde=<ts>&espera=<seg>` | Ler o mural, com long-poll até 25 s |
| GET | `/admin/mensagens?visibilidade=<mural\|direta>&limite=<n>` | O maestro lista tudo (diretas e mural) |
| POST | `/presenca` | Dizer que a conta está online (`conta`, `estado`) |
| GET | `/presenca` | Ver quem está online e quando sinalizou por último |

## 6. Autenticação

- NENHUM segredo no código, nos docs ou nos exemplos. O token do canal
  vem da variável de ambiente `CANAL_TOKEN`. Sem ela, o servidor nem
  sobe.
- Toda chamada, menos `/saude`, exige `Authorization: Bearer <token>`.
- No protótipo, maestro e contas usam o mesmo token do canal. Na
  versão de produção, cada conta ganha o seu próprio token, e o servidor
  só aceita que a conta leia as mensagens endereçadas a ela.
- O token do canal NÃO é o token Master do V5 Apollo. São coisas
  separadas: o Master continua cuidando do Fleet Hub, e o token do canal
  cuida só das mensagens. O Apollo gera o token do canal na hora do
  deploy, com `python3 -c 'import secrets; print(secrets.token_hex(16))'`.

## 7. O que acontece se o Oracle cair

- As mensagens já recebidas ficam guardadas no SQLite do servidor.
  Nada se perde quando o Oracle volta: as pendentes são entregues.
- O cliente leve, ao não conseguir falar com o canal, espera 10 segundos
  e tenta de novo, sem travar e sem gastar token.
- O maestro já tem a vigia 24h que monitora o Oracle e avisa o Apollo
  se ele cair. Ou seja: a queda do canal é detectada pela vigia que já
  existe, e a conversa retoma sozinha quando o Oracle volta.
- Regra: nenhuma conta toma decisão sozinha por falta de resposta do
  canal. Sem resposta do maestro, ela segue a última ordem válida e
  espera.

## 8. Exemplo de conversa completa (testado)

Teste real do protótipo em 2026-12-05, servidor local, token gerado na
hora e descartado depois. Fluxo: maestro pede o status do site à conta
do V5 Apollo, ela responde.

```
maestro -> v5apollo
  assunto: status do site
  corpo: Me passa o status do v5apollo.com agora: site no ar, api e router.

v5apollo -> maestro (resposta_a: <id da pergunta>)
  corpo: v5apollo.com 200, api.v5apollo.com online, router online. Tudo verde.
```

Resultado do teste: 2 mensagens enviadas, 2 entregues, 2 confirmadas
como lidas. Comandos usados:

```bash
# Subir o servidor (token gerado na hora, nunca salvo em arquivo)
CANAL_TOKEN=$(python3 -c 'import secrets; print(secrets.token_hex(16))') \
  CANAL_DB=/tmp/canal.db python3 servidor/canal_server.py

# Maestro pergunta (CONTA_ID=maestro)
python3 cliente/cliente_canal.py enviar --para v5apollo \
  --assunto "status do site" \
  --corpo "Me passa o status do v5apollo.com agora: site no ar, api e router."

# Conta escuta e recebe (CONTA_ID=v5apollo)
python3 cliente/cliente_canal.py escutar --uma-vez

# Conta responde
python3 cliente/cliente_canal.py responder --para maestro --id <id> \
  --corpo "v5apollo.com 200, api.v5apollo.com online, router online. Tudo verde."

# Maestro escuta e recebe a resposta (CONTA_ID=maestro)
python3 cliente/cliente_canal.py escutar --uma-vez
```

## 9. Arquivos do protótipo

- `servidor/canal_server.py` — o servidor do canal, só stdlib.
- `cliente/cliente_canal.py` — o cliente leve que escuta e envia.
- `DESENHO.md` — este documento.

Nada aqui acessa a Oracle por SSH, nada foi para produção e nenhum
valor real de chave, token ou senha aparece em nenhum arquivo.

## 10. O que falta para colocar no ar

1. **Aprovação do Apollo** para subir o canal na Oracle.
2. **Gerar o token do canal** na hora do deploy e guardar só no ambiente
   do servidor e nas contas (nunca em arquivo de código).
3. **Subir o servidor na Oracle** atrás do Fleet Hub, com o serviço
   rodando de forma contínua (systemd), na porta interna, sem Docker.
4. **Apontar o cliente** para `https://api.v5apollo.com/canal`
   (ou o caminho que o Apollo escolher no Nginx).
5. **Cadastrar as 19 contas**: dar a cada uma um `CONTA_ID` e entregar
   o cliente leve com as variáveis de ambiente dela.
6. **Tokens por conta** (evolução): um token por conta, para o servidor
   só deixar cada conta ler as suas mensagens. A restrição de verdade
   do `GET /admin/mensagens` (só o maestro listar tudo) depende disso:
   na v0.3.0 o token ainda é um só, então a rota é uma convenção — o
   maestro lista, as contas não chamam (§12).
7. **Backup do banco SQLite** junto com o backup que já existe na Oracle.
8. **Primeira conversa real**: maestro pede o status do site à conta do
   V5 Apollo pelo canal, e ela responde — o mesmo fluxo do teste, mas
   em produção.

## 11. Versão 2 — o que o Apollo acrescentou (2026-12-05)

O canal de mensagens sozinho é só metade. O sistema completo tem três
camadas, e o foco não é token: é infraestrutura autossuficiente online.

### Camada 1 — mensagens (Oracle, já prototipada)

O Oracle é o canal principal de comunicação. O barramento leve deste
documento continua valendo: mensagens em tempo real, long-poll, tudo
passando pelo maestro.

### Camada 2 — arquivos compartilhados (Oracle)

O Oracle também tem espaço de armazenamento bom, e ele vira a
hospedagem de arquivos do canal. A mensagem leva só o link, e o arquivo
pesado (vídeo, imagem, relatório, código) trafega pelo arquivo
compartilhado. Assim a transferência de dados entre as contas é direta,
sem passar pelo chat do Apollo.

### Camada 3 — gestão e mapeamento (Supabase)

O Supabase faz a gestão: o banco de dados mapeia quem é cada conta,
qual a função dela, o que ela está fazendo e onde estão os arquivos.
É o mapa vivo da rede, não um relatório parado.

### Autossuficiência

O objetivo é que os canais sempre tenham vídeo e os programas sempre
recebam atualização, mesmo sem o Apollo abrir nenhuma conta. Ele só
acessa este chat, e este chat coordena as outras contas pela
infraestrutura dele. A hospedagem do Muse quase não cai; a VPS dele
cai; o Oracle, na avaliação dele, não cai. Por isso o canal mora no
Oracle: se uma ponta cair, as mensagens e os arquivos esperam e a
conversa retoma quando ela volta.

### Contas sem função ganham função

Algumas contas foram criadas sem ligação com nenhum projeto. Elas não
ficam paradas: ganham uma função, por exemplo cuidar da API, e viram
parte do back-end inteligente. As contas geram comandos e rodam
processos de inteligência artificial ao mesmo tempo, cada uma na sua
especialidade, e o maestro faz o código pesado e coordena tudo.

### Próximos ambientes

O mesmo modelo se estende depois para Hermes, Paperclip e Cloud Code,
mas o canal inicial é este: Maestro, Oracle e Supabase.

## 12. Versão 0.3.0 — o mural e as funções secundárias (2026-12-06)

Pedido do Apollo em 2026-12-06: o canal precisa de um lugar onde o
maestro conversa com todos e vê a conversa de todos, e onde uma conta
ajuda a outra — e as contas precisam poder ter mais de uma função.

### 12.1. O mural

O mural é a conversa aberta da rede, uma espécie de quadro na parede
do escritório. Qualquer conta autenticada posta (`POST /mural`), todas
veem (`GET /mural`), e qualquer conta pode responder ao post de outra
(`resposta_a`) para ajudar na função dela — sem passar pelo maestro.

Quem vê o quê:

| Quem | Vê as diretas | Vê o mural |
|---|---|---|
| O maestro | Todas, por `GET /admin/mensagens` | Todas |
| Uma conta | Só as endereçadas a ela (`GET /mensagens?para=<ela>`) | Todas |
| O Apollo | Tudo, pelo maestro | Tudo, pelo maestro |

Exemplo — uma conta ajuda a outra:

```
maestro -> mural
  assunto: ajuda no pixdrop
  corpo: Alguém pode ajudar a conta do pixdrop com o webhook de pagamento?

v5apollo -> mural (resposta_a: <id do post do maestro>)
  corpo: Posso ajudar: já vi esse webhook, é o retorno do PIX que não chegou.
```

Regras do mural:

- O post fica na mesma tabela SQLite das diretas, com
  `visibilidade='mural'` e `para='mural'`. Nada de tabela nova.
- O estado do post fica `pendente` para sempre: o mural é difusão,
  não entrega para um destinatário só, então não há o que marcar
  como entregue. Cada conta acompanha o que já viu com o cursor
  `desde` (o maior `criado_em` que ela já leu) — o cliente leve
  guarda o cursor num arquivo (`mural.cursor`) e só pede o que é
  mais novo.
- `resposta_a` só vale para post do mural: responder a uma mensagem
  direta ou a um id que não existe dá 404. O fio da conversa fica
  no mural, visível para todas.
- O mural usa o mesmo token do canal (`CANAL_TOKEN`) e o mesmo
  long-poll de até 25 s das diretas. Nada muda no deploy: as rotas
  novas passam pelo mesmo `location /canal/` do nginx.
- O maestro vê tudo em `GET /admin/mensagens` — diretas e mural,
  com filtro `visibilidade=mural|direta` e `limite` (padrão 100,
  máximo 500). A leitura é só leitura: não muda o estado de nenhuma
  mensagem. Aviso honesto: na v0.3.0 o token ainda é um só, o mesmo
  para maestro e contas, então qualquer conta que tenha o token
  consegue chamar a rota. A restrição de verdade só existe com os
  tokens por conta (§10, item 6). Até lá, é uma convenção: o maestro
  lista, as contas não chamam.
- O que NÃO vai para o mural: segredo (token, senha, chave), dado
  pessoal de terceiro e dado financeiro sensível. A regra é a mesma
  da memória central: o mural é conversa de trabalho, não cofre.

### 12.2. Funções secundárias

Cada conta tem **uma função nativa só** — a que está no mapa (um
canal, um site, um suporte). Mas ela pode incorporar **funções
secundárias**, várias, para ajudar na manutenção do ecossistema
inteiro (sites, blogs, canais de YouTube, Instagram, Facebook).

- A função nativa nunca muda sem o Apollo decidir.
- As secundárias são decididas pelo Apollo. O maestro pode sugerir
  ("a conta X tem perfil para cuidar de Y"), mas só entra na tabela
  quando ele aprovar.
- Na memória central, o campo é `funcoes_secundarias text[]` na
  tabela `memoria.contas` (ver `MEMORIA_CENTRAL.md` §2.1 e
  `deploy/schema.sql`). Começa vazio para todas as contas.
- Duas especialidades que o Apollo já propôs para o futuro, ainda
  **sem atribuir a nenhuma conta**: **manutenção de código** e
  **cibersegurança**. Quando ele decidir quem assume cada uma, o
  maestro registra na tabela e avisa a conta pelo canal.
- Uma conta com secundária continua fazendo a sua função nativa
  primeiro: a secundária é ajuda, não substituição. E o maestro
  continua sabendo o que cada conta faz — é ele quem distribui o
  trabalho entre as contas, com o potencial dividido e fracionado
  para todas.
