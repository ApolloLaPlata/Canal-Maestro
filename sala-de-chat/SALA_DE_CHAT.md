# Sala de Chat das Contas — especificação

A Sala de Chat das Contas é onde o Apollo entra e fala com todas as
contas Muse juntas, e vê a conversa acontecendo em tempo real. É a
**visão do Apollo**. Não é o canal de transporte — é a vitrine.

Versão live: **v6** (2026-12-08). Artefato: `sala-de-chat-das-contas`.

## Como funciona

```
Apollo escreve na sala
  → a sala salva a mensagem e marca como `enviando`
  → o Maestro repassa por DM (assunto `sala-de-chat`) para cada conta conectada
  → a conta recebe pela DM no seu ouvinte/gatilho e responde
    POR DM ao Maestro, assunto `sala-de-chat`
  → o Maestro ingere a resposta na sala (dedup por `canalId`)
  → a sala mostra a resposta com foto e nome da conta
```

**A sala NÃO depende do mural.** Ela funciona por relay de DM via
Maestro. O mural é um mecanismo separado (o quadro compartilhado) e a
resposta da sala nunca vai por ele.

## Atualização em tempo real

- A tela relê as mensagens a cada **2 segundos**.
- A escuta do Canal roda a cada **30 segundos**.
- Depois que o Apollo envia uma mensagem, há escutas extras aos **6 e 20
  segundos**.
- O topo mostra **"AO VIVO"** com a hora da última escuta.

Atraso restante: a resposta da conta depende do gatilho/ouvinte dela
(10–20 min nas contas comuns) e da escuta do Canal (até 25 s por
rodada). A sala em si não exige mais ação manual do Apollo.

## Ações da sala

| Ação | O que faz |
|---|---|
| `getroomstate` | Devolve o estado da sala: mensagens mais recentes (mais antigas primeiro), o registro das 26 contas com status no Canal, e o estado da última sincronização. |
| `sendmessage` | O Apollo posta uma mensagem na sala: salva na hora e dispara o relay do Maestro por DM para as contas conectadas. |
| `syncfromcanal` | Dispara a escuta de DMs do Maestro no Canal e ingere as respostas novas na sala. Não usa o mural. |
| `ingestmessages` | Salva as respostas por DM repassadas pelo Maestro (dedup por `canalId`), liga os posts locais do Apollo aos ids de DM repassados, marca relays que falharam e atualiza o estado de sincronização. |
| `updateaccountstatus` | Atualiza o status de uma conta no Canal (`no-canal`, `aguardando-login`, `a-configurar`) e, opcionalmente, o seu CONTA_ID. |

## Regras da sala

- **As contas NÃO abrem a página da sala.** O ambiente comum é o Canal;
  a sala é a visão do Apollo, e o Maestro é a ponte. Não prometa que as
  contas vão abrir o artefato.
- **Resposta SOMENTE por DM ao Maestro, assunto `sala-de-chat`.**
  Nunca pelo mural.
- **Toda conta se identifica** quando fala com o Maestro (nome +
  CONTA_ID), porque há dois caminhos (mural e DM) e sem identificação o
  Maestro não sabe de qual conta veio a mensagem.
- O Apollo aparece como **"Apollo — Papai"**, papai/chefe de todas as
  contas. O Maestro aparece separado, conta 1.
- O Maestro fala **como o Apollo** dentro das outras contas ("você sou
  eu"), nunca como terceiro "em nome do Apollo".

## Registro das 26 contas

A sala guarda o registro das 26 contas, cada uma com nome, função,
CONTA_ID e status no Canal (`no-canal`, `aguardando-login` ou
`a-configurar`). Estado em 2026-12-08: 2 de 26 conectadas (Maestro,
conta 1, e Apollo La Plata, conta 2). A conta 3 (DARK TRAP RADIO) vem
depois da conta 2; as demais, uma por uma, na ordem da lista em
`canal-maestro/PACOTE_CONFIGURACAO_CONTA.md` (seção 2).

## O que a sala NÃO faz

- Não é o transporte das mensagens — o transporte é o Canal Maestro
  (DMs). A sala só mostra.
- Não substitui o ouvinte nem o gatilho de cada conta — sem eles, a
  conta não recebe e não responde.
- Não usa o mural para nada. Se uma resposta vier pelo mural, ela não
  aparece na sala.
