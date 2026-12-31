'use client';

import { useEffect, useState } from 'react';
import Link from 'next/link';
import SocialButtons from '@/components/auth/SocialButtons';
import { getVenueForCode, type VenueBranding } from '@/buddies/lib/venues/api';
import { joinCodeIn, safeNext, START } from '@/lib/next-path';
import { socialError } from '@/lib/social';
import { createClient } from '@/lib/supabase/client';
import { login } from './actions';

const field = 'w-full px-4 py-3 border-2 border-slate-300 rounded-lg focus:border-emerald-500 focus:outline-none';
const label = 'block text-sm font-medium text-slate-700 mb-1';

/** Creates a player's account, which has no league. Returns what went wrong. */
async function createPlayer(email: string, password: string, name: string): Promise<string | null> {
  const { data, error } = await createClient().auth.signUp({ email, password, options: { data: { display_name: name } } });
  if (error) {
    return /already registered/i.test(error.message)
      ? 'That email already has an account. Sign in instead.'
      : 'Your account could not be created. Check your details and try again.';
  }
  return data.session ? null : 'Check your email to confirm your account, then sign in.';
}

interface LoginPageProps {
  /** next: the page to open afterwards. failed: signing in with the account named in from did not finish. */
  searchParams: { next?: string; failed?: string; from?: string; error?: string };
}

/** Signing in for leagues and venues alike. Players without a league also sign up here. */
export default function LoginPage({ searchParams }: LoginPageProps) {
  const next = safeNext(searchParams.next);
  const joinCode = joinCodeIn(next);
  const [venue, setVenue] = useState<Omit<VenueBranding, 'id'> | null | undefined>(undefined);
  const [tab, setTab] = useState<'signin' | 'signup'>(joinCode ? 'signup' : 'signin');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [name, setName] = useState('');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState(
    searchParams.failed ? socialError(searchParams.from, searchParams.failed) : searchParams.error ?? ''
  );

  // Someone who scanned a QR code sees which venue it is for
  useEffect(() => {
    if (joinCode) getVenueForCode(joinCode).then(setVenue, () => undefined);
  }, [joinCode]);

  async function handleSubmit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setError('');
    setLoading(true);
    let problem: string | null;
    try {
      problem = tab === 'signin'
        ? (await login(new FormData(e.currentTarget))).error
        : name.trim() ? await createPlayer(email, password, name.trim()) : 'Enter your name.';
    } catch {
      problem = 'Could not connect. Check your connection and try again.';
    }
    if (problem) {
      setError(problem);
      setLoading(false);
      return;
    }
    // A full page load, so nothing from before signing in is left on screen
    window.location.assign(next);
  }

  const signingIn = tab === 'signin';
  return (
    <div className="min-h-screen bg-gradient-to-br from-slate-900 via-emerald-900 to-teal-900 flex items-center justify-center p-4">
      <div className="bg-white rounded-2xl shadow-2xl p-6 sm:p-8 w-full max-w-md">
        <div className="text-center mb-6">
          {venue?.logo_url ? (
            <img src={venue.logo_url} alt="" className="mx-auto mb-4 h-14 w-14 rounded-xl object-contain" />
          ) : (
            <div className="text-5xl mb-4">🎱</div>
          )}
          <h1 className="text-3xl font-black text-slate-800 break-words">{venue?.name ?? (signingIn ? 'Welcome Back' : 'Join In')}</h1>
          <p className="text-slate-600">
            {venue ? 'Sign in to check in and play'
              : venue === null ? 'That QR code no longer works. Ask for the new one.'
              : signingIn ? 'Sign in to your league or venue'
              : 'Create your free player account'}
          </p>
        </div>

        <div className="mb-6 flex border-b border-slate-200">
          {(['signin', 'signup'] as const).map((value) => (
            <button
              key={value}
              type="button"
              aria-pressed={tab === value}
              onClick={() => { setTab(value); setError(''); }}
              className={`-mb-px flex-1 border-b-2 py-3 font-semibold transition-colors ${
                tab === value ? 'border-emerald-600 text-emerald-600' : 'border-transparent text-slate-500 hover:text-slate-700'
              }`}
            >
              {value === 'signin' ? 'Sign In' : 'Sign Up'}
            </button>
          ))}
        </div>

        {error && (
          <div role="alert" className="mb-4 bg-red-50 border border-red-200 text-red-700 px-4 py-3 rounded-lg text-sm">
            {error}
          </div>
        )}

        <SocialButtons next={next} onError={setError} />

        <form onSubmit={handleSubmit} className="space-y-4">
          {!signingIn && (
            <div>
              <label htmlFor="name" className={label}>Your Name</label>
              <input id="name" name="name" required maxLength={80} autoComplete="name" value={name} onChange={(e) => setName(e.target.value)} className={field} placeholder="What players call you" />
            </div>
          )}
          <div>
            <label htmlFor="email" className={label}>Email</label>
            <input id="email" name="email" type="email" required autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} className={field} placeholder="you@example.com" />
          </div>
          <div>
            <label htmlFor="password" className={label}>Password</label>
            <input
              id="password"
              name="password"
              type="password"
              required
              minLength={signingIn ? undefined : 8}
              autoComplete={signingIn ? 'current-password' : 'new-password'}
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              className={field}
              placeholder={signingIn ? '••••••••' : 'Minimum 8 characters'}
            />
          </div>

          {signingIn && (
            <div className="text-right">
              <Link
                href={next === START ? '/forgot-password' : `/forgot-password?next=${encodeURIComponent(next)}`}
                className="text-sm text-emerald-600 hover:text-emerald-700"
              >
                Forgot password?
              </Link>
            </div>
          )}

          <button
            type="submit"
            disabled={loading}
            className="w-full py-4 bg-emerald-600 text-white font-bold rounded-xl hover:bg-emerald-700 disabled:opacity-50 disabled:cursor-not-allowed transition-colors"
          >
            {signingIn ? (loading ? 'Signing in...' : 'Sign In') : (loading ? 'Creating account...' : 'Create Account')}
          </button>
        </form>

        {!joinCode && (
          <p className="mt-6 text-center text-slate-600">
            Run a league?{' '}
            <Link href="/signup" className="text-emerald-600 hover:text-emerald-700 font-semibold">
              Start Free Trial
            </Link>
          </p>
        )}
        <p className="mt-4 text-center text-xs text-slate-500">
          <Link href="/terms" className="underline">Terms</Link>{' · '}
          <Link href="/privacy" className="underline">Privacy Policy</Link>
        </p>
      </div>
    </div>
  );
}
