-- v4 (02/12/2026): matéria e assuntos de cada instrutor por município
alter table public.cronograma_metas add column if not exists materia_id uuid references public.cronograma_materias(id) on delete set null;
alter table public.cronograma_metas add column if not exists conteudo_ids uuid[] not null default '{}';
