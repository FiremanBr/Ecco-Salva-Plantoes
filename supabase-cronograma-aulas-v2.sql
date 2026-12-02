-- Cronograma de Aulas — ajustes v2 (02/12/2026)
-- Executar depois de supabase-cronograma-aulas.sql. Pode ser executado mais de uma vez.

-- 1) Quem pode editar uma aula: administrador, quem criou a aula ou o próprio profissional (e-mail igual ao do cadastro)
create or replace function public.cronograma_can_edit_aula(p_aula uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.cronograma_is_member() and (
    public.cronograma_is_admin() or exists (
      select 1 from public.cronograma_aulas a
      left join public.cronograma_profissionais p on p.id = a.profissional_id
      where a.id = p_aula and (
        lower(coalesce(a.criado_por,'')) = lower(coalesce(auth.jwt()->>'email',''))
        or (coalesce(p.email,'') <> '' and lower(p.email) = lower(coalesce(auth.jwt()->>'email','')))
      )
    )
  );
$$;

drop policy if exists cronograma_aulas_member_update on public.cronograma_aulas;
create policy cronograma_aulas_member_update on public.cronograma_aulas for update to authenticated
  using (public.cronograma_can_edit_aula(id)) with check (public.cronograma_is_member());

-- Conteúdos da aula: inserir, alterar e remover segue a mesma regra da aula (corrige erro ao editar aula com perfil Equipe)
drop policy if exists cronograma_aula_conteudos_member_insert on public.cronograma_aula_conteudos;
drop policy if exists cronograma_aula_conteudos_member_update on public.cronograma_aula_conteudos;
drop policy if exists cronograma_aula_conteudos_admin_delete on public.cronograma_aula_conteudos;
drop policy if exists cronograma_aula_conteudos_member_delete on public.cronograma_aula_conteudos;
create policy cronograma_aula_conteudos_member_insert on public.cronograma_aula_conteudos for insert to authenticated
  with check (public.cronograma_can_edit_aula(aula_id));
create policy cronograma_aula_conteudos_member_update on public.cronograma_aula_conteudos for update to authenticated
  using (public.cronograma_can_edit_aula(aula_id)) with check (public.cronograma_can_edit_aula(aula_id));
create policy cronograma_aula_conteudos_member_delete on public.cronograma_aula_conteudos for delete to authenticated
  using (public.cronograma_can_edit_aula(aula_id));

-- Reuniões: alterar só administrador ou quem criou
drop policy if exists cronograma_reunioes_member_update on public.cronograma_reunioes;
create policy cronograma_reunioes_member_update on public.cronograma_reunioes for update to authenticated
  using (public.cronograma_is_member() and (public.cronograma_is_admin() or lower(coalesce(criado_por,'')) = lower(coalesce(auth.jwt()->>'email',''))))
  with check (public.cronograma_is_member());

-- "Criado por" não pode ser trocado por quem não é administrador; "atualizado por" é sempre quem salvou
create or replace function public.cronograma_protege_autoria()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.cronograma_is_admin() then
    new.criado_por := old.criado_por;
  end if;
  if coalesce(auth.jwt()->>'email','') <> '' then
    new.atualizado_por := lower(auth.jwt()->>'email');
  end if;
  return new;
end $$;
drop trigger if exists cronograma_aulas_autoria on public.cronograma_aulas;
create trigger cronograma_aulas_autoria before update on public.cronograma_aulas for each row execute function public.cronograma_protege_autoria();
drop trigger if exists cronograma_reunioes_autoria on public.cronograma_reunioes;
create trigger cronograma_reunioes_autoria before update on public.cronograma_reunioes for each row execute function public.cronograma_protege_autoria();

-- 2) Meta conferida no banco (inclusive com duas pessoas agendando ao mesmo tempo)
create or replace function public.cronograma_confere_meta()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_total integer; v_usadas integer;
begin
  if new.status = 'cancelada' then return new; end if;
  if tg_op = 'UPDATE' and old.status <> 'cancelada'
     and old.profissional_id = new.profissional_id and old.municipio_id = new.municipio_id then
    return new;
  end if;
  perform pg_advisory_xact_lock(hashtext('cronograma_meta:' || new.profissional_id::text || ':' || new.municipio_id::text));
  select total_aulas into v_total from public.cronograma_metas
   where profissional_id = new.profissional_id and municipio_id = new.municipio_id;
  if v_total is null then
    raise exception 'CRONOGRAMA_SEM_META: não há meta cadastrada para este profissional neste município.';
  end if;
  select count(*) into v_usadas from public.cronograma_aulas
   where profissional_id = new.profissional_id and municipio_id = new.municipio_id
     and status <> 'cancelada' and id <> new.id;
  if v_usadas >= v_total then
    raise exception 'CRONOGRAMA_META_ATINGIDA: a meta de % aula(s) deste profissional neste município já foi atingida.', v_total;
  end if;
  return new;
end $$;
drop trigger if exists cronograma_aulas_meta on public.cronograma_aulas;
create trigger cronograma_aulas_meta before insert or update on public.cronograma_aulas for each row execute function public.cronograma_confere_meta();

-- 3) Aulas e reuniões que passam da meia-noite (término menor que o início = termina no dia seguinte)
alter table public.cronograma_aulas drop constraint if exists cronograma_aulas_check;
alter table public.cronograma_aulas drop constraint if exists cronograma_aulas_horario_valido;
alter table public.cronograma_aulas add constraint cronograma_aulas_horario_valido check (hora_fim <> hora_inicio);
alter table public.cronograma_aulas drop constraint if exists cronograma_sem_sobreposicao_profissional;
alter table public.cronograma_aulas add constraint cronograma_sem_sobreposicao_profissional
  exclude using gist (
    profissional_id with =,
    tsrange(data_aula + hora_inicio,
            data_aula + hora_fim + case when hora_fim <= hora_inicio then interval '1 day' else interval '0 day' end,
            '[)') with &&
  ) where (status <> 'cancelada');
alter table public.cronograma_reunioes drop constraint if exists cronograma_reunioes_horario_valido;
alter table public.cronograma_reunioes add constraint cronograma_reunioes_horario_valido check (hora_fim <> hora_inicio);

-- 4) Nunca ficar sem administrador ativo
create or replace function public.cronograma_protege_ultimo_admin()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if old.papel = 'admin' and old.ativo
     and (tg_op = 'DELETE' or new.papel <> 'admin' or not new.ativo)
     and not exists (select 1 from public.cronograma_membros m where m.email <> old.email and m.papel = 'admin' and m.ativo) then
    raise exception 'CRONOGRAMA_ULTIMO_ADMIN: é preciso manter pelo menos um administrador ativo.';
  end if;
  return coalesce(new, old);
end $$;
drop trigger if exists cronograma_membros_ultimo_admin on public.cronograma_membros;
create trigger cronograma_membros_ultimo_admin before update or delete on public.cronograma_membros for each row execute function public.cronograma_protege_ultimo_admin();

-- 5) Privacidade: Equipe vê apenas o próprio cadastro de acesso; administrador vê todos
drop policy if exists cronograma_membros_select on public.cronograma_membros;
create policy cronograma_membros_select on public.cronograma_membros for select to authenticated
  using (email = lower(coalesce(auth.jwt()->>'email','')) or public.cronograma_is_admin());

-- 6) Matérias: políticas só para usuários logados (antes estavam como "public")
drop policy if exists cronograma_materias_admin_delete on public.cronograma_materias;
drop policy if exists cronograma_materias_admin_insert on public.cronograma_materias;
drop policy if exists cronograma_materias_member_select on public.cronograma_materias;
drop policy if exists cronograma_materias_admin_update on public.cronograma_materias;
create policy cronograma_materias_member_select on public.cronograma_materias for select to authenticated using (public.cronograma_is_member());
create policy cronograma_materias_admin_insert on public.cronograma_materias for insert to authenticated with check (public.cronograma_is_admin());
create policy cronograma_materias_admin_update on public.cronograma_materias for update to authenticated using (public.cronograma_is_admin()) with check (public.cronograma_is_admin());
create policy cronograma_materias_admin_delete on public.cronograma_materias for delete to authenticated using (public.cronograma_is_admin());

-- 7) Atualização em tempo real entre aparelhos
do $$
declare t text;
begin
  foreach t in array array['cronograma_membros','cronograma_municipios','cronograma_profissionais','cronograma_metas',
                           'cronograma_materias','cronograma_conteudos','cronograma_aulas','cronograma_aula_conteudos','cronograma_reunioes']
  loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
