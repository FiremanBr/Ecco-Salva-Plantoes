-- Cronograma de Aulas — v8 (11/12/2026): perfil "aluno" com login (vê só a agenda do município dele)
-- Executar depois do v7. Pode ser executado mais de uma vez.
-- "equipe" continua aceito no banco por compatibilidade, mas some da tela.

alter table public.cronograma_membros drop constraint if exists cronograma_membros_papel_check;
alter table public.cronograma_membros add constraint cronograma_membros_papel_check check (papel in ('admin','equipe','instrutor','aluno'));
alter table public.cronograma_membros add column if not exists municipio_id uuid references public.cronograma_municipios(id) on delete set null;

-- Dados do portal por município (uso interno)
create or replace function public.cronograma_portal_dados(p_municipio uuid)
returns json language sql stable security definer set search_path = public, pg_temp as $$
  select json_build_object(
    'municipio', m.nome,
    'aulas', (select coalesce(json_agg(json_build_object(
                 'data', a.data_aula, 'inicio', to_char(a.hora_inicio,'HH24:MI'), 'fim', to_char(a.hora_fim,'HH24:MI'),
                 'status', a.status, 'instrutor', p.nome, 'materia', mt.nome, 'titulo', a.titulo,
                 'local', lo.nome, 'endereco', lo.endereco,
                 'conteudos', (select coalesce(json_agg(ac.titulo_snapshot order by ac.criado_em), '[]'::json)
                                 from public.cronograma_aula_conteudos ac where ac.aula_id = a.id))
               order by a.data_aula, a.hora_inicio), '[]'::json)
              from public.cronograma_aulas a
              join public.cronograma_profissionais p on p.id = a.profissional_id
              left join public.cronograma_materias mt on mt.id = a.materia_id
              left join public.cronograma_locais lo on lo.id = a.local_id
              where a.municipio_id = m.id and a.status <> 'cancelada'),
    'materias', (select coalesce(json_agg(json_build_object(
                   'nome', mt.nome, 'descricao', mt.descricao,
                   'conteudos', (select coalesce(json_agg(json_build_object('titulo', c.titulo, 'descricao', c.descricao) order by c.ordem, c.titulo), '[]'::json)
                                   from public.cronograma_conteudos c where c.materia_id = mt.id and c.ativo))
                 order by mt.nome), '[]'::json)
                 from public.cronograma_materias mt where mt.ativo))
  from public.cronograma_municipios m where m.id = p_municipio and m.ativo;
$$;
revoke execute on function public.cronograma_portal_dados(uuid) from public, anon, authenticated;

-- Link sem login (v7) passa a usar a função comum
create or replace function public.cronograma_portal_aluno(p_token text)
returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare mid uuid;
begin
  if p_token is null or length(p_token) < 20 then return null; end if;
  select id into mid from public.cronograma_municipios where link_aluno = p_token and ativo;
  if mid is null then return null; end if;
  return public.cronograma_portal_dados(mid);
end $$;
revoke execute on function public.cronograma_portal_aluno(text) from public;
grant execute on function public.cronograma_portal_aluno(text) to anon, authenticated;

-- Aluno com login: agenda do município do próprio cadastro
create or replace function public.cronograma_portal_meu()
returns json language sql stable security definer set search_path = public, pg_temp as $$
  select public.cronograma_portal_dados(m.municipio_id)
  from public.cronograma_membros m
  where m.email = lower(coalesce(auth.jwt()->>'email','')) and m.ativo and m.papel = 'aluno' and m.municipio_id is not null;
$$;
revoke execute on function public.cronograma_portal_meu() from public, anon;
grant execute on function public.cronograma_portal_meu() to authenticated;
