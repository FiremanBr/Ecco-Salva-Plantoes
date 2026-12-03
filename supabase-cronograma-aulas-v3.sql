-- Cronograma de Aulas — v3 (02/12/2026): locais, valor/pagamento, meta do município, matérias do instrutor
-- Executar depois do v2. Pode ser executado mais de uma vez.

-- Configurações gerais (ex.: valor padrão por aula)
create table if not exists public.cronograma_config (
  chave text primary key,
  valor jsonb not null,
  atualizado_em timestamptz not null default now()
);
alter table public.cronograma_config enable row level security;
drop policy if exists cronograma_config_select on public.cronograma_config;
drop policy if exists cronograma_config_admin on public.cronograma_config;
create policy cronograma_config_select on public.cronograma_config for select to authenticated using (public.cronograma_is_member());
create policy cronograma_config_admin on public.cronograma_config for all to authenticated using (public.cronograma_is_admin()) with check (public.cronograma_is_admin());
insert into public.cronograma_config (chave, valor) values ('valor_padrao_aula', '0'::jsonb) on conflict (chave) do nothing;

-- Meta total do município (ex.: 20 aulas), distribuída entre instrutores em cronograma_metas
alter table public.cronograma_municipios add column if not exists meta_total integer check (meta_total is null or meta_total >= 0);

-- Locais (endereços) por município
create table if not exists public.cronograma_locais (
  id uuid primary key default gen_random_uuid(),
  municipio_id uuid not null references public.cronograma_municipios(id) on delete cascade,
  nome text not null,
  endereco text not null default '',
  ativo boolean not null default true,
  criado_em timestamptz not null default now()
);
alter table public.cronograma_locais enable row level security;
drop policy if exists cronograma_locais_select on public.cronograma_locais;
drop policy if exists cronograma_locais_admin on public.cronograma_locais;
create policy cronograma_locais_select on public.cronograma_locais for select to authenticated using (public.cronograma_is_member());
create policy cronograma_locais_admin on public.cronograma_locais for all to authenticated using (public.cronograma_is_admin()) with check (public.cronograma_is_admin());

-- Matérias que cada instrutor ministra
create table if not exists public.cronograma_profissional_materias (
  profissional_id uuid not null references public.cronograma_profissionais(id) on delete cascade,
  materia_id uuid not null references public.cronograma_materias(id) on delete cascade,
  criado_em timestamptz not null default now(),
  primary key (profissional_id, materia_id)
);
alter table public.cronograma_profissional_materias enable row level security;
drop policy if exists cronograma_prof_materias_select on public.cronograma_profissional_materias;
drop policy if exists cronograma_prof_materias_admin on public.cronograma_profissional_materias;
create policy cronograma_prof_materias_select on public.cronograma_profissional_materias for select to authenticated using (public.cronograma_is_member());
create policy cronograma_prof_materias_admin on public.cronograma_profissional_materias for all to authenticated using (public.cronograma_is_admin()) with check (public.cronograma_is_admin());

-- Aula: local, valor e pagamento
alter table public.cronograma_aulas add column if not exists local_id uuid references public.cronograma_locais(id) on delete set null;
alter table public.cronograma_aulas add column if not exists valor numeric(10,2) not null default 0 check (valor >= 0);
alter table public.cronograma_aulas add column if not exists pago boolean not null default false;
alter table public.cronograma_aulas add column if not exists pago_em date;

-- Só administrador altera valor e pagamento
create or replace function public.cronograma_protege_pagamento()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if public.cronograma_is_admin() then
    if new.pago and not coalesce(old.pago,false) and new.pago_em is null then new.pago_em := current_date; end if;
    if not new.pago then new.pago_em := null; end if;
    return new;
  end if;
  new.valor := old.valor; new.pago := old.pago; new.pago_em := old.pago_em;
  return new;
end $$;
drop trigger if exists cronograma_aulas_pagamento on public.cronograma_aulas;
create trigger cronograma_aulas_pagamento before update on public.cronograma_aulas for each row execute function public.cronograma_protege_pagamento();

-- A soma das metas dos instrutores não pode passar da meta total do município
create or replace function public.cronograma_confere_meta_municipio()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_total integer; v_soma integer;
begin
  select meta_total into v_total from public.cronograma_municipios where id = new.municipio_id;
  if v_total is null then return new; end if;
  select coalesce(sum(total_aulas),0) into v_soma from public.cronograma_metas where municipio_id = new.municipio_id and id <> new.id;
  if v_soma + new.total_aulas > v_total then
    raise exception 'CRONOGRAMA_META_MUNICIPIO: a meta do município é % aula(s) e já há % distribuída(s) para outros instrutores.', v_total, v_soma;
  end if;
  return new;
end $$;
drop trigger if exists cronograma_metas_municipio on public.cronograma_metas;
create trigger cronograma_metas_municipio before insert or update on public.cronograma_metas for each row execute function public.cronograma_confere_meta_municipio();

do $$
declare t text;
begin
  foreach t in array array['cronograma_config','cronograma_locais','cronograma_profissional_materias'] loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
