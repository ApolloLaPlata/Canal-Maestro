-- =====================================================================
-- Memória Central Compartilhada — schema.sql
-- Versão 0.2.0 — 2026-12-06 (v0.1.0 + funcoes_secundarias, Canal v0.3.0)
-- Desenho: ~/workspace/your_files/canal-maestro/MEMORIA_CENTRAL.md (§2 e §3)
--
-- Projeto Supabase: telemetria existente do V5 Apollo
-- (ref xjrrwofpfgrofnroqdri), com um esquema NOVO chamado `memoria`,
-- separado do esquema de telemetria que já existe no projeto.
-- Decisão do Apollo em 2026-12-06 02:31 -05.
--
-- COMO EXECUTAR (quem roda: o Apollo, ou o agente dele com acesso ao
-- Supabase — o maestro não tem escrita no Supabase):
--   1. No SQL Editor do Supabase, no projeto de telemetria, rodar
--      este arquivo PRIMEIRO.
--   2. Depois rodar `seed.sql` (que insere as 22 contas, as decisões,
--      os projetos e as tarefas iniciais).
--   3. Rodar como o papel postgres / service_role: as políticas RLS
--      abaixo não bloqueiam esse papel, então o seed entra sem erro.
--
-- SEGURANÇA: este arquivo só cria ESTRUTURA. Não há nenhum valor de
-- chave, token ou senha aqui — e nunca deve haver. Credencial vai só
-- pelo cofre seguro, nunca para a memória (§1.2 do desenho).
--
-- NOTA SOBRE AS CHAVES ESTRANGEIRAS: `tarefas.responsavel` e
-- `eventos.conta_id` são texto SEM chave estrangeira de propósito:
-- elas aceitam os valores `maestro` e `apollo`, que não são linhas
-- da tabela `contas` (o maestro se registra sozinho no canal e não
-- está em `contas.txt`). Uma FK aqui quebraria esses valores
-- legítimos. A regra "uma linha tem um dono" (§3.1) é aplicada pelo
-- cliente leve, não pelo banco.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- Esquema novo, separado da telemetria.
-- ---------------------------------------------------------------------
CREATE SCHEMA IF NOT EXISTS memoria;

-- ---------------------------------------------------------------------
-- Papéis usados pelas políticas RLS (§3.3 do desenho).
-- São papéis sem login, só para separar quem lê de quem escreve.
-- Criados de forma idempotente (não dá erro se já existirem).
-- O Apollo (ou o agente dele) depois associa cada conta ao papel
-- `memoria_leitor` e o maestro ao papel `memoria_maestro`.
-- ---------------------------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'memoria_leitor') THEN
        CREATE ROLE memoria_leitor NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'memoria_maestro') THEN
        CREATE ROLE memoria_maestro NOLOGIN;
    END IF;
END
$$;

GRANT USAGE ON SCHEMA memoria TO memoria_leitor, memoria_maestro;

-- ---------------------------------------------------------------------
-- Função utilitária: mantém `atualizado_em` e `versao` (§3.4).
-- `versao` é o contador da versão otimista: cada UPDATE soma 1, e
-- quem atualiza manda `WHERE versao = <a que leu>` — se outra conta
-- atualizou no meio, o UPDATE não afeta nenhuma linha e quem tentou
-- recebe "conflito" e tenta de novo sobre o valor novo.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION memoria.tocar_linha()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.atualizado_em := now();
    NEW.versao := OLD.versao + 1;
    RETURN NEW;
END;
$$;

-- `contas` não tem `versao`, então usa só o `atualizado_em`.
CREATE OR REPLACE FUNCTION memoria.tocar_atualizado()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.atualizado_em := now();
    RETURN NEW;
END;
$$;

-- =====================================================================
-- `contas` — quem é cada conta (§2.1 do desenho)
-- Fonte: central-de-comando.md e deploy/contas.txt. As contas com X
-- vermelho (Evanildo, LA PLATA Lanches, Neuza) NÃO entram aqui.
-- =====================================================================
CREATE TABLE IF NOT EXISTS memoria.contas (
    conta_id     text PRIMARY KEY,  -- o mesmo CONTA_ID do canal; não é login nem senha
    nome_perfil  text NOT NULL,     -- nome do perfil no Chrome do Apollo
    cor          text NOT NULL CHECK (cor IN ('verde', 'amarelo', 'rosa', 'amarelo+rosa')),
    funcao       text NOT NULL,     -- a função NATIVA, uma só (ex.: "Canal de notícias")
    -- funcoes_secundarias (v0.2.0, Canal v0.3.0): as funções que a conta
    -- incorpora ALÉM da nativa, para ajudar na manutenção do ecossistema
    -- (sites, blogs, canais, redes sociais). São várias por conta,
    -- decididas pelo Apollo; o maestro só sugere. Começa vazio para
    -- todas. Especialidades propostas para o futuro, ainda sem atribuir
    -- a ninguém: manutenção de código e cibersegurança. Ver
    -- MEMORIA_CENTRAL.md §2.1 e DESENHO.md §12.2.
    funcoes_secundarias text[] NOT NULL DEFAULT '{}',
    tipo         text NOT NULL CHECK (tipo IN ('canal', 'site', 'site+suporte', 'suporte', 'infra')),
    ativa        boolean NOT NULL DEFAULT true,
    proxy_id     text,              -- qual proxy Webshare é o dela (nulo até o Apollo decidir)
    responsavel  text NOT NULL DEFAULT 'maestro',
    observacao   text,
    criado_em    timestamptz NOT NULL DEFAULT now(),
    atualizado_em timestamptz NOT NULL DEFAULT now()
);

-- Se a tabela já existia da v0.1.0 (sem a coluna), o ALTER acrescenta.
-- CREATE TABLE IF NOT EXISTS não acrescenta coluna em tabela existente,
-- por isso o ALTER é necessário e é idempotente: roda sem erro se a
-- coluna já existir. Rodar schema.sql de novo é seguro.
ALTER TABLE memoria.contas
    ADD COLUMN IF NOT EXISTS funcoes_secundarias text[] NOT NULL DEFAULT '{}';

DROP TRIGGER IF EXISTS trg_contas_tocar ON memoria.contas;
CREATE TRIGGER trg_contas_tocar
    BEFORE UPDATE ON memoria.contas
    FOR EACH ROW EXECUTE FUNCTION memoria.tocar_atualizado();

-- =====================================================================
-- `decisoes` — o que o Apollo decidiu (§2.1 e §3.3 do desenho)
-- Só o maestro insere. Uma decisão nunca é apagada nem editada no
-- lugar: se o Apollo mudar de ideia, registra-se uma decisão nova com
-- `substitui_id` apontando para a anterior. Por isso esta tabela NÃO
-- tem política de UPDATE nem de DELETE: com RLS ligado e sem essas
-- políticas, UPDATE e DELETE são negados para todo mundo, inclusive
-- para o maestro. O trigger de `versao` também não existe aqui, de
-- propósito — decisão não tem versão, tem sucessora.
-- =====================================================================
CREATE TABLE IF NOT EXISTS memoria.decisoes (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    data           timestamptz NOT NULL,  -- quando o Apollo decidiu
    titulo         text NOT NULL,
    texto          text NOT NULL,         -- a decisão, com as palavras dele quando houver
    escopo         text NOT NULL,         -- infra, rede, pixdrop, goldrmt, canal, ...
    substitui_id   uuid REFERENCES memoria.decisoes (id),
    registrado_por text NOT NULL DEFAULT 'maestro',  -- sempre `maestro`
    fonte          text NOT NULL,         -- chat do Apollo, print, áudio
    criado_em      timestamptz NOT NULL DEFAULT now(),
    atualizado_em  timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_decisoes_escopo_data
    ON memoria.decisoes (escopo, data DESC);
CREATE INDEX IF NOT EXISTS idx_decisoes_substitui
    ON memoria.decisoes (substitui_id);

-- =====================================================================
-- `projetos` — o estado de cada projeto (§2.1 do desenho)
-- `conta_id` nulo = projeto do maestro (ex.: infra, canal-maestro).
-- =====================================================================
CREATE TABLE IF NOT EXISTS memoria.projetos (
    projeto_id   text PRIMARY KEY,  -- v5apollo, pixdrop, goldrmt, descarga-news, infra, ...
    nome         text NOT NULL,
    tipo         text NOT NULL CHECK (tipo IN ('site', 'canal', 'infra', 'software')),
    estado       text NOT NULL CHECK (estado IN ('no-ar', 'em-lancamento', 'parado', 'em-construcao', 'com-problema')),
    conta_id     text REFERENCES memoria.contas (conta_id),
    proximo_passo text NOT NULL,
    bloqueado_por text,             -- o que bloqueia, se houver
    versao       integer NOT NULL DEFAULT 1,
    criado_em    timestamptz NOT NULL DEFAULT now(),
    atualizado_em timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_projetos_conta_estado
    ON memoria.projetos (conta_id, estado);

-- Trigger: cada UPDATE soma 1 em `versao` e renova `atualizado_em`.
DROP TRIGGER IF EXISTS trg_projetos_tocar ON memoria.projetos;
CREATE TRIGGER trg_projetos_tocar
    BEFORE UPDATE ON memoria.projetos
    FOR EACH ROW EXECUTE FUNCTION memoria.tocar_linha();

-- =====================================================================
-- `tarefas` — o que tem que ser feito, por quem, e o estado (§2.1)
-- `responsavel` é texto sem FK de propósito (ver nota no topo):
-- aceita um CONTA_ID ou `maestro`. `reivindicado_em` é o claim
-- (§3.4): se a conta não concluir nem atualizar em 60 minutos, o
-- claim expira e a tarefa volta a `pendente`.
-- =====================================================================
CREATE TABLE IF NOT EXISTS memoria.tarefas (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    titulo          text NOT NULL,
    descricao       text NOT NULL,
    projeto_id      text NOT NULL REFERENCES memoria.projetos (projeto_id),
    responsavel     text NOT NULL,  -- CONTA_ID da conta que executa, ou `maestro`
    estado          text NOT NULL DEFAULT 'pendente'
                    CHECK (estado IN ('pendente', 'em-andamento', 'concluida', 'bloqueada', 'cancelada')),
    prioridade      text NOT NULL DEFAULT 'normal'
                    CHECK (prioridade IN ('baixa', 'normal', 'alta', 'urgente')),
    reivindicado_em timestamptz,
    prazo           timestamptz,
    resultado       text,           -- o que saiu, com o link do arquivo na Oracle
    versao          integer NOT NULL DEFAULT 1,
    criado_em       timestamptz NOT NULL DEFAULT now(),
    atualizado_em   timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_tarefas_projeto_estado
    ON memoria.tarefas (projeto_id, estado);
CREATE INDEX IF NOT EXISTS idx_tarefas_responsavel_estado
    ON memoria.tarefas (responsavel, estado);

DROP TRIGGER IF EXISTS trg_tarefas_tocar ON memoria.tarefas;
CREATE TRIGGER trg_tarefas_tocar
    BEFORE UPDATE ON memoria.tarefas
    FOR EACH ROW EXECUTE FUNCTION memoria.tocar_linha();

-- =====================================================================
-- `eventos` — o registro do que aconteceu (§2.1 do desenho)
-- APPEND-ONLY: nenhuma linha é atualizada nem apagada. Se algo foi
-- registrado errado, registra-se um novo evento corrigindo, com
-- referência ao anterior. Por isso esta tabela NÃO tem política de
-- UPDATE nem de DELETE (negados para todo mundo) e NÃO tem trigger
-- de `versao` nem `atualizado_em` — só `criado_em`.
-- `conta_id` é texto sem FK de propósito (ver nota no topo): aceita
-- um CONTA_ID, `maestro` ou `apollo` (via maestro).
-- =====================================================================
CREATE TABLE IF NOT EXISTS memoria.eventos (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    data         timestamptz NOT NULL DEFAULT now(),
    conta_id     text NOT NULL,  -- quem fez: CONTA_ID, `maestro` ou `apollo`
    tipo         text NOT NULL CHECK (tipo IN ('entrega', 'alerta', 'decisao-registrada', 'erro', 'inicio', 'fim')),
    texto        text NOT NULL,  -- o que aconteceu, em uma ou duas frases
    ref_tipo     text,           -- tarefa, projeto, decisao
    ref_id       text,           -- o id da referência
    link_arquivo text,           -- link para o arquivo na Oracle, se houver
    criado_em    timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_eventos_conta_data
    ON memoria.eventos (conta_id, data DESC);
CREATE INDEX IF NOT EXISTS idx_eventos_ref
    ON memoria.eventos (ref_tipo, ref_id);

-- =====================================================================
-- `arquivos` — o índice dos arquivos na Oracle (§2.1 do desenho)
-- O arquivo em si fica na Oracle; aqui fica só o índice, para
-- qualquer conta achar o que precisa sem perguntar ao maestro.
-- =====================================================================
CREATE TABLE IF NOT EXISTS memoria.arquivos (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    caminho       text NOT NULL,  -- caminho no compartilhado da Oracle
    tipo          text NOT NULL CHECK (tipo IN ('documento', 'relatorio', 'roteiro', 'codigo', 'lista', 'video', 'imagem', 'outro')),
    projeto_id    text NOT NULL REFERENCES memoria.projetos (projeto_id),
    conta_id      text REFERENCES memoria.contas (conta_id),
    descricao     text NOT NULL,
    tamanho_bytes bigint,
    criado_em     timestamptz NOT NULL DEFAULT now(),
    atualizado_em timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_arquivos_projeto
    ON memoria.arquivos (projeto_id);

-- =====================================================================
-- RLS — Row Level Security (§3 do desenho)
-- Ligado em todas as tabelas. Regras:
--   * Leitura (SELECT): todo mundo lê o que é compartilhado
--     (memoria_leitor, memoria_maestro e os papéis do Supabase).
--   * `decisoes`: só o maestro insere; sem UPDATE/DELETE para ninguém.
--   * `eventos`: todo mundo insere; sem UPDATE/DELETE para ninguém
--     (append-only).
--   * `contas`, `projetos`, `tarefas`, `arquivos`: só o maestro
--     insere, atualiza e apaga. A regra fina "uma linha tem um dono"
--     (§3.1 — cada conta só mexe nas suas linhas) é aplicada pelo
--     cliente leve, que identifica a conta chamadora; o banco aqui
--     separa maestro de leitor.
--   * O papel postgres / service_role passa por cima do RLS no
--     Supabase, então o seed.sql roda sem erro quando executado por
--     ele. Se o seed for rodado por outro papel, rode como maestro.
-- =====================================================================
ALTER TABLE memoria.contas    ENABLE ROW LEVEL SECURITY;
ALTER TABLE memoria.decisoes  ENABLE ROW LEVEL SECURITY;
ALTER TABLE memoria.projetos  ENABLE ROW LEVEL SECURITY;
ALTER TABLE memoria.tarefas   ENABLE ROW LEVEL SECURITY;
ALTER TABLE memoria.eventos   ENABLE ROW LEVEL SECURITY;
ALTER TABLE memoria.arquivos  ENABLE ROW LEVEL SECURITY;

-- Leitura para todos os papéis que participam da rede.
-- (No Supabase, `anon` e `authenticated` são os papéis da API; os
-- papéis `memoria_leitor` / `memoria_maestro` são os da rede.)
CREATE POLICY p_contas_leitura    ON memoria.contas    FOR SELECT TO anon, authenticated, memoria_leitor, memoria_maestro USING (true);
CREATE POLICY p_decisoes_leitura  ON memoria.decisoes  FOR SELECT TO anon, authenticated, memoria_leitor, memoria_maestro USING (true);
CREATE POLICY p_projetos_leitura  ON memoria.projetos  FOR SELECT TO anon, authenticated, memoria_leitor, memoria_maestro USING (true);
CREATE POLICY p_tarefas_leitura   ON memoria.tarefas   FOR SELECT TO anon, authenticated, memoria_leitor, memoria_maestro USING (true);
CREATE POLICY p_eventos_leitura   ON memoria.eventos   FOR SELECT TO anon, authenticated, memoria_leitor, memoria_maestro USING (true);
CREATE POLICY p_arquivos_leitura  ON memoria.arquivos  FOR SELECT TO anon, authenticated, memoria_leitor, memoria_maestro USING (true);

-- Escrita do maestro (cadastro, decisões, tarefas, projetos, arquivos).
CREATE POLICY p_contas_escrita_maestro   ON memoria.contas    FOR ALL TO memoria_maestro USING (true) WITH CHECK (true);
CREATE POLICY p_decisoes_insere_maestro  ON memoria.decisoes  FOR INSERT TO memoria_maestro WITH CHECK (registrado_por = 'maestro');
CREATE POLICY p_projetos_escrita_maestro ON memoria.projetos  FOR ALL TO memoria_maestro USING (true) WITH CHECK (true);
CREATE POLICY p_tarefas_escrita_maestro  ON memoria.tarefas   FOR ALL TO memoria_maestro USING (true) WITH CHECK (true);
CREATE POLICY p_arquivos_escrita_maestro ON memoria.arquivos  FOR ALL TO memoria_maestro USING (true) WITH CHECK (true);

-- Eventos: qualquer conta insere (append-only). Sem UPDATE/DELETE.
CREATE POLICY p_eventos_insere ON memoria.eventos FOR INSERT TO anon, authenticated, memoria_leitor, memoria_maestro WITH CHECK (true);

-- Permissões de objeto (o RLS cuida da linha; o GRANT cuida da tabela).
GRANT SELECT ON ALL TABLES IN SCHEMA memoria TO anon, authenticated, memoria_leitor;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA memoria TO memoria_maestro;
GRANT INSERT ON memoria.eventos TO anon, authenticated, memoria_leitor;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA memoria TO anon, authenticated, memoria_leitor, memoria_maestro;

COMMIT;

-- Fim do schema.sql. Próximo passo: rodar seed.sql no mesmo projeto.
