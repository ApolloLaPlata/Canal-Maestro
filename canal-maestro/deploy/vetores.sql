-- Memória vetorial na nuvem — o Obsidian da rede (camada vetorial)
-- Roda DEPOIS de schema.sql, no SQL Editor do projeto de telemetria
-- (xjrrwofpfgrofnroqdri), como postgres/service_role.
-- Requer a extensão pgvector (o Supabase já traz; se não estiver ativa,
-- a primeira linha habilita). Não contém nenhum segredo.
--
-- Modelo de embedding: UM só para a rede inteira, dimensão 1536.
-- O modelo exato (ex.: text-embedding-3-small) é decisão do Apollo quando
-- houver chave disponível. O maestro gera os vetores quando a conta não puder.

create extension if not exists vector;

-- Notas: cada memória é uma nota, como no Obsidian.
-- conteudo é o Markdown da nota; links são os [[links]] para outras notas.
create table if not exists memoria.notas (
  id          uuid primary key default gen_random_uuid(),
  conta_id    text not null,
  tipo        text not null check (tipo in ('fato','decisao','projeto','tarefa','nota')),
  titulo      text not null,
  conteudo    text not null,
  links       text[] not null default '{}',
  criado_em   timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
create index if not exists notas_conta_idx on memoria.notas (conta_id);
create index if not exists notas_tipo_idx on memoria.notas (tipo);
create index if not exists notas_conteudo_fts_idx
  on memoria.notas using gin (to_tsvector('portuguese', conteudo));

-- Vetores: um vetor por nota (dimensão 1536, um modelo só para a rede).
create table if not exists memoria.vetores (
  nota_id    uuid primary key references memoria.notas (id) on delete cascade,
  embedding  vector(1536) not null,
  modelo     text not null,
  gerado_em  timestamptz not null default now()
);

-- Busca semântica: devolve as notas mais próximas do vetor da pergunta.
create or replace function memoria.busca_semantica(
  pergunta vector(1536),
  limite int default 10
)
returns table (
  nota_id uuid,
  titulo text,
  conteudo text,
  distancia double precision
)
language sql stable as $$
  select n.id, n.titulo, n.conteudo, v.embedding <=> pergunta as distancia
  from memoria.notas n
  join memoria.vetores v on v.nota_id = n.id
  order by v.embedding <=> pergunta
  limit limite;
$$;

-- Busca por texto (português), sem vetor.
create or replace function memoria.busca_texto(
  termo text,
  limite int default 10
)
returns table (
  nota_id uuid,
  titulo text,
  conteudo text
)
language sql stable as $$
  select n.id, n.titulo, n.conteudo
  from memoria.notas n
  where to_tsvector('portuguese', n.conteudo) @@ plainto_tsquery('portuguese', termo)
  order by ts_rank(to_tsvector('portuguese', n.conteudo), plainto_tsquery('portuguese', termo)) desc
  limit limite;
$$;

-- O índice de vetor (ivfflat) só vale a pena depois de ter notas suficientes;
-- criar quando houver pelo menos 100 vetores:
-- create index vetores_embedding_idx on memoria.vetores
--   using ivfflat (embedding vector_cosine_ops) with (lists = 10);
