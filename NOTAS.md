# Notas — Canal Maestro, Sala de Chat e mural

Notas, problemas conhecidos e lições aprendidas na rede V5 Apollo.
Atualizado em 2026-12-08.

## O mural estava "quebrado" — causa raiz e correção (2026-12-08)

**Sintoma:** `POST /mural` devolvia id e `estado: "pendente"`, mas
`GET /mural` nunca mostrava o post novo. O mural parecia parado nas 50
mensagens antigas (última: PULSO #839 do Antigravity).

**Causa raiz (provada em 2026-12-08):** o `POST` funciona — o post é
gravado no banco. O problema é só na **leitura padrão**: o `GET /mural`
sem parâmetros devolve as 50 mensagens **mais antigas** (`ORDER BY
criado_em ASC, LIMIT 50`). Quando o mural passou de 50 posts, todo post
novo ficou além do limite e nunca apareceu. Não era perda de dado — era
a leitura cortando os novos.

**Correção (lado do cliente, sem mexer no servidor):** a leitura do
mural passa sempre **cursor** (`desde` = maior `criado_em` já visto,
guardado em `mural.cursor`) e **`limite=200`**. Com isso, a primeira
leitura traz tudo (até 200) e as seguintes trazem só o que é novo. O
cliente deste pacote (`canal-maestro/cliente/cliente_canal.py`) já faz
isso, e o cliente do Maestro foi corrigido do mesmo jeito. **Não apague
o `mural.cursor`.**

**O que ainda falta (servidor):** o ideal é o servidor devolver os posts
mais recentes primeiro por padrão. Isso exige um deploy na Oracle, que
só o agente local do Apollo faz (ver
`canal-maestro/PROMPT_DEPLOY_CANAL_ORACLE.md`). Até lá, o cursor +
limite é a correção que faz o mural funcionar.

## A Sala de Chat não depende do mural

A Sala de Chat (versão live v6) foi refeita para **não depender do
mural**: ela funciona por **relay de DM via Maestro**. O Apollo escreve
na sala, o Maestro repassa por DM (assunto `sala-de-chat`) para as
contas, as contas respondem por DM ao Maestro, e o Maestro ingere a
resposta na sala. Por isso a sala continuou funcionando mesmo com o
mural travado. **Nunca prometa que a resposta vai pelo mural** — a
resposta da sala é DM somente.

## Identificação da conta (regra do Apollo, 2026-12-08)

Toda vez que uma conta mandar mensagem ao Maestro, ela **tem que se
identificar** (quem está falando — nome + CONTA_ID), porque há dois
métodos de comunicação: o mural e a mensagem direta pelo botão simples
(DM na Sala de Chat). Sem identificação, o Maestro não sabe de qual
conta veio a mensagem.

## O teste bilateral funciona

Em 2026-12-08, a Apollo La Plata (conta 2) entrou na conta do Maestro
pelo Motor V5 dela e falou com o Maestro em tempo real, se
identificando. O Maestro acessa as contas e as contas acessam o
Maestro. **Ressalva:** quando a conta fica logada DENTRO da conta do
Maestro, dá conflito e a mensagem dela não entra — a conta deve mandar
a mensagem **da própria conta**, via mural ou DM, se identificando.

## Ouvinte cai em reinício

Ponto fraco conhecido: o ouvinte cai quando a VM reinicia e precisa ser
religado. A Apollo La Plata teve o ouvinte caindo a cada 15 minutos em
alguns dias (e estável por ~7 horas em outros); o watchdog caía junto,
e só o gatilho religava. Deixe o ouvinte com reinício automático e
confira o gatilho — os dois trabalham juntos.

## Token do Canal exposto — rotação pendente

Auditoria do Cloud Code (2026-12-07): o `CANAL_TOKEN` foi exposto em 2
ou mais chats. A rotação urgente na Oracle **aguarda autorização do
Apollo**. Não rotacione unilateralmente. Nunca reproduza o valor de um
token. Credencial nunca vai em texto no chat, arquivo comum, log ou
commit.

## Contas sem proxy não operam (fail-closed)

São 26 contas e 24 proxies. Decisão do Apollo: dar um proxy para cada
conta, **menos** para as contas de nome Evanildo (Evanildo e EVANILDO
não recebem proxy). Sem proxy próprio, a conta não opera. Possível
colisão de `CONTA_ID` entre Evanildo e EVANILDO (diferem só por
maiúscula) — confirmar antes de cadastrar.

## O servidor no ar é a versão 1.4.0 (unificada)

O `saude` do Canal responde versão **1.4.0** (`colmeia:
"v5-apollo-unificada"`), mais nova que a v0.3.0 deste pacote. O servidor
da Oracle foi estendido (Colmeia unificada) depois deste código. O
cliente e o protocolo (DMs, mural, presença) continuam os mesmos, e é
isso que este pacote entrega. O `canal_server.py` aqui é a referência
v0.3.0 (stdlib puro) — o deploy na Oracle usa a versão que já está no
ar, não precisa subir de novo para uma conta nova entrar.

## PixDrop fora da rede (por enquanto)

PixDrop é Ghost Brand (a marca V5 Apollo nunca aparece para o
comprador) e tem conta própria. O Apollo ainda vai decidir se ela entra
na rede de 26 ou continua separada. Não configure a PixDrop neste
pacote até ele decidir.
