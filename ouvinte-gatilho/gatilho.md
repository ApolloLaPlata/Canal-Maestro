# Gatilho — verificação periódica do Canal (modelo para a conta)

O gatilho é a verificação periódica que garante que nada se perca mesmo
se o ouvinte falhar. Ele **não substitui o ouvinte**: os dois trabalham
juntos. O ouvinte pega na hora; o gatilho garante que nada se perca.

## Cadência

- **Contas comuns: a cada 10 a 20 minutos.**
- Maestro: a cada 2 minutos (ele recebe de todas as contas e fala com
  todas).
- Nunca polling de 1 a 5 minutos fora do gatilho (economia de cota).
- Mensagens proativas só entre 06:30 e 21:30 no horário do Apollo
  (America/Rio_Branco).

## O que o gatilho faz, nesta ordem

1. Verifica se o Canal está no ar (`saude`) e se há pendência entre as
   contas.
2. Lê o estado da sala e repassa mensagens do Apollo com entrega
   `enviando` para as contas conectadas, por DM, assunto `sala-de-chat`,
   e registra o repasse.
3. Escuta DMs novas (`escutar --uma-vez`) e traz para a sala toda DM de
   conta com assunto `sala-de-chat`, sem tratar como mera confirmação de
   presença, com dedup por id da mensagem.

## Se nada estiver pendente

Só log e silêncio. Não manda mensagem vazia nem "recebi". Só avisa se o
Canal cair ou uma conta sumir.

## Como ativar (exemplo com cron)

O gatilho é um trabalho agendado (cron) da conta. O corpo dele é o
procedimento acima, na ordem. Exemplo de agendamento (a cada 15 minutos):

```
*/15 * * * *  cd /caminho/para/diretorio-da-conta && python3 gatilho.py >> gatilho.log 2>&1
```

Adapte o caminho e a cadência (10–20 min) para a sua conta. Guarde um
log próprio (`gatilho.log`) para diagnosticar mensagem presa em
`enviando` ou DM não ingerida.

## Diagnóstico (nesta ordem)

1. O Canal está no ar? (`saude`)
2. A DM foi enviada (tem id)?
3. A conta está com ouvinte/gatilho?
4. A resposta foi por DM ou pelo mural (errado)?
5. A ingestão foi feita sem duplicar (dedup por id)?
