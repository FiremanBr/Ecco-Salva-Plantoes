-- Cronograma de Aulas — v11 (11/12/2026): várias matérias por instrutor no município
alter table public.cronograma_metas add column if not exists materia_ids uuid[] not null default '{}';
update public.cronograma_metas set materia_ids = array[materia_id] where materia_id is not null and coalesce(array_length(materia_ids,1),0) = 0;
-- materia_id continua preenchido com a primeira matéria (compatibilidade).
