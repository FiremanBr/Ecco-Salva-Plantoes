-- Cronograma de Aulas — v10 (11/12/2026): manual do curso dividido em tópicos
-- Executar depois do v9. Pode ser executado mais de uma vez.
-- O administrador envia o manual (Word ou PDF); a página divide em tópicos.
-- Alunos (link do município), instrutores e administradores leem tópico por tópico.

create table if not exists public.cronograma_manuais (
  id uuid primary key default gen_random_uuid(),
  titulo text not null,
  tipo text not null check (tipo in ('pdf','docx')),
  arquivo text,              -- caminho no bucket público cronograma-manuais
  ativo boolean not null default true,
  criado_por text,
  criado_em timestamptz not null default now()
);
create table if not exists public.cronograma_manual_topicos (
  id uuid primary key default gen_random_uuid(),
  manual_id uuid not null references public.cronograma_manuais(id) on delete cascade,
  ordem integer not null,
  nivel integer not null default 1,
  titulo text not null,
  html text,                 -- Word: conteúdo do tópico
  pagina_ini integer,        -- PDF: páginas do tópico
  pagina_fim integer
);
create index if not exists cronograma_manual_topicos_manual on public.cronograma_manual_topicos (manual_id, ordem);

alter table public.cronograma_manuais enable row level security;
alter table public.cronograma_manual_topicos enable row level security;
drop policy if exists cronograma_manuais_select on public.cronograma_manuais;
create policy cronograma_manuais_select on public.cronograma_manuais for select to authenticated using (public.cronograma_is_member());
drop policy if exists cronograma_manuais_admin on public.cronograma_manuais;
create policy cronograma_manuais_admin on public.cronograma_manuais for all to authenticated using (public.cronograma_is_admin()) with check (public.cronograma_is_admin());
drop policy if exists cronograma_manual_topicos_select on public.cronograma_manual_topicos;
create policy cronograma_manual_topicos_select on public.cronograma_manual_topicos for select to authenticated using (public.cronograma_is_member());
drop policy if exists cronograma_manual_topicos_admin on public.cronograma_manual_topicos;
create policy cronograma_manual_topicos_admin on public.cronograma_manual_topicos for all to authenticated using (public.cronograma_is_admin()) with check (public.cronograma_is_admin());

-- Arquivo original do manual: leitura pública (o PDF é exibido para os alunos sem login)
insert into storage.buckets (id, name, public, file_size_limit)
values ('cronograma-manuais','cronograma-manuais', true, 52428800)
on conflict (id) do update set public = true, file_size_limit = 52428800;
drop policy if exists cronograma_manuais_obj_insert on storage.objects;
create policy cronograma_manuais_obj_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'cronograma-manuais' and public.cronograma_is_admin());
drop policy if exists cronograma_manuais_obj_update on storage.objects;
create policy cronograma_manuais_obj_update on storage.objects for update to authenticated
  using (bucket_id = 'cronograma-manuais' and public.cronograma_is_admin());
drop policy if exists cronograma_manuais_obj_delete on storage.objects;
create policy cronograma_manuais_obj_delete on storage.objects for delete to authenticated
  using (bucket_id = 'cronograma-manuais' and public.cronograma_is_admin());

-- Quem pode ler: quem tem o link dos alunos de um município ativo, ou quem tem login ativo
create or replace function public.cronograma_pode_ler_manual(p_token text)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.cronograma_is_member()
      or (p_token is not null and length(p_token) >= 20
          and exists (select 1 from public.cronograma_municipios where link_aluno = p_token and ativo));
$$;
revoke execute on function public.cronograma_pode_ler_manual(text) from public, anon, authenticated;

-- Lista de manuais ativos com o sumário (sem o conteúdo)
create or replace function public.cronograma_manuais_lista(p_token text default null)
returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.cronograma_pode_ler_manual(p_token) then return null; end if;
  return (select coalesce(json_agg(json_build_object(
            'id', m.id, 'titulo', m.titulo, 'tipo', m.tipo, 'arquivo', m.arquivo,
            'topicos', (select coalesce(json_agg(json_build_object('id', t.id, 'titulo', t.titulo, 'nivel', t.nivel,
                                   'pagina_ini', t.pagina_ini, 'pagina_fim', t.pagina_fim) order by t.ordem), '[]'::json)
                          from public.cronograma_manual_topicos t where t.manual_id = m.id))
          order by m.criado_em), '[]'::json)
          from public.cronograma_manuais m where m.ativo);
end $$;
revoke execute on function public.cronograma_manuais_lista(text) from public;
grant execute on function public.cronograma_manuais_lista(text) to anon, authenticated;

-- Conteúdo de um tópico (Word)
create or replace function public.cronograma_manual_topico(p_topico uuid, p_token text default null)
returns text language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.cronograma_pode_ler_manual(p_token) then return null; end if;
  return (select t.html from public.cronograma_manual_topicos t join public.cronograma_manuais m on m.id = t.manual_id
          where t.id = p_topico and m.ativo);
end $$;
revoke execute on function public.cronograma_manual_topico(uuid, text) from public;
grant execute on function public.cronograma_manual_topico(uuid, text) to anon, authenticated;

-- Correção (11/12): tabelas novas precisam de permissão explícita para a API (sem isso, erro 403)
grant select, insert, update, delete on public.cronograma_manuais, public.cronograma_manual_topicos to authenticated;
revoke all on public.cronograma_manuais, public.cronograma_manual_topicos from anon;
