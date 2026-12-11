-- Cronograma de Aulas — v14 (11/12/2026): instrutor só registra a aula; não altera nada do planejamento
-- O instrutor pode: marcar "ministrada" (só depois do início), escrever como foi a aula e ocorrências,
-- informar participantes, marcar a situação dos conteúdos previstos e ACRESCENTAR fotos.
-- Não pode: mudar data, horário, local, município, matéria, título, valor, pagamento, voltar a aula para
-- agendada, cancelar, trocar/renomear conteúdos, apagar fotos.

create or replace function public.cronograma_aula_regras()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.cronograma_is_staff() then
    new.profissional_id := old.profissional_id; new.municipio_id := old.municipio_id; new.materia_id := old.materia_id;
    new.local_id := old.local_id; new.data_aula := old.data_aula; new.hora_inicio := old.hora_inicio; new.hora_fim := old.hora_fim;
    new.titulo := old.titulo; new.aviso_em := old.aviso_em;
    -- só pode ir de "agendada" para "ministrada"; nunca voltar nem cancelar
    if not (old.status = 'agendada' and new.status = 'ministrada') then new.status := old.status; end if;
    -- fotos: só acrescenta (as que já existiam continuam)
    new.fotos := old.fotos || array(select x from unnest(coalesce(new.fotos,'{}')) x where not (x = any(old.fotos)));
  end if;
  if new.status = 'ministrada' and old.status <> 'ministrada'
     and (new.data_aula + new.hora_inicio) > (now() at time zone 'America/Sao_Paulo') then
    raise exception 'CRONOGRAMA_AULA_FUTURA: a aula ainda não começou.';
  end if;
  return new;
end $$;

-- Conteúdos previstos da aula: o instrutor só muda a situação e a observação
create or replace function public.cronograma_aula_conteudo_regras()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.cronograma_is_staff() then
    new.aula_id := old.aula_id; new.conteudo_id := old.conteudo_id; new.titulo_snapshot := old.titulo_snapshot;
    if new.situacao not in ('ministrado','parcial','pendente') then new.situacao := old.situacao; end if;
  end if;
  return new;
end $$;
drop trigger if exists cronograma_aula_conteudos_regras on public.cronograma_aula_conteudos;
create trigger cronograma_aula_conteudos_regras before update on public.cronograma_aula_conteudos
  for each row execute function public.cronograma_aula_conteudo_regras();

-- Apagar foto de aula: só administrador ou equipe
drop policy if exists cronograma_fotos_delete on storage.objects;
create policy cronograma_fotos_delete on storage.objects for delete to authenticated
  using (bucket_id = 'cronograma-fotos' and (public.cronograma_is_admin()
         or (public.cronograma_is_staff() and public.cronograma_can_edit_aula(public.cronograma_foto_aula(name)))));

revoke execute on function public.cronograma_aula_regras(), public.cronograma_aula_conteudo_regras() from public, anon, authenticated;
