'use server';

import { headers } from 'next/headers';
import { createClient } from '@supabase/supabase-js';
import { recordLogin } from '@/lib/auth/record-login';
import { safeNext, START } from '@/lib/next-path';
import { createServerSupabaseClient } from '@/lib/supabase/server';

export async function login(formData: FormData) {
  const supabase = createServerSupabaseClient();

  const email = formData.get('email') as string;
  const password = formData.get('password') as string;

  const { data, error } = await supabase.auth.signInWithPassword({ email, password });

  if (error) {
    if (error.code === 'email_not_confirmed') return { error: 'Open the link we emailed you to confirm your address, then sign in.' };
    return { error: 'Invalid email or password' };
  }

  if (data.user) await recordLogin(data.user);

  return { error: null };
}

export async function logout() {
  const supabase = createServerSupabaseClient();
  await supabase.auth.signOut();
}

export async function requestPasswordReset(formData: FormData) {
  // The usual client makes links that only work in the browser that asked for
  // them, and mail apps often open links in their own browser.
  const supabase = createClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!,
    { auth: { flowType: 'implicit', persistSession: false, autoRefreshToken: false } }
  );
  const email = formData.get('email') as string;

  const next = safeNext(formData.get('next') as string | null);

  if (!email) return { error: 'Email is required' };

  const { error } = await supabase.auth.resetPasswordForEmail(email, {
    redirectTo: `${headers().get('origin') || 'https://pool-league-manager.com'}/reset-password${next === START ? '' : `?next=${encodeURIComponent(next)}`}`,
  });

  if (error) {
    console.error('Failed to send reset email:', error.message);
    if (error.status === 429) return { error: 'Too many tries. Please wait a few minutes and try again.' };
    return { error: 'Failed to send reset email. Please try again.' };
  }

  return { error: null, message: 'If that email has an account, a reset link is on its way. Check your junk folder too.' };
}

export async function updatePassword(formData: FormData) {
  const supabase = createServerSupabaseClient();
  const password = formData.get('password') as string;

  if (!password || password.length < 8) {
    return { error: 'Password must be at least 8 characters' };
  }

  const { error } = await supabase.auth.updateUser({ password });

  if (error) {
    return { error: 'Failed to update password. Please try again.' };
  }

  return { error: null };
}
