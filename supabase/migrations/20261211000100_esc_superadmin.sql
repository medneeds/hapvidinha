-- Escalas (MedNeeds) em desenvolvimento: só o superadmin (artur.batista, administrador) entra.
-- Manter igual a src/lib/schedulesAccess.ts.
create or replace function public.esc_is_superadmin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from auth.users u
    join public.user_roles r on r.user_id = u.id and r.role::text = 'admin'
    where u.id = auth.uid()
      and lower(coalesce(u.raw_user_meta_data->>'username', split_part(u.email, '@', 1))) = 'artur.batista'
  );
$$;
revoke all on function public.esc_is_superadmin() from public, anon;
grant execute on function public.esc_is_superadmin() to authenticated;

create or replace function public.esc_set_password(p_unit uuid, p_kind text, p_password text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.esc_is_superadmin() then
    raise exception 'Só o superadmin define a senha das escalas.';
  end if;
  if length(coalesce(p_password, '')) < 8 then raise exception 'Senha muito curta (mínimo 8).'; end if;
  insert into public.esc_access (hospital_unit_id, kind, pass_hash)
  values (p_unit, p_kind, crypt(p_password, gen_salt('bf')))
  on conflict (hospital_unit_id, kind) do update set pass_hash = excluded.pass_hash, updated_at = now();
end $$;

-- Devolve 'ok', 'errada', 'sem_senha' ou 'negado' (quem não é o superadmin).
create or replace function public.esc_unlock(p_unit uuid, p_kind text, p_password text)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare h text;
begin
  if not public.esc_is_superadmin() then return 'negado'; end if;
  select pass_hash into h from public.esc_access where hospital_unit_id = p_unit and kind = p_kind;
  if h is null then return 'sem_senha'; end if;
  if crypt(coalesce(p_password, ''), h) = h then return 'ok'; end if;
  perform pg_sleep(0.6);
  return 'errada';
end $$;

drop policy if exists "esc_state leitura" on public.esc_state;
create policy "esc_state leitura" on public.esc_state for select to authenticated using (public.esc_is_superadmin());
drop policy if exists "esc_state escrita" on public.esc_state;
create policy "esc_state escrita" on public.esc_state for all to authenticated
  using (public.esc_is_superadmin()) with check (public.esc_is_superadmin());
