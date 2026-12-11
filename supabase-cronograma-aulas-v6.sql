-- Cronograma de Aulas — v6 (11/12/2026): histórico da reunião, presentes e fotos
-- Executar depois do v5. Pode ser executado mais de uma vez.

-- 1) Novas colunas da reunião
alter table public.cronograma_reunioes add column if not exists historico text;
alter table public.cronograma_reunioes add column if not exists presentes text;
alter table public.cronograma_reunioes add column if not exists fotos text[] not null default '{}';
alter table public.cronograma_reunioes add column if not exists historico_em timestamptz;

-- 2) Quem pode mexer no registro da reunião: administrador ou quem criou (sempre da equipe)
create or replace function public.cronograma_can_edit_reuniao(p_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.cronograma_is_staff() and exists (
    select 1 from public.cronograma_reunioes r
    where r.id = p_id
      and (public.cronograma_is_admin() or lower(coalesce(r.criado_por,'')) = lower(coalesce(auth.jwt()->>'email',''))));
$$;
revoke execute on function public.cronograma_can_edit_reuniao(uuid) from public, anon;
grant execute on function public.cronograma_can_edit_reuniao(uuid) to authenticated;

create or replace function public.cronograma_foto_reuniao(p_name text)
returns uuid language plpgsql immutable as $$
begin
  if split_part(p_name,'/',1) <> 'reunioes' then return null; end if;
  return split_part(p_name,'/',2)::uuid;
exception when others then return null;
end $$;

-- 3) Fotos das reuniões no mesmo bucket privado, na pasta reunioes/<id da reunião>/
--    (a leitura pela equipe já é liberada pela política cronograma_fotos_select do v5)
drop policy if exists cronograma_fotos_reuniao_insert on storage.objects;
create policy cronograma_fotos_reuniao_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'cronograma-fotos' and public.cronograma_can_edit_reuniao(public.cronograma_foto_reuniao(name)));
drop policy if exists cronograma_fotos_reuniao_delete on storage.objects;
create policy cronograma_fotos_reuniao_delete on storage.objects for delete to authenticated
  using (bucket_id = 'cronograma-fotos' and public.cronograma_can_edit_reuniao(public.cronograma_foto_reuniao(name)));
