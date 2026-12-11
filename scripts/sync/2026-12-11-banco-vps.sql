-- Sincronização do banco do hapmap.com.br (Supabase da VPS) com a instância HapMap do PassoMed — 11/12/2026
-- Uma transação só: se qualquer passo falhar, nada fica aplicado. Só acrescenta objetos; não apaga nem altera dados.
\set ON_ERROR_STOP on
BEGIN;

-- 0) Pré-requisitos que já devem existir no banco
DO $chk$
BEGIN
  IF to_regclass('public.sector_bed_capacities') IS NULL THEN RAISE EXCEPTION 'Falta a tabela sector_bed_capacities'; END IF;
  IF to_regclass('public.patients') IS NULL OR to_regclass('public.hospital_units') IS NULL OR to_regclass('public.user_roles') IS NULL THEN
    RAISE EXCEPTION 'Faltam tabelas base (patients, hospital_units, user_roles)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'can_access_unit_row')
     AND NOT (EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'is_platform_admin')
              AND EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'user_can_access_hospital_unit')) THEN
    RAISE EXCEPTION 'Faltam as funções de acesso por unidade (can_access_unit_row ou is_platform_admin + user_can_access_hospital_unit)';
  END IF;
END
$chk$;

-- 1) Layout padrão de leitos (base white label do PassoMed)
CREATE OR REPLACE FUNCTION public.default_bed_layout()
 RETURNS TABLE(department text, sector text, bed_prefix text, fixed_bed_count integer, sector_label text, kind text)
 LANGUAGE sql
 IMMUTABLE
AS $function$
  VALUES
    ('URGÊNCIA E EMERGÊNCIA ADULTO',     'red',    'V', 7,  'Sala Vermelha',       'emergencia'),
    ('URGÊNCIA E EMERGÊNCIA ADULTO',     'yellow', 'A', 6,  'Observação Amarela',  'emergencia'),
    ('URGÊNCIA E EMERGÊNCIA ADULTO',     'blue',   'Z', 6,  'Observação Azul',     'emergencia'),
    ('URGÊNCIA E EMERGÊNCIA PEDIÁTRICA', 'red',    'V', 7,  'Sala Vermelha',       'emergencia'),
    ('URGÊNCIA E EMERGÊNCIA PEDIÁTRICA', 'yellow', 'A', 6,  'Observação Amarela',  'emergencia'),
    ('URGÊNCIA E EMERGÊNCIA PEDIÁTRICA', 'blue',   'Z', 6,  'Observação Azul',     'emergencia'),
    ('UTI',                              'blue',   'U', 10, 'UTI 1',               'uti'),
    ('UTI',                              'yellow', 'U', 10, 'UTI 2',               'uti'),
    ('UTI',                              'green',  'U', 0,  'UTI 3',               'uti'),
    ('UTI',                              'purple', 'U', 0,  'UTI 4',               'uti'),
    ('ENFERMARIA',                       'blue',   'E', 0,  'Enfermaria 1',        'enfermaria'),
    ('ENFERMARIA',                       'yellow', 'E', 0,  'Enfermaria 2',        'enfermaria'),
    ('ENFERMARIA',                       'green',  'E', 0,  'Enfermaria 3',        'enfermaria'),
    ('ENFERMARIA',                       'purple', 'E', 0,  'Enfermaria 4',        'enfermaria');
$function$;

-- 2) Leito fixo conforme o quantitativo configurado
CREATE OR REPLACE FUNCTION public.is_fixed_bed(_hospital_unit_id uuid, _department text, _sector text, _bed_number text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_prefix text;
  v_count integer;
  v_n integer;
BEGIN
  IF _bed_number IS NULL OR _sector IS NULL THEN RETURN false; END IF;
  SELECT coalesce(c.bed_prefix, d.bed_prefix), coalesce(c.fixed_bed_count, d.fixed_bed_count)
    INTO v_prefix, v_count
  FROM public.default_bed_layout() d
  LEFT JOIN public.sector_bed_capacities c
    ON c.hospital_unit_id = _hospital_unit_id
   AND c.department = d.department
   AND c.sector = d.sector
  WHERE d.sector = _sector
    AND d.department = CASE
          WHEN _department IN ('UTI', 'ENFERMARIA') THEN _department
          WHEN _department = 'URGÊNCIA E EMERGÊNCIA PEDIÁTRICA' THEN _department
          ELSE 'URGÊNCIA E EMERGÊNCIA ADULTO'
        END
  LIMIT 1;
  IF v_prefix IS NULL OR _bed_number !~ ('^' || v_prefix || '[0-9]{2}$') THEN
    RETURN false;
  END IF;
  v_n := substring(_bed_number from length(v_prefix) + 1)::integer;
  RETURN v_n >= 1 AND v_n <= v_count;
END;
$function$;
REVOKE ALL ON FUNCTION public.is_fixed_bed(uuid, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_fixed_bed(uuid, text, text, text) TO authenticated, service_role;

-- 3) Permuta de leitos (migração 20261204000100_swap_patient_beds)
-- Permuta de leitos: o registro é o paciente (notas clínicas, protocolos e histórico apontam para ele).
-- Na troca, só o leito muda de dono: número do leito, setor e posição na lista. Nenhum dado clínico é copiado.
-- Os gatilhos de leito fixo continuam valendo para qualquer outra alteração; só esta função, dentro da
-- própria transação, pode trocar o leito entre dois registros.

CREATE OR REPLACE FUNCTION public.protect_fixed_uti_beds()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $$
BEGIN
  IF TG_OP = 'UPDATE' AND current_setting('app.bed_swap', true) = 'on' THEN
    RETURN NEW; -- permuta feita por swap_patient_beds
  END IF;
  IF OLD.department IN ('UTI', 'ENFERMARIA')
     AND OLD.sector IN ('blue', 'yellow')
     AND public.is_fixed_bed(OLD.hospital_unit_id, OLD.department, OLD.sector, OLD.bed_number) THEN
    IF TG_OP = 'DELETE' THEN
      IF COALESCE(OLD.is_vacant, false) = true THEN
        RETURN OLD;
      END IF;
      RAISE EXCEPTION 'Leitos fixos ocupados não podem ser excluídos; libere como vago.';
    END IF;
    IF TG_OP = 'UPDATE' THEN
      IF NEW.department IS DISTINCT FROM OLD.department
         OR NEW.sector IS DISTINCT FROM OLD.sector
         OR NEW.bed_number IS DISTINCT FROM OLD.bed_number THEN
        RAISE EXCEPTION 'Número/setor de leitos fixos não podem ser alterados; use realocação por leito vago.';
      END IF;
    END IF;
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE OR REPLACE FUNCTION public.protect_fixed_urgencia_beds()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $$
BEGIN
  IF TG_OP = 'UPDATE' AND current_setting('app.bed_swap', true) = 'on' THEN
    RETURN NEW; -- permuta feita por swap_patient_beds
  END IF;
  IF OLD.department NOT IN ('UTI', 'ENFERMARIA')
     AND OLD.sector IN ('red', 'yellow', 'blue')
     AND public.is_fixed_bed(OLD.hospital_unit_id, OLD.department, OLD.sector, OLD.bed_number) THEN
    IF TG_OP = 'DELETE' THEN
      IF COALESCE(OLD.is_vacant, false) = true THEN
        RETURN OLD;
      END IF;
      RAISE EXCEPTION 'Leitos fixos da Urgência (V/A/Z) ocupados não podem ser excluídos; libere como vago.';
    END IF;
    IF TG_OP = 'UPDATE' THEN
      IF NEW.department IS DISTINCT FROM OLD.department
         OR NEW.sector IS DISTINCT FROM OLD.sector
         OR NEW.bed_number IS DISTINCT FROM OLD.bed_number THEN
        RAISE EXCEPTION 'Número/setor de leitos fixos da Urgência não podem ser alterados; use realocação por leito vago.';
      END IF;
    END IF;
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$;

-- Roda com as permissões de quem chama (as regras de acesso da tabela continuam valendo).
CREATE OR REPLACE FUNCTION public.swap_patient_beds(_a uuid, _b uuid)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'public'
AS $$
DECLARE
  a public.patients%ROWTYPE;
  b public.patients%ROWTYPE;
BEGIN
  IF _a IS NULL OR _b IS NULL OR _a = _b THEN
    RAISE EXCEPTION 'Informe dois leitos diferentes para a permuta.';
  END IF;
  SELECT * INTO a FROM public.patients WHERE id = _a FOR UPDATE;
  SELECT * INTO b FROM public.patients WHERE id = _b FOR UPDATE;
  IF a.id IS NULL OR b.id IS NULL THEN
    RAISE EXCEPTION 'Leito não encontrado ou sem acesso.';
  END IF;
  IF a.hospital_unit_id IS DISTINCT FROM b.hospital_unit_id OR a.department IS DISTINCT FROM b.department THEN
    RAISE EXCEPTION 'A permuta só vale entre leitos do mesmo departamento.';
  END IF;

  PERFORM set_config('app.bed_swap', 'on', true);
  UPDATE public.patients SET bed_number = '__TMP_' || left(a.id::text, 8) WHERE id = a.id;
  UPDATE public.patients SET bed_number = a.bed_number, sector = a.sector, display_order = a.display_order WHERE id = b.id;
  UPDATE public.patients SET bed_number = b.bed_number, sector = b.sector, display_order = b.display_order WHERE id = a.id;
  PERFORM set_config('app.bed_swap', 'off', true);
END;
$$;

REVOKE ALL ON FUNCTION public.swap_patient_beds(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.swap_patient_beds(uuid, uuid) TO authenticated;

-- 4) Notas clínicas (estrutura igual à do banco do PassoMed)
DO $acc$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'can_access_unit_row') THEN
    EXECUTE $f$
      CREATE FUNCTION public.can_access_unit_row(_hospital_unit_id uuid)
       RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
      AS $b$
        SELECT public.is_platform_admin(auth.uid())
            OR public.user_can_access_hospital_unit(auth.uid(), _hospital_unit_id);
      $b$;
    $f$;
  END IF;
END
$acc$;

CREATE TABLE IF NOT EXISTS public.clinical_notes (
  id uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  patient_id uuid REFERENCES public.patients(id) ON DELETE SET NULL,
  hospital_unit_id uuid NOT NULL REFERENCES public.hospital_units(id) ON DELETE CASCADE,
  state_id uuid,
  department text,
  patient_name text,
  note_type text NOT NULL CONSTRAINT clinical_notes_note_type_check
    CHECK (note_type = ANY (ARRAY['admissao','avaliacao','evolucao','intercorrencia','complementar'])),
  content text NOT NULL CONSTRAINT clinical_notes_content_check
    CHECK ((length(btrim(content)) > 0) AND (length(content) <= 20000)),
  rectifies_id uuid REFERENCES public.clinical_notes(id) ON DELETE SET NULL,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  author_name text,
  author_role text,
  created_at timestamptz NOT NULL DEFAULT now(),
  archived_at timestamptz,
  archive_reason text
);
CREATE INDEX IF NOT EXISTS clinical_notes_patient_idx ON public.clinical_notes USING btree (patient_id, created_at DESC) WHERE (archived_at IS NULL);
CREATE INDEX IF NOT EXISTS clinical_notes_unit_idx ON public.clinical_notes USING btree (hospital_unit_id, created_at DESC);
ALTER TABLE public.clinical_notes ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Equipe da unidade lê as notas" ON public.clinical_notes;
CREATE POLICY "Equipe da unidade lê as notas" ON public.clinical_notes AS PERMISSIVE FOR SELECT TO authenticated
  USING (public.can_access_unit_row(hospital_unit_id));
DROP POLICY IF EXISTS "Equipe da unidade registra notas" ON public.clinical_notes;
CREATE POLICY "Equipe da unidade registra notas" ON public.clinical_notes AS PERMISSIVE FOR INSERT TO authenticated
  WITH CHECK (public.can_access_unit_row(hospital_unit_id) AND created_by = auth.uid());

CREATE OR REPLACE FUNCTION public.clinical_notes_before_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  p public.patients%ROWTYPE;
  v_role text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Acesso negado' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO p FROM public.patients WHERE id = NEW.patient_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Paciente não encontrado.'; END IF;
  IF coalesce(p.is_vacant, false) OR btrim(coalesce(p.name, '')) = '' THEN
    RAISE EXCEPTION 'O leito está vago: não há paciente para receber a nota.';
  END IF;
  IF NOT public.can_access_unit_row(p.hospital_unit_id) THEN
    RAISE EXCEPTION 'Acesso negado a esta unidade.' USING ERRCODE = '42501';
  END IF;
  SELECT role::text INTO v_role FROM public.user_roles WHERE user_id = auth.uid() LIMIT 1;
  IF v_role IS NULL OR v_role IN ('visitante', 'recepcao', 'operacional', 'hotelaria', 'condutor') THEN
    RAISE EXCEPTION 'Seu perfil não registra notas clínicas.' USING ERRCODE = '42501';
  END IF;
  IF NEW.rectifies_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.clinical_notes n WHERE n.id = NEW.rectifies_id AND n.patient_id = NEW.patient_id) THEN
    RAISE EXCEPTION 'A nota a retificar não pertence a este paciente.';
  END IF;
  NEW.id := gen_random_uuid();
  NEW.hospital_unit_id := p.hospital_unit_id;
  NEW.state_id := p.state_id;
  NEW.department := p.department;
  NEW.patient_name := p.name;
  NEW.content := btrim(NEW.content);
  NEW.created_by := auth.uid();
  NEW.author_role := v_role;
  NEW.author_name := coalesce(
    (SELECT nullif(btrim(full_name), '') FROM public.profiles WHERE id = auth.uid()),
    (SELECT upper(split_part(email, '@', 1)) FROM auth.users WHERE id = auth.uid()));
  NEW.created_at := now();
  NEW.archived_at := NULL;
  NEW.archive_reason := NULL;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS trg_clinical_notes_before_insert ON public.clinical_notes;
CREATE TRIGGER trg_clinical_notes_before_insert BEFORE INSERT ON public.clinical_notes
  FOR EACH ROW EXECUTE FUNCTION public.clinical_notes_before_insert();
GRANT SELECT, INSERT ON public.clinical_notes TO authenticated;
GRANT ALL ON public.clinical_notes TO service_role;

-- 5) Escalas (migração 20261210000100_esc_state)
-- Escalas (MedNeeds) no HapMap: guarda compacta, uma linha por setor para o que é permanente
-- (key = 'config': equipe, turnos, padrão de duas semanas, ausências, regras) e uma por mês
-- (key = 'AAAA-MM': plantões, versões, ciência, auditoria).
create table if not exists public.esc_state (
  hospital_unit_id uuid not null references public.hospital_units(id) on delete cascade,
  department text not null,
  key text not null,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by uuid default auth.uid(),
  primary key (hospital_unit_id, department, key)
);

alter table public.esc_state enable row level security;

-- Leitura: qualquer usuário autenticado (a escala publicada é da equipe).
drop policy if exists "esc_state leitura" on public.esc_state;
create policy "esc_state leitura" on public.esc_state for select to authenticated using (true);

-- Escrita: só administradores, enquanto os papéis de escalista não existem.
drop policy if exists "esc_state escrita" on public.esc_state;
create policy "esc_state escrita" on public.esc_state for all to authenticated
  using (exists (select 1 from public.user_roles r where r.user_id = auth.uid() and r.role::text = 'admin'))
  with check (exists (select 1 from public.user_roles r where r.user_id = auth.uid() and r.role::text = 'admin'));

-- Senhas do ambiente de Escalas (gestão e profissional), por unidade. Só o resumo cifrado é guardado.
create table if not exists public.esc_access (
  hospital_unit_id uuid not null references public.hospital_units(id) on delete cascade,
  kind text not null check (kind in ('gestao', 'profissional')),
  pass_hash text not null,
  updated_at timestamptz not null default now(),
  primary key (hospital_unit_id, kind)
);
alter table public.esc_access enable row level security;
-- Sem políticas: ninguém lê nem escreve direto; só pelas funções abaixo.

create or replace function public.esc_set_password(p_unit uuid, p_kind text, p_password text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not exists (select 1 from public.user_roles r where r.user_id = auth.uid() and r.role::text = 'admin') then
    raise exception 'Só administradores definem a senha das escalas.';
  end if;
  if length(coalesce(p_password, '')) < 4 then raise exception 'Senha muito curta.'; end if;
  insert into public.esc_access (hospital_unit_id, kind, pass_hash)
  values (p_unit, p_kind, crypt(p_password, gen_salt('bf')))
  on conflict (hospital_unit_id, kind) do update set pass_hash = excluded.pass_hash, updated_at = now();
end $$;

-- Devolve 'ok', 'errada' ou 'sem_senha' (ainda não definida para a unidade).
create or replace function public.esc_unlock(p_unit uuid, p_kind text, p_password text)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare h text;
begin
  select pass_hash into h from public.esc_access where hospital_unit_id = p_unit and kind = p_kind;
  if h is null then return 'sem_senha'; end if;
  if crypt(coalesce(p_password, ''), h) = h then return 'ok'; end if;
  perform pg_sleep(0.6);
  return 'errada';
end $$;

revoke all on function public.esc_set_password(uuid, text, text) from public, anon;
revoke all on function public.esc_unlock(uuid, text, text) from public, anon;
grant execute on function public.esc_set_password(uuid, text, text) to authenticated;
grant execute on function public.esc_unlock(uuid, text, text) to authenticated;

-- 6) Conferência final
SELECT 'ok: ' || string_agg(x, ', ') FROM (
  SELECT proname::text x FROM pg_proc WHERE proname IN ('default_bed_layout','is_fixed_bed','swap_patient_beds','can_access_unit_row','clinical_notes_before_insert','esc_unlock')
  UNION ALL SELECT tablename::text FROM pg_tables WHERE schemaname='public' AND tablename IN ('clinical_notes','esc_state','esc_access')
) s;
COMMIT;
NOTIFY pgrst, 'reload schema';
