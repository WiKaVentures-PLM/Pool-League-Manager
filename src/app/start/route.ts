import { createServerSupabaseClient } from '@/lib/supabase/server';

export const dynamic = 'force-dynamic';

// Relative, so people stay on the address they came in on
const goTo = (path: string) => new Response(null, { status: 303, headers: { Location: path } });

/** The first page after signing in: the league for people in one, and the venue for everyone else. */
export async function GET() {
  const { data, error } = await createServerSupabaseClient().rpc('my_leagues');
  if (error) console.error('Failed to load leagues:', error.message);
  return goTo(error || data?.length ? '/dashboard' : '/play');
}
