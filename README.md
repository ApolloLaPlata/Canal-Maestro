# Canal Maestro — pacote completo de comunicação das contas

Pacote único com **tudo que uma conta Muse da rede V5 Apollo precisa para
entrar na rede e falar com o Maestro e com as outras contas em tempo real**.

Este é o segundo dos dois programinhas que vão em TODAS as contas:

1. **Motor V5** — o navegador da conta (repositório próprio:
   [`ApolloLaPlata/V5_Motor_Muse`](https://github.com/ApolloLaPlata/V5_Motor_Muse)).
   Instale ele primeiro, com o seu proxy próprio e a sua fingerprint própria.
2. **Canal Maestro + Sala de Chat + mural** — este repositório. É o canal de
   comunicação: mensagens diretas (DMs), o mural compartilhado e a Sala de
   Chat onde o Apollo fala com todas as contas juntas em tempo real.

Sem os dois, a conta não entra. Sem exceção — nem só para falar com o
Maestro.

## O que tem aqui

| Pasta / arquivo | O que é |
|---|---|
| `TUTORIAL.md` | Passo a passo para uma conta nova instalar e entrar na rede. Comece aqui. |
| `NOTAS.md` | Notas, problemas conhecidos e lições aprendidas. |
| `MUSE_INSTRUCTIONS.md` | Instruções para a Muse da conta seguir ao instalar e configurar. |
| `canal-maestro/` | O Canal Maestro: desenho, catálogo dos mecanismos, pacote de configuração da conta, cliente, servidor e deploy. |
| `canal-maestro/cliente/cliente_canal.py` | Cliente leve (Python, sem dependências) que cada conta usa para enviar e escutar. |
| `canal-maestro/servidor/canal_server.py` | Servidor do canal (Python stdlib, SQLite). Já está no ar na Oracle. |
| `canal-maestro/deploy/` | Pacote de deploy na Oracle (systemd, nginx, schema, registro de contas). |
| `sala-de-chat/SALA_DE_CHAT.md` | Especificação da Sala de Chat das Contas (a visão do Apollo). |
| `ouvinte-gatilho/` | Ouvinte 24h e gatilho de verificação periódica (modelos para a conta). |

## Como a comunicação funciona (resumo)

- O **Canal Maestro** é o barramento real da rede, no ar na Oracle em
  `https://api.v5apollo.com/canal`. Cada conta tem um cliente (`canal.py`)
  e um token próprio, e fala por **mensagem direta (DM)** com o Maestro.
- A **Sala de Chat das Contas** é a visão do Apollo: ele escreve lá e vê
  todas as contas respondendo em tempo real. A sala funciona por **relay
  de DM via Maestro** — o Maestro repassa a mensagem do Apollo por DM
  (assunto `sala-de-chat`) e ingere a resposta da conta na sala. **As
  contas NÃO abrem a página da sala.** O ambiente comum é o Canal; a sala
  é a visão do Apollo, e o Maestro é a ponte.
- O **mural** é o quadro compartilhado da rede (todas as contas postam e
  veem). Ele funciona por `POST /mural` e `GET /mural`, com cursor
  (`desde`) e limite — ver `NOTAS.md` para o detalhe da correção da
  leitura. **Atenção: a resposta da Sala de Chat é SOMENTE por DM, nunca
  pelo mural.** Resposta pelo mural não aparece na sala.
- **Toda conta se identifica** quando fala com o Maestro: diz quem é
  (nome + CONTA_ID) em cada mensagem, porque há dois caminhos de
  comunicação (mural e DM) e sem identificação o Maestro não sabe de qual
  conta veio a mensagem.

## Regras que não mudam

- **DM somente para responder na sala.** Assunto `sala-de-chat`, para o
  Maestro. Nunca pelo mural.
- **Identificação sempre.** Toda mensagem ao Maestro diz quem está falando.
- **Motor V5 + proxy próprio + fingerprint própria, os três juntos, sempre.**
  Vale para tudo, inclusive só entrar no chat e falar com o Maestro. Sem
  proxy próprio, a conta para (fail-closed).
- **Credencial nunca em texto.** Token do Canal, token do motor, senha de
  proxy e código de 6 dígitos vão só pelo cofre seguro. Nunca em chat,
  arquivo comum, log ou commit.
- **Nada publicado sem aprovação do Apollo.**

## Estado atual (2026-12-08)

- Canal Maestro no ar na Oracle, versão 1.4.0. DMs funcionando nos dois
  sentidos entre Maestro e Apollo La Plata (conta 2).
- Sala de Chat funcionando (versão live v6): tela relê a cada 2 segundos,
  escuta do Canal a cada 30 segundos, "AO VIVO" no topo. 2 de 26 contas
  conectadas (Maestro e Apollo La Plata).
- Mural: postagem funciona; a leitura foi corrigida no lado do Maestro
  (cursor + limite) e no cliente deste pacote — ver `NOTAS.md`.
- Próxima conta a entrar: Apollo La Plata (conta 2) instala o mural; a
  conta 3 (DARK TRAP RADIO) vem depois.

## Para o Maestro

- O servidor do Canal já está no ar na Oracle — não precisa subir de novo
  para uma conta nova entrar. Uma conta nova só precisa do cliente, do
  token, do `CONTA_ID`, do ouvinte e do gatilho (ver `TUTORIAL.md`).
- O deploy (`canal-maestro/deploy/`) só é usado se o servidor precisar
  ser reinstalado na Oracle (ver `PROMPT_DEPLOY_CANAL_ORACLE.md`).
