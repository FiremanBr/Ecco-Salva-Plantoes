-- Cronograma de Aulas — v7 (11/12/2026): link dos alunos por município (sem login)
-- Executar depois do v6. Pode ser executado mais de uma vez.
-- O aluno abre cronograma-aulas.html?turma=<código> e vê só a agenda do município dele
-- e as matérias e conteúdos. Nunca vê valores, pagamentos, telefones ou e-mails.

alter table public.cronograma_municipios add column if not exists link_aluno text;
create unique index if not exists cronograma_municipios_link_aluno on public.cronograma_municipios (link_aluno) where link_aluno is not null;

-- Gera (ou troca, com p_novo = true) o código do link dos alunos. Só administrador.
create or replace function public.cronograma_gerar_link_aluno(p_municipio uuid, p_novo boolean default false)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare t text;
begin
  if not public.cronograma_is_admin() then raise exception 'Somente o administrador gera o link dos alunos.'; end if;
  update public.cronograma_municipios
     set link_aluno = case when p_novo or link_aluno is null then replace(gen_random_uuid()::text,'-','') else link_aluno end
   where id = p_municipio
  returning link_aluno into t;
  if t is null then raise exception 'Município não encontrado.'; end if;
  return t;
end $$;
revoke execute on function public.cronograma_gerar_link_aluno(uuid, boolean) from public, anon;
grant execute on function public.cronograma_gerar_link_aluno(uuid, boolean) to authenticated;

-- Dados do portal do aluno (somente leitura, só campos públicos)
create or replace function public.cronograma_portal_aluno(p_token text)
returns json language plpgsql stable security definer set search_path = public, pg_temp as $$
declare m record;
begin
  if p_token is null or length(p_token) < 20 then return null; end if;
  select id, nome into m from public.cronograma_municipios where link_aluno = p_token and ativo;
  if not found then return null; end if;
  return json_build_object(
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
                 from public.cronograma_materias mt where mt.ativo)
  );
end $$;
revoke execute on function public.cronograma_portal_aluno(text) from public;
grant execute on function public.cronograma_portal_aluno(text) to anon, authenticated;

-- Histórico da reunião aceita qualquer arquivo (PDF, Word, planilha…), até 20 MB
update storage.buckets set file_size_limit = 20971520, allowed_mime_types = null where id = 'cronograma-fotos';
