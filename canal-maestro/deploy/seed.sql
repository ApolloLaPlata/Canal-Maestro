-- =====================================================================
-- Memória Central Compartilhada — seed.sql
-- Versão 0.1.0 — 2026-12-06
-- Desenho: ~/workspace/your_files/canal-maestro/MEMORIA_CENTRAL.md (§2.3)
--
-- RODAR DEPOIS de schema.sql, no mesmo projeto Supabase (telemetria,
-- ref xjrrwofpfgrofnroqdri, esquema `memoria`), como postgres /
-- service_role. O seed é idempotente: pode rodar de novo sem duplicar
-- nada (ON CONFLICT nas contas e nos projetos; NOT EXISTS nas
-- decisões e nas tarefas).
--
-- Fontes: deploy/contas.txt (os 22 CONTA_ID) e central-de-comando.md
-- (cores e funções). Nenhum valor de chave, token ou senha aqui.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- 1. CONTAS — as 22 da rede (§2.3 do desenho)
-- `proxy_id` fica nulo para todas: o mapeamento conta → proxy ainda
-- não foi decidido pelo Apollo. `farm-rmt` está COMENTADO no fim:
-- só entra quando ele decidir se o farm fica com conta separada.
-- ---------------------------------------------------------------------
INSERT INTO memoria.contas (conta_id, nome_perfil, cor, funcao, tipo, ativa, proxy_id, responsavel, observacao) VALUES
('apollo', 'Apollo', 'rosa', 'O próprio Apollo — suporte / qualquer coisa', 'suporte', true, NULL, 'maestro', 'Primeiro perfil, marcado "Vc" no print; o maestro é da mesma categoria.'),
('apollo-la-plata', 'Apollo La Plata', 'verde', 'Canal de YouTube', 'canal', true, NULL, 'maestro', NULL),
('dark-trap-radio', 'DARK TRAP RADIO', 'verde', 'Canal de YouTube', 'canal', true, NULL, 'maestro', NULL),
('descarga-news', 'Descarga News', 'verde', 'Canal de notícias: gerar vídeos e postar', 'canal', true, NULL, 'maestro', NULL),
('filosofia-do-codigo', 'Filosofia do Código', 'verde', 'Canal de YouTube', 'canal', true, NULL, 'maestro', NULL),
('gold-rmt', 'GOLD RMT', 'amarelo', 'Site goldrmt.com — foco no farm de RMT, sem ligação com o V5 Apollo', 'site', true, NULL, 'maestro', NULL),
('historias-de-7-dias', 'Historias de 7 Dias', 'verde', 'Canal de YouTube', 'canal', true, NULL, 'maestro', NULL),
('macaco-driver', 'Macaco Driver', 'verde', 'Canal de YouTube', 'canal', true, NULL, 'maestro', NULL),
('maquina-de-shitpost', 'Máquina de Shitpost', 'verde', 'Canal de YouTube', 'canal', true, NULL, 'maestro', NULL),
('observador-economico', 'Observador Econômico', 'verde', 'Canal de YouTube', 'canal', true, NULL, 'maestro', NULL),
('passagem-uber-99', 'Passagem Uber 99', 'rosa', 'Suporte / qualquer coisa', 'suporte', true, NULL, 'maestro', NULL),
('pixdrop', 'PIXDROP', 'amarelo', 'Site pixdrop.com.br — front-end e lançamento', 'site', true, NULL, 'maestro', 'Tem o seu próprio Muse; o trabalho do PixDrop não é do maestro, mas participa da central como conta.'),
('synthetic-rave', 'Synthetic Rave', 'verde', 'Canal de YouTube', 'canal', true, NULL, 'maestro', NULL),
('v5-apollo', 'V5 Apollo', 'amarelo+rosa', 'Site v5apollo.com 24h + suporte — foco em mídia/divulgação; pode assumir os dois papéis do site', 'site+suporte', true, NULL, 'maestro', 'Pode assumir os dois papéis do site V5 Apollo.'),
('7-days-stories', '7 Days Stories', 'verde', 'Canal de YouTube', 'canal', true, NULL, 'maestro', NULL),
('philosophy-of-code', 'Philosophy of Code', 'verde', 'Canal de YouTube', 'canal', true, NULL, 'maestro', NULL),
('descarga-news-music', 'Descarga News MUSIC', 'verde', 'Canal de YouTube', 'canal', true, NULL, 'maestro', NULL),
('novelinha-flix', 'Novelinha Flix', 'verde', 'Canal de YouTube', 'canal', true, NULL, 'maestro', NULL),
('v5-apollo-studio', 'V5 APOLLO STUDIO', 'amarelo+rosa', 'E-mail institucional do Apollo — foco na empresa; pode assumir os dois papéis do site V5 Apollo', 'site+suporte', true, NULL, 'maestro', 'E-mail institucional do Apollo.'),
('v5-estudio-produtora', 'V5 Estúdio Produtora', 'amarelo+rosa', 'Site/produtora + suporte', 'site+suporte', true, NULL, 'maestro', NULL),
('turma-do-lorin', 'Turma do lorin', 'verde', 'Canal de YouTube', 'canal', true, NULL, 'maestro', NULL),
('tutorial-das-coisas', 'Tutorial das Coisas', 'verde', 'Canal de YouTube', 'canal', true, NULL, 'maestro', NULL)
ON CONFLICT (conta_id) DO NOTHING;

-- A conta do farm RMT só entra quando o Apollo decidir se o farm fica
-- com conta separada (decisão aberta, §5.3 item 6 do desenho).
-- Descomentar a linha abaixo só depois da decisão dele.
-- INSERT INTO memoria.contas (conta_id, nome_perfil, cor, funcao, tipo, ativa, proxy_id, responsavel, observacao)
-- VALUES ('farm-rmt', 'Farm RMT', 'verde', 'Operar o farm (Huntera)', 'canal', true, NULL, 'maestro', NULL)
-- ON CONFLICT (conta_id) DO NOTHING;

-- ---------------------------------------------------------------------
-- 2. DECISÕES — as principais já registradas na memória do maestro
-- (§2.3 do desenho). Datas em America/Rio_Branco (-05), como o
-- Apollo falou. `registrado_por` é sempre `maestro` (§3.3).
-- ---------------------------------------------------------------------
INSERT INTO memoria.decisoes (data, titulo, texto, escopo, substitui_id, registrado_por, fonte)
SELECT '2026-12-05 04:59:00-05', 'Muse como maestro da rede',
    'As contas são funcionários isolados, cada uma com uma função (um canal, um site), coordenadas pelo Muse como maestro, sem o Apollo precisar abrir as outras contas. Elas se reportam principalmente ao Muse; o Apollo pode acessar cada conta depois e conversar individualmente.',
    'rede', NULL, 'maestro', 'chat do Apollo'
WHERE NOT EXISTS (SELECT 1 FROM memoria.decisoes WHERE titulo = 'Muse como maestro da rede');

INSERT INTO memoria.decisoes (data, titulo, texto, escopo, substitui_id, registrado_por, fonte)
SELECT '2026-12-05 07:10:00-05', 'GoldRMT: foco no farm de RMT, sem ligação com o V5 Apollo',
    'O foco do GoldRMT é o farm de RMT. A marca não pode ter ligação com o V5 Apollo em nenhuma tela nem material.',
    'goldrmt', NULL, 'maestro', 'chat do Apollo'
WHERE NOT EXISTS (SELECT 1 FROM memoria.decisoes WHERE titulo = 'GoldRMT: foco no farm de RMT, sem ligação com o V5 Apollo');

INSERT INTO memoria.decisoes (data, titulo, texto, escopo, substitui_id, registrado_por, fonte)
SELECT '2026-12-05 07:40:00-05', 'PixDrop tem conta própria; o trabalho do PixDrop não é do maestro',
    'O PixDrop tem a sua própria conta Muse. O trabalho do PixDrop NÃO é do maestro; o papel do maestro é gerir todas as outras contas.',
    'pixdrop', NULL, 'maestro', 'chat do Apollo'
WHERE NOT EXISTS (SELECT 1 FROM memoria.decisoes WHERE titulo = 'PixDrop tem conta própria; o trabalho do PixDrop não é do maestro');

INSERT INTO memoria.decisoes (data, titulo, texto, escopo, substitui_id, registrado_por, fonte)
SELECT '2026-12-05 10:22:00-05', 'Padrão novo do Colab: só 4 serviços ligados',
    'No Colab ficam ligados só 4 serviços — nb_claude, nb_openbot, nb_api_core e nb_payment_hub — mais o Farm RMT no Kaggle. Hermes, Paperclip, n8n e NOD foram desligados manualmente pelo Apollo e NÃO são queda.',
    'infra', NULL, 'maestro', 'chat do Apollo'
WHERE NOT EXISTS (SELECT 1 FROM memoria.decisoes WHERE titulo = 'Padrão novo do Colab: só 4 serviços ligados');

INSERT INTO memoria.decisoes (data, titulo, texto, escopo, substitui_id, registrado_por, fonte)
SELECT '2026-12-06 01:31:00-05', 'PixDrop fica na Vercel, conta 6',
    'Só a conta Vercel nº 6 ficou na Vercel, com o PixDrop (site pequeno, começando, sem tráfego, não compartilha domínio). O acesso do Muse ao PixDrop é pela conta 6.',
    'pixdrop', NULL, 'maestro', 'chat do Apollo'
WHERE NOT EXISTS (SELECT 1 FROM memoria.decisoes WHERE titulo = 'PixDrop fica na Vercel, conta 6');

INSERT INTO memoria.decisoes (data, titulo, texto, escopo, substitui_id, registrado_por, fonte)
SELECT '2026-12-06 01:32:00-05', 'Cloudflare Pages como casa da operação',
    'Toda a operação foi para o Cloudflare Pages, que é onde está tudo. Não se preocupar mais com a Vercel. Exceção: o PixDrop continua na Vercel, conta 6.',
    'infra', NULL, 'maestro', 'chat do Apollo'
WHERE NOT EXISTS (SELECT 1 FROM memoria.decisoes WHERE titulo = 'Cloudflare Pages como casa da operação');

INSERT INTO memoria.decisoes (data, titulo, texto, escopo, substitui_id, registrado_por, fonte)
SELECT '2026-12-06 01:35:00-05', 'Autoblog parado — não mexer',
    'O autoblog está parado. Não mexer nele; o HTTP 500 dele não é prioridade.',
    'infra', NULL, 'maestro', 'chat do Apollo'
WHERE NOT EXISTS (SELECT 1 FROM memoria.decisoes WHERE titulo = 'Autoblog parado — não mexer');

INSERT INTO memoria.decisoes (data, titulo, texto, escopo, substitui_id, registrado_por, fonte)
SELECT '2026-12-06 01:37:00-05', 'Divisão dos três pontos: a ponte é do Apollo',
    'A ponte com o PC (parte 1) o Apollo resolve sozinho — não depende do Muse. O Muse foca no canal de comunicação (parte 2) e no navegador Motor V5 (parte 3). O Muse pode criar algo novo se preciso, sem depender das peças que o Apollo já criou — o objetivo é o que importa.',
    'rede', NULL, 'maestro', 'chat do Apollo'
WHERE NOT EXISTS (SELECT 1 FROM memoria.decisoes WHERE titulo = 'Divisão dos três pontos: a ponte é do Apollo');

-- ---------------------------------------------------------------------
-- 3. PROJETOS — o estado que a memória do maestro registra hoje (§2.3)
-- Canais verdes: parados (o Apollo pausou os canais enquanto construía
-- a fábrica de vídeo). Próximo passo de cada um: retomar a rotina
-- diária de conteúdo (mínimo 4 inputs por dia).
-- ---------------------------------------------------------------------
INSERT INTO memoria.projetos (projeto_id, nome, tipo, estado, conta_id, proximo_passo, bloqueado_por, versao) VALUES
('v5apollo', 'V5 Apollo', 'site', 'no-ar', 'v5-apollo', 'Manter a vigia do padrão (Oracle, Colab 4/4, Farm RMT).', NULL, 1),
('pixdrop', 'PixDrop', 'site', 'em-lancamento', 'pixdrop', 'Semear os 7 produtos no Supabase e publicar o anúncio piloto no Basefy.', NULL, 1),
('goldrmt', 'GoldRMT', 'site', 'no-ar', 'gold-rmt', 'Registrar o e-mail da conta do site.', 'Aguardando o Apollo passar o e-mail da conta.', 1),
('infra', 'Infraestrutura V5 Apollo', 'infra', 'no-ar', NULL, 'Manter o padrão: Oracle primária, Colab 4/4, Farm RMT no Kaggle, GPU T4 em standby.', NULL, 1),
('canal-maestro', 'Canal Maestro', 'software', 'em-construcao', NULL, 'Aprovar o deploy na Oracle e registrar as 22 contas.', 'Aguardando a aprovação do Apollo para o deploy.', 1),
('ponte-pc', 'Ponte com o PC', 'software', 'em-construcao', NULL, 'O Apollo resolve sozinho: ampliar para o PC todo e trocar o túnel para o Tailscale.', NULL, 1),
('motor-v5', 'Motor V5', 'software', 'no-ar', NULL, 'Confirmar o file-picker no V5HttpServer.cs para o upload de vídeo.', NULL, 1),
('v5-online', 'V5 Online', 'software', 'em-construcao', NULL, 'Login da primeira conta e mapeamento conta → proxy.', 'Aguardando o login da primeira conta.', 1),
('apollo-la-plata', 'Apollo La Plata', 'canal', 'parado', 'apollo-la-plata', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', NULL, 1),
('dark-trap-radio', 'DARK TRAP RADIO', 'canal', 'parado', 'dark-trap-radio', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', NULL, 1),
('descarga-news', 'Descarga News', 'canal', 'parado', 'descarga-news', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', 'Aguardando a fonte de notícias.', 1),
('filosofia-do-codigo', 'Filosofia do Código', 'canal', 'parado', 'filosofia-do-codigo', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', NULL, 1),
('historias-de-7-dias', 'Historias de 7 Dias', 'canal', 'parado', 'historias-de-7-dias', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', NULL, 1),
('macaco-driver', 'Macaco Driver', 'canal', 'parado', 'macaco-driver', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', NULL, 1),
('maquina-de-shitpost', 'Máquina de Shitpost', 'canal', 'parado', 'maquina-de-shitpost', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', NULL, 1),
('observador-economico', 'Observador Econômico', 'canal', 'parado', 'observador-economico', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', NULL, 1),
('synthetic-rave', 'Synthetic Rave', 'canal', 'parado', 'synthetic-rave', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', NULL, 1),
('7-days-stories', '7 Days Stories', 'canal', 'parado', '7-days-stories', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', NULL, 1),
('philosophy-of-code', 'Philosophy of Code', 'canal', 'parado', 'philosophy-of-code', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', NULL, 1),
('descarga-news-music', 'Descarga News MUSIC', 'canal', 'parado', 'descarga-news-music', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', NULL, 1),
('novelinha-flix', 'Novelinha Flix', 'canal', 'parado', 'novelinha-flix', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', NULL, 1),
('turma-do-lorin', 'Turma do lorin', 'canal', 'parado', 'turma-do-lorin', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', NULL, 1),
('tutorial-das-coisas', 'Tutorial das Coisas', 'canal', 'parado', 'tutorial-das-coisas', 'Retomar a rotina diária de conteúdo (mínimo 4 inputs por dia).', NULL, 1)
ON CONFLICT (projeto_id) DO NOTHING;

-- ---------------------------------------------------------------------
-- 4. TAREFAS — as pendências abertas que o maestro já conhece (§2.3)
-- Idempotente por título: rodar de novo não duplica.
-- ---------------------------------------------------------------------
INSERT INTO memoria.tarefas (titulo, descricao, projeto_id, responsavel, estado, prioridade, prazo)
SELECT 'Fonte de notícias do Descarga News',
    'O Apollo precisa dizer de onde vêm as notícias do Descarga News (URL e seletor das manchetes).',
    'descarga-news', 'descarga-news', 'pendente', 'alta', NULL
WHERE NOT EXISTS (SELECT 1 FROM memoria.tarefas WHERE titulo = 'Fonte de notícias do Descarga News');

INSERT INTO memoria.tarefas (titulo, descricao, projeto_id, responsavel, estado, prioridade, prazo)
SELECT 'E-mail da conta GoldRMT',
    'O Apollo precisa passar o e-mail da conta Muse do site GoldRMT para registrar e configurar.',
    'goldrmt', 'gold-rmt', 'pendente', 'alta', NULL
WHERE NOT EXISTS (SELECT 1 FROM memoria.tarefas WHERE titulo = 'E-mail da conta GoldRMT');

INSERT INTO memoria.tarefas (titulo, descricao, projeto_id, responsavel, estado, prioridade, prazo)
SELECT 'Aceitar o contato de recuperação do GoldRMT',
    'Confirmar com o Apollo se contatogoldrmt@gmail.com é a conta dele e, se sim, aceitar o pedido para adicionar roxingo@gmail.com como contato de recuperação, antes de 12 de dezembro de 2026.',
    'goldrmt', 'maestro', 'pendente', 'alta', '2026-12-12 23:59:00-05'
WHERE NOT EXISTS (SELECT 1 FROM memoria.tarefas WHERE titulo = 'Aceitar o contato de recuperação do GoldRMT');

INSERT INTO memoria.tarefas (titulo, descricao, projeto_id, responsavel, estado, prioridade, prazo)
SELECT 'Deploy do Canal Maestro na Oracle',
    'Aprovar o deploy, subir com systemd atrás do Fleet Hub e registrar as 22 contas. O passo a passo está em canal-maestro/deploy/DEPLOY.md.',
    'canal-maestro', 'maestro', 'pendente', 'alta', NULL
WHERE NOT EXISTS (SELECT 1 FROM memoria.tarefas WHERE titulo = 'Deploy do Canal Maestro na Oracle');

INSERT INTO memoria.tarefas (titulo, descricao, projeto_id, responsavel, estado, prioridade, prazo)
SELECT 'Login da primeira conta no V5 Online',
    'O Apollo entrega o login da primeira conta pelo cofre seguro; depois o navegador próprio salva a sessão (storage_state) e reutiliza.',
    'v5-online', 'maestro', 'pendente', 'alta', NULL
WHERE NOT EXISTS (SELECT 1 FROM memoria.tarefas WHERE titulo = 'Login da primeira conta no V5 Online');

INSERT INTO memoria.tarefas (titulo, descricao, projeto_id, responsavel, estado, prioridade, prazo)
SELECT 'Mapeamento conta → proxy',
    'Definir qual proxy Webshare (24 no total) vai para cada conta (22). O resultado entra no campo proxy_id da tabela contas.',
    'v5-online', 'maestro', 'pendente', 'normal', NULL
WHERE NOT EXISTS (SELECT 1 FROM memoria.tarefas WHERE titulo = 'Mapeamento conta → proxy');

-- ---------------------------------------------------------------------
-- 5. EVENTOS — o primeiro registro (§2.1: append-only)
-- ---------------------------------------------------------------------
INSERT INTO memoria.eventos (data, conta_id, tipo, texto, ref_tipo, ref_id, link_arquivo)
SELECT '2026-12-06 02:31:00-05', 'maestro', 'inicio',
    'Memória Central Compartilhada criada no projeto de telemetria (esquema memoria). O Apollo decidiu o projeto em 2026-12-06 02:31 -05.',
    'projeto', 'canal-maestro', NULL
WHERE NOT EXISTS (
    SELECT 1 FROM memoria.eventos
    WHERE tipo = 'inicio' AND texto LIKE 'Memória Central Compartilhada criada%'
);

COMMIT;

-- Fim do seed.sql. Conferir depois com:
--   SELECT count(*) FROM memoria.contas;    -- esperado: 22
--   SELECT count(*) FROM memoria.decisoes;  -- esperado: 8
--   SELECT count(*) FROM memoria.projetos;  -- esperado: 23
--   SELECT count(*) FROM memoria.tarefas;   -- esperado: 6
--   SELECT count(*) FROM memoria.eventos;   -- esperado: 1
