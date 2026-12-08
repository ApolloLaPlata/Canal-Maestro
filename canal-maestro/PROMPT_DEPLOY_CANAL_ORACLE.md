# PROMPT PARA O AGENTE LOCAL — subir o Canal Maestro na Oracle

> Cole este prompt no seu agente local (Open Code / Cloud Code) no PC do Apollo,
> junto com a pasta `canal-maestro/` (que o Muse já preparou).
> O objetivo é colocar o Canal Maestro no ar na Oracle, para as contas Muse
> começarem a se comunicar. Não mexa na ponte do PC nem no Motor V5 aqui.

## O que você vai receber

A pasta `canal-maestro/` tem:
- `DESENHO.md` — o desenho do canal (leia primeiro, é a referência).
- `servidor/canal_server.py` — o servidor (só biblioteca padrão Python).
- `cliente/cliente_canal.py` — o cliente leve que cada conta usa.
- `deploy/DEPLOY.md` — o passo a passo exato do deploy (siga ele).
- `deploy/canal-maestro.service` — a unidade systemd.
- `deploy/nginx-canal.conf` — o trecho de location para o nginx.
- `deploy/registrar-contas.sh` e `deploy/contas.txt` — registro das contas.

## O que fazer, nesta ordem

1. Leia `DESENHO.md` e `deploy/DEPLOY.md` antes de qualquer comando.
2. Confirme o acesso SSH à Oracle com o Apollo: qual instância
   (`api.v5apollo.com`, 163.176.209.213), qual usuário (`ubuntu`, confirme com
   `whoami`) e qual arquivo de chave usar. Use a chave que o Apollo indicar;
   nunca cole o conteúdo da chave em chat, log ou arquivo de texto.
3. Siga o `DEPLOY.md` passo a passo, sem pular etapas:
   - Gere o `CANAL_TOKEN` na hora, na Oracle, com o comando exato do runbook.
     O token NÃO existe ainda e nunca deve aparecer em chat, log ou arquivo
     comum — só no arquivo protegido `/etc/canal-maestro/canal.env` (modo 600).
   - Copie os arquivos, instale a unidade systemd, habilite e inicie.
   - Configure o nginx com o trecho de `nginx-canal.conf`, rode `nginx -t`
     antes do reload.
   - Verifique local (`/saude`) e público (`https://api.v5apollo.com/canal/saude`).
   - Faça o teste ponta a ponta do runbook (maestro → v5apollo → maestro).
   - Registre as contas com `registrar-contas.sh` e `contas.txt`.
4. Se algum passo falhar, pare, mostre o erro exato e pergunte ao Apollo antes
   de tentar outra coisa. Não improvise comando fora do runbook.
5. Não toque em mais nada na Oracle: nada de Docker, nada de instalar
   pacotes pesados, nada de mexer no Fleet Hub além do trecho do nginx.

## O que devolver ao Apollo no final

- O canal está no ar? (endereço público e resposta do `/saude`).
- Quantas contas foram registradas (esperado: 22).
- O resultado do teste ponta a ponta.
- Onde ficou o token (só o caminho do arquivo protegido, nunca o valor).
- Qualquer erro que tenha aparecido e como foi resolvido.

## Regras de segurança

- Token do canal só por variável de ambiente ou arquivo protegido (modo 600).
- Nunca escreva o token em chat, log, arquivo comum ou commit.
- Servidor escuta só em 127.0.0.1, nunca em 0.0.0.0.
- Sem abrir porta no roteador e sem expor o servidor direto à internet.
