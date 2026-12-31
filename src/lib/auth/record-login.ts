import type { User } from '@supabase/supabase-js';
import { createServiceRoleClient } from '@/lib/supabase/server';

/**
 * Records the login for the platform admin view. Supabase only keeps
 * last_sign_in_at (a timestamp, not a count) and its own audit log is empty
 * on this project, so this ledger is our source of truth. Never lets a
 * bookkeeping failure block a successful sign-in.
 */
export async function recordLogin(user: User) {
  try {
    const serviceClient = createServiceRoleClient();
    const { data: profile } = await serviceClient
      .from('profiles')
      .select('id')
      .eq('auth_user_id', user.id)
      .maybeSingle();

    await serviceClient.from('login_events').insert({
      auth_user_id: user.id,
      profile_id: profile?.id ?? null,
      email: user.email ?? null,
    });
  } catch (err) {
    console.error('Failed to record login event:', err);
  }
}
