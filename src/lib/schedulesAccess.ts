import type { User } from "@supabase/supabase-js";

/**
 * Ambiente de Escalas: em desenvolvimento, liberado só para o superadmin (menu, página e entrada),
 * sempre com a senha administrativa. No banco, esc_unlock, esc_set_password e a tabela esc_state
 * conferem o mesmo usuário (public.esc_is_superadmin); manter as duas listas iguais.
 */
const RELEASED_USERNAMES = ["artur.batista"];

export const scheduleUsername = (user: User | null | undefined) =>
  String(user?.user_metadata?.username || user?.email?.split("@")[0] || "").trim().toLowerCase();

export const canAccessSchedules = (user: User | null | undefined) => RELEASED_USERNAMES.includes(scheduleUsername(user));
