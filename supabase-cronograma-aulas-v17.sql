-- Cronograma de Aulas — v17 (16/12/2026): quem pode ver cada reunião
-- O aluno vê a agenda do município + as reuniões/eventos liberados. Reunião da coordenação fica fora da página dele.
-- O filtro é feito aqui no banco: o que é só da coordenação nem chega ao navegador do aluno.
-- Padrão = false (só coordenação). Participantes, observações, histórico e arquivos nunca são enviados ao aluno.
alter table public.cronograma_reunioes add column if not exists visivel_aluno boolean not null default false;
comment on column public.cronograma_reunioes.visivel_aluno is 'true = aparece na página do aluno; false (padrão) = só coordenação';

create or replace function public.cronograma_portal_dados(p_municipio uuid)
returns json language sql stable security definer set search_path to 'public', 'pg_temp' as $function$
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
    'reunioes', (select coalesce(json_agg(json_build_object(
                 'data', r.data_reuniao, 'inicio', to_char(r.hora_inicio,'HH24:MI'), 'fim', to_char(r.hora_fim,'HH24:MI'),
                 'status', r.status, 'titulo', r.titulo, 'local', r.local)
               order by r.data_reuniao, r.hora_inicio), '[]'::json)
              from public.cronograma_reunioes r
              where r.visivel_aluno and r.status <> 'cancelada'),
    'materias', (select coalesce(json_agg(json_build_object(
                   'nome', mt.nome, 'descricao', mt.descricao,
                   'conteudos', (select coalesce(json_agg(json_build_object('titulo', c.titulo, 'descricao', c.descricao) order by c.ordem, c.titulo), '[]'::json)
                                   from public.cronograma_conteudos c where c.materia_id = mt.id and c.ativo))
                 order by mt.nome), '[]'::json)
                 from public.cronograma_materias mt where mt.ativo))
  from public.cronograma_municipios m where m.id = p_municipio and m.ativo;
$function$;
revoke execute on function public.cronograma_portal_dados(uuid) from public, anon, authenticated;
