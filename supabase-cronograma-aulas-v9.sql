-- Cronograma de Aulas — v9 (11/12/2026): municípios onde o instrutor atua
-- Lista vazia = atua em todos os municípios (padrão, inclusive para os cadastros antigos).
alter table public.cronograma_profissionais add column if not exists municipios uuid[] not null default '{}';
