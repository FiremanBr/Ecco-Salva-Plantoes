-- Cronograma de Aulas — v13 (11/12/2026): aula ministrada sem valor entra no pagamento com o valor padrão
create or replace function public.cronograma_protege_pagamento()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare vp numeric;
begin
  if not public.cronograma_is_admin() then
    new.valor := old.valor; new.pago := old.pago; new.pago_em := old.pago_em;
  else
    if new.pago and not coalesce(old.pago,false) and new.pago_em is null then new.pago_em := current_date; end if;
    if not new.pago then new.pago_em := null; end if;
  end if;
  if new.status = 'ministrada' and coalesce(new.valor,0) = 0 then
    select (valor)::numeric into vp from public.cronograma_config where chave = 'valor_padrao_aula';
    if coalesce(vp,0) > 0 then new.valor := vp; new.pago := coalesce(new.pago,false); end if;
  end if;
  return new;
end $$;
revoke execute on function public.cronograma_protege_pagamento() from public, anon, authenticated;
