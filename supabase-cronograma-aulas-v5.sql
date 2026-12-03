-- Cronograma de Aulas — v5 (03/12/2026): acesso do instrutor, fotos/participantes, aviso enviado, regra de aula futura
-- Executar depois do v4. Pode ser executado mais de uma vez.

-- 1) Novo papel "instrutor" (vê só as próprias aulas)
alter table public.cronograma_membros drop constraint if exists cronograma_membros_papel_check;
alter table public.cronograma_membros add constraint cronograma_membros_papel_check check (papel in ('admin','equipe','instrutor'));

create or replace function public.cronograma_is_staff()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.cronograma_membros m
                 where m.email = lower(coalesce(auth.jwt()->>'email','')) and m.ativo and m.papel in ('admin','equipe'));
$$;
create or replace function public.cronograma_my_prof_ids()
returns setof uuid language sql stable security definer set search_path = public, pg_temp as $$
  select p.id from public.cronograma_profissionais p
  where public.cronograma_is_member() and coalesce(p.email,'') <> ''
    and lower(p.email) = lower(coalesce(auth.jwt()->>'email',''));
$$;

-- 2) Novas colunas da aula
alter table public.cronograma_aulas add column if not exists participantes integer check (participantes is null or participantes >= 0);
alter table public.cronograma_aulas add column if not exists fotos text[] not null default '{}';
alter table public.cronograma_aulas add column if not exists aviso_em timestamptz;

-- 3) Leitura: equipe/admin veem tudo; instrutor só o que é dele
drop policy if exists cronograma_profissionais_member_select on public.cronograma_profissionais;
create policy cronograma_profissionais_member_select on public.cronograma_profissionais for select to authenticated
  using (public.cronograma_is_staff() or id in (select public.cronograma_my_prof_ids()));
drop policy if exists cronograma_metas_member_select on public.cronograma_metas;
create policy cronograma_metas_member_select on public.cronograma_metas for select to authenticated
  using (public.cronograma_is_staff() or profissional_id in (select public.cronograma_my_prof_ids()));
drop policy if exists cronograma_aulas_member_select on public.cronograma_aulas;
create policy cronograma_aulas_member_select on public.cronograma_aulas for select to authenticated
  using (public.cronograma_is_staff() or profissional_id in (select public.cronograma_my_prof_ids()));
drop policy if exists cronograma_aula_conteudos_member_select on public.cronograma_aula_conteudos;
create policy cronograma_aula_conteudos_member_select on public.cronograma_aula_conteudos for select to authenticated
  using (public.cronograma_is_staff() or public.cronograma_can_edit_aula(aula_id));
drop policy if exists cronograma_reunioes_member_select on public.cronograma_reunioes;
create policy cronograma_reunioes_member_select on public.cronograma_reunioes for select to authenticated
  using (public.cronograma_is_staff());
drop policy if exists cronograma_config_select on public.cronograma_config;
create policy cronograma_config_select on public.cronograma_config for select to authenticated
  using (public.cronograma_is_staff());

-- 4) Escrita: criar aulas/reuniões e mexer na lista de conteúdos é só da equipe
drop policy if exists cronograma_aulas_member_insert on public.cronograma_aulas;
create policy cronograma_aulas_member_insert on public.cronograma_aulas for insert to authenticated
  with check (public.cronograma_is_staff() and lower(criado_por) = lower(coalesce(auth.jwt()->>'email','')));
drop policy if exists cronograma_aula_conteudos_member_insert on public.cronograma_aula_conteudos;
create policy cronograma_aula_conteudos_member_insert on public.cronograma_aula_conteudos for insert to authenticated
  with check (public.cronograma_is_staff() and public.cronograma_can_edit_aula(aula_id));
drop policy if exists cronograma_aula_conteudos_member_delete on public.cronograma_aula_conteudos;
create policy cronograma_aula_conteudos_member_delete on public.cronograma_aula_conteudos for delete to authenticated
  using (public.cronograma_is_staff() and public.cronograma_can_edit_aula(aula_id));
drop policy if exists cronograma_reunioes_member_insert on public.cronograma_reunioes;
create policy cronograma_reunioes_member_insert on public.cronograma_reunioes for insert to authenticated
  with check (public.cronograma_is_staff() and lower(criado_por) = lower(coalesce(auth.jwt()->>'email','')));
drop policy if exists cronograma_reunioes_member_update on public.cronograma_reunioes;
create policy cronograma_reunioes_member_update on public.cronograma_reunioes for update to authenticated
  using (public.cronograma_is_staff() and (public.cronograma_is_admin() or lower(coalesce(criado_por,'')) = lower(coalesce(auth.jwt()->>'email',''))))
  with check (public.cronograma_is_staff());

-- 5) Regras da aula: não pode ser marcada como ministrada antes de começar;
--    o instrutor só registra a execução (não muda data, horário, local etc.)
create or replace function public.cronograma_aula_regras()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.status = 'ministrada' and old.status <> 'ministrada'
     and (new.data_aula + new.hora_inicio) > (now() at time zone 'America/Sao_Paulo') then
    raise exception 'CRONOGRAMA_AULA_FUTURA: a aula ainda não começou.';
  end if;
  if not public.cronograma_is_staff() then
    new.profissional_id := old.profissional_id; new.municipio_id := old.municipio_id; new.materia_id := old.materia_id;
    new.local_id := old.local_id; new.data_aula := old.data_aula; new.hora_inicio := old.hora_inicio; new.hora_fim := old.hora_fim;
    new.titulo := old.titulo; new.aviso_em := old.aviso_em;
    if old.status = 'cancelada' or new.status not in ('agendada','ministrada') then new.status := old.status; end if;
  end if;
  return new;
end $$;
drop trigger if exists cronograma_aulas_regras on public.cronograma_aulas;
create trigger cronograma_aulas_regras before update on public.cronograma_aulas for each row execute function public.cronograma_aula_regras();

-- 6) Fotos das aulas (bucket privado; pasta = id da aula)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('cronograma-fotos','cronograma-fotos', false, 10485760, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;
create or replace function public.cronograma_foto_aula(p_name text)
returns uuid language plpgsql immutable as $$
begin
  return split_part(p_name,'/',1)::uuid;
exception when others then return null;
end $$;
drop policy if exists cronograma_fotos_select on storage.objects;
create policy cronograma_fotos_select on storage.objects for select to authenticated
  using (bucket_id = 'cronograma-fotos' and (public.cronograma_is_staff() or public.cronograma_can_edit_aula(public.cronograma_foto_aula(name))));
drop policy if exists cronograma_fotos_insert on storage.objects;
create policy cronograma_fotos_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'cronograma-fotos' and public.cronograma_can_edit_aula(public.cronograma_foto_aula(name)));
drop policy if exists cronograma_fotos_delete on storage.objects;
create policy cronograma_fotos_delete on storage.objects for delete to authenticated
  using (bucket_id = 'cronograma-fotos' and (public.cronograma_is_admin() or public.cronograma_can_edit_aula(public.cronograma_foto_aula(name))));

-- 7) Funções internas não precisam ser chamadas por visitantes sem login
revoke execute on function public.cronograma_confere_meta(), public.cronograma_confere_meta_municipio(), public.cronograma_protege_autoria(),
  public.cronograma_protege_pagamento(), public.cronograma_protege_ultimo_admin(), public.cronograma_aula_regras() from public, anon, authenticated;
revoke execute on function public.cronograma_can_edit_aula(uuid), public.cronograma_is_admin(), public.cronograma_is_member(),
  public.cronograma_is_staff(), public.cronograma_my_prof_ids() from public, anon;
grant execute on function public.cronograma_can_edit_aula(uuid), public.cronograma_is_admin(), public.cronograma_is_member(),
  public.cronograma_is_staff(), public.cronograma_my_prof_ids() to authenticated;

-- 8) Nome do município sem ponto final
update public.cronograma_municipios set nome = rtrim(nome, '.') where nome like '%.';
