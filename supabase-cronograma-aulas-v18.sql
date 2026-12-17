-- Cronograma de Aulas — v18 (16/12/2026): controle de estoque (camisetas, ecobags, manuais, jalecos…)
-- Só o administrador vê e movimenta. A quantidade só muda por movimento (entrada, saída ou contagem),
-- então todo número da tela tem um registro de quem mudou, quando e por quê.

create table if not exists public.cronograma_estoque_itens (
  id uuid primary key default gen_random_uuid(),
  nome text not null check (btrim(nome) <> ''),
  variacao text not null default '',
  quantidade integer not null default 0 check (quantidade >= 0),
  valor_unitario numeric(12,4) check (valor_unitario >= 0),
  estoque_minimo integer check (estoque_minimo >= 0),
  observacoes text not null default '',
  ativo boolean not null default true,
  criado_em timestamptz not null default now()
);
create unique index if not exists cronograma_estoque_itens_nome_uq
  on public.cronograma_estoque_itens (lower(btrim(nome)), lower(btrim(variacao)));
comment on column public.cronograma_estoque_itens.valor_unitario is 'Custo médio por unidade; null = ainda não informado';

create table if not exists public.cronograma_estoque_movimentos (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.cronograma_estoque_itens(id) on delete cascade,
  tipo text not null check (tipo in ('inicial','entrada','saida','ajuste')),
  quantidade integer not null check (quantidade >= 0),
  valor_unitario numeric(12,4) check (valor_unitario >= 0),
  saldo_apos integer not null default 0,
  municipio_id uuid references public.cronograma_municipios(id) on delete set null,
  motivo text not null default '',
  data_mov date not null default (now() at time zone 'America/Sao_Paulo')::date,
  criado_por text not null default '',
  criado_em timestamptz not null default now()
);
comment on column public.cronograma_estoque_movimentos.quantidade is 'entrada/saida: unidades movimentadas; ajuste: quantidade contada; inicial: estoque do cadastro';
create index if not exists cronograma_estoque_mov_item_idx on public.cronograma_estoque_movimentos (item_id);
create index if not exists cronograma_estoque_mov_municipio_idx on public.cronograma_estoque_movimentos (municipio_id);
create index if not exists cronograma_estoque_mov_criado_idx on public.cronograma_estoque_movimentos (criado_em desc);

-- Aplica o movimento no item (com trava na linha: dois aparelhos ao mesmo tempo não furam o saldo)
create or replace function public.cronograma_estoque_aplicar() returns trigger
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
declare it public.cronograma_estoque_itens; novo integer; custo numeric(12,4);
begin
  new.criado_por := lower(coalesce(auth.jwt()->>'email',''));
  new.criado_em := now();
  if new.tipo = 'inicial' then
    if pg_trigger_depth() < 2 then raise exception 'O estoque inicial é registrado só no cadastro do item.'; end if;
    new.saldo_apos := new.quantidade;
    return new;
  end if;
  if not public.cronograma_is_admin() then raise exception 'permission denied: somente o administrador movimenta o estoque'; end if;
  select * into it from public.cronograma_estoque_itens where id = new.item_id for update;
  if not found then raise exception 'Item de estoque não encontrado.'; end if;
  if new.tipo <> 'ajuste' and new.quantidade < 1 then raise exception 'Informe uma quantidade maior que zero.'; end if;
  custo := it.valor_unitario;
  if new.tipo = 'entrada' then
    novo := it.quantidade + new.quantidade;
    if new.valor_unitario is not null then
      -- custo médio: o valor total do estoque continua igual ao que foi realmente gasto
      if it.quantidade = 0 or it.valor_unitario is null then custo := new.valor_unitario;
      else custo := round((it.quantidade * it.valor_unitario + new.quantidade * new.valor_unitario) / novo, 4); end if;
    else new.valor_unitario := it.valor_unitario;
    end if;
  elsif new.tipo = 'saida' then
    if new.quantidade > it.quantidade then
      raise exception 'Estoque insuficiente: há % unidade(s) deste item.', it.quantidade;
    end if;
    novo := it.quantidade - new.quantidade; new.valor_unitario := it.valor_unitario;
  else
    novo := new.quantidade; new.valor_unitario := it.valor_unitario;
  end if;
  update public.cronograma_estoque_itens set quantidade = novo, valor_unitario = custo where id = it.id;
  new.saldo_apos := novo;
  return new;
end $function$;

create or replace function public.cronograma_estoque_registrar_inicial() returns trigger
language plpgsql security definer set search_path to 'public', 'pg_temp' as $function$
begin
  if new.quantidade > 0 then
    insert into public.cronograma_estoque_movimentos (item_id, tipo, quantidade, valor_unitario, motivo)
    values (new.id, 'inicial', new.quantidade, new.valor_unitario, 'Estoque inicial');
  end if;
  return null;
end $function$;

revoke execute on function public.cronograma_estoque_aplicar() from public, anon, authenticated;
revoke execute on function public.cronograma_estoque_registrar_inicial() from public, anon, authenticated;

drop trigger if exists cronograma_estoque_aplicar on public.cronograma_estoque_movimentos;
create trigger cronograma_estoque_aplicar before insert on public.cronograma_estoque_movimentos
  for each row execute function public.cronograma_estoque_aplicar();
drop trigger if exists cronograma_estoque_inicial on public.cronograma_estoque_itens;
create trigger cronograma_estoque_inicial after insert on public.cronograma_estoque_itens
  for each row execute function public.cronograma_estoque_registrar_inicial();

alter table public.cronograma_estoque_itens enable row level security;
alter table public.cronograma_estoque_movimentos enable row level security;
drop policy if exists cronograma_estoque_itens_admin on public.cronograma_estoque_itens;
create policy cronograma_estoque_itens_admin on public.cronograma_estoque_itens for all to authenticated
  using ((select public.cronograma_is_admin())) with check ((select public.cronograma_is_admin()));
drop policy if exists cronograma_estoque_mov_select on public.cronograma_estoque_movimentos;
create policy cronograma_estoque_mov_select on public.cronograma_estoque_movimentos for select to authenticated
  using ((select public.cronograma_is_admin()));
drop policy if exists cronograma_estoque_mov_insert on public.cronograma_estoque_movimentos;
create policy cronograma_estoque_mov_insert on public.cronograma_estoque_movimentos for insert to authenticated
  with check ((select public.cronograma_is_admin()));

-- A quantidade não pode ser alterada direto pela tela; movimentos não são editados nem apagados
revoke all on public.cronograma_estoque_itens, public.cronograma_estoque_movimentos from anon, authenticated;
grant select, insert, delete on public.cronograma_estoque_itens to authenticated;
grant update (nome, variacao, valor_unitario, estoque_minimo, observacoes, ativo) on public.cronograma_estoque_itens to authenticated;
grant select, insert on public.cronograma_estoque_movimentos to authenticated;

do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and tablename='cronograma_estoque_itens') then
    alter publication supabase_realtime add table public.cronograma_estoque_itens;
  end if;
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and tablename='cronograma_estoque_movimentos') then
    alter publication supabase_realtime add table public.cronograma_estoque_movimentos;
  end if;
end $$;
