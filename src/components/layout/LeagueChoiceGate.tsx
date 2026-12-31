'use client';

import { useEffect } from 'react';
import { usePathname, useRouter } from 'next/navigation';
import { useAuth } from '@/contexts/AuthContext';

/**
 * Sends a user who belongs to more than one league to the picker, once, until
 * they choose. Without this the app would silently fall back to their oldest
 * membership and they would have no idea which league they were looking at.
 *
 * Deliberately only fires when needsLeagueChoice is true — a single-league
 * user, or anyone who has already chosen, never sees the picker.
 *
 * Players without any league have nothing on the dashboard, so they go to their venue.
 */
export function LeagueChoiceGate() {
  const { needsLeagueChoice, hasNoLeague, loading } = useAuth();
  const router = useRouter();
  const pathname = usePathname();

  useEffect(() => {
    if (loading) return;
    if (hasNoLeague && pathname === '/dashboard') router.replace('/play');
    if (!needsLeagueChoice) return;
    if (pathname === '/select-league') return;
    router.replace('/select-league');
  }, [loading, needsLeagueChoice, hasNoLeague, pathname, router]);

  return null;
}
