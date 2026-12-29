-- Base vectorial para la base de conocimiento de Ode (Supabase + pgvector)
-- Ejecutar una vez en el SQL Editor del proyecto de Supabase.

create extension if not exists vector;

create table if not exists documents (
  id bigserial primary key,
  content text,          -- trozo de texto (chunk) de una página del sitio
  metadata jsonb,        -- { url, titulo }
  embedding vector(1536) -- text-embedding-3-small
);

-- La tabla no queda expuesta al público: solo la clave secreta (service_role) la usa
alter table documents enable row level security;

create or replace function match_documents (
  query_embedding vector(1536),
  match_count int default null,
  filter jsonb default '{}'
) returns table (id bigint, content text, metadata jsonb, similarity float)
language plpgsql as $$
#variable_conflict use_column
begin
  return query
  select id, content, metadata,
         1 - (documents.embedding <=> query_embedding) as similarity
  from documents
  where metadata @> filter
  order by documents.embedding <=> query_embedding
  limit match_count;
end;
$$;

-- En proyectos nuevos de Supabase hay que dar permisos explícitos a la clave secreta
grant usage on schema public to service_role;
grant all on table public.documents to service_role;
grant usage, select on sequence public.documents_id_seq to service_role;
grant execute on function public.match_documents(vector, int, jsonb) to service_role;
