'use client';

import { useEffect, useRef, useState } from 'react';
import Link from 'next/link';
import { createClient } from '@/lib/supabase/client';
import { safeNext } from '@/lib/next-path';
import { updatePassword } from '../login/actions';

/** Signs in with the link from the email. Someone already signed in can also change their password here. */
async function openLink(hash: string) {
  const supabase = createClient();
  const link = new URLSearchParams(hash.replace(/^#/, ''));
  const access_token = link.get('access_token');
  const refresh_token = link.get('refresh_token');
  if (link.get('type') === 'recovery' && access_token && refresh_token) {
    const { error } = await supabase.auth.setSession({ access_token, refresh_token });
    return !error;
  }
  if (link.has('error')) return false;
  const { data } = await supabase.auth.getUser();
  return Boolean(data.user);
}

export default function ResetPasswordPage({ searchParams }: { searchParams: { next?: string } }) {
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);
  const [link, setLink] = useState<'checking' | 'good' | 'bad'>('checking');
  const opened = useRef(false);

  useEffect(() => {
    if (opened.current) return;
    opened.current = true;
    const { hash, pathname, search } = window.location;
    // The link signs people in, so it does not stay in the address bar
    window.history.replaceState(null, '', pathname + search);
    openLink(hash).then((ok) => setLink(ok ? 'good' : 'bad'), () => setLink('bad'));
  }, []);

  async function handleSubmit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setError('');
    setLoading(true);

    const formData = new FormData(e.currentTarget);
    const password = formData.get('password') as string;
    const confirm = formData.get('confirm') as string;

    if (password !== confirm) {
      setError('Passwords do not match');
      setLoading(false);
      return;
    }

    const result = await updatePassword(formData);

    if (result?.error) {
      setError(result.error);
      setLoading(false);
    } else {
      window.location.assign(safeNext(searchParams.next));
    }
  }

  return (
    <div className="min-h-screen bg-gradient-to-br from-slate-900 via-emerald-900 to-teal-900 flex items-center justify-center p-4">
      <div className="bg-white rounded-2xl shadow-2xl p-8 w-full max-w-md">
        <div className="text-center mb-8">
          <div className="text-5xl mb-4">🎱</div>
          <h1 className="text-3xl font-black text-slate-800">New Password</h1>
          <p className="text-slate-600">Choose a new password for your account</p>
        </div>

        {link === 'checking' && <p className="text-center text-slate-600">Checking your link...</p>}
        {link === 'bad' && (
          <div role="alert" className="bg-red-50 border border-red-200 text-red-700 px-4 py-3 rounded-lg text-sm">
            This link no longer works. It can be used once, and only for a short time.{' '}
            <Link href="/forgot-password" className="font-semibold underline">Get a new link</Link>
          </div>
        )}
        {link === 'good' && <form onSubmit={handleSubmit} className="space-y-4">
          <div>
            <label htmlFor="password" className="block text-sm font-medium text-slate-700 mb-1">
              New Password
            </label>
            <input
              id="password"
              name="password"
              type="password"
              required
              minLength={8}
              autoComplete="new-password"
              className="w-full px-4 py-3 border-2 border-slate-300 rounded-lg focus:border-emerald-500 focus:outline-none"
              placeholder="••••••••"
            />
          </div>

          <div>
            <label htmlFor="confirm" className="block text-sm font-medium text-slate-700 mb-1">
              Confirm Password
            </label>
            <input
              id="confirm"
              name="confirm"
              type="password"
              required
              minLength={8}
              autoComplete="new-password"
              className="w-full px-4 py-3 border-2 border-slate-300 rounded-lg focus:border-emerald-500 focus:outline-none"
              placeholder="••••••••"
            />
          </div>

          {error && (
            <div className="bg-red-50 border border-red-200 text-red-700 px-4 py-3 rounded-lg text-sm">
              {error}
            </div>
          )}

          <button
            type="submit"
            disabled={loading}
            className="w-full py-4 bg-emerald-600 text-white font-bold rounded-xl hover:bg-emerald-700 disabled:opacity-50 disabled:cursor-not-allowed transition-colors"
          >
            {loading ? 'Updating...' : 'Update Password'}
          </button>
        </form>}

        <p className="mt-6 text-center text-slate-600">
          <Link href="/login" className="text-emerald-600 hover:text-emerald-700 font-semibold">
            Back to Sign In
          </Link>
        </p>
      </div>
    </div>
  );
}
