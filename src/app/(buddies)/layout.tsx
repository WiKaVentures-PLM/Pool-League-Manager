import type { Metadata, Viewport } from 'next';
import AppShell from '@/buddies/components/layout/AppShell';
import { AuthProvider } from '@/buddies/contexts/AuthContext';
import { ThemeProvider } from '@/buddies/contexts/ThemeContext';
import { VenueProvider } from '@/buddies/contexts/VenueContext';

export const metadata: Metadata = {
  title: { absolute: 'Bar Room Buddies' },
  description: 'Games, scores and stats at your venue',
  robots: { index: false },
};

export const viewport: Viewport = {
  width: 'device-width',
  initialScale: 1,
  maximumScale: 1,
  userScalable: false,
  themeColor: '#030712',
};

/** Bar Room Buddies: venues, their games and their TVs. */
export default function BuddiesLayout({ children }: { children: React.ReactNode }) {
  return (
    <ThemeProvider>
      <AuthProvider>
        <VenueProvider>
          <AppShell>{children}</AppShell>
        </VenueProvider>
      </AuthProvider>
    </ThemeProvider>
  );
}
