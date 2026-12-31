'use client';

import { usePathname } from 'next/navigation';
import Header from './Header';
import BottomNav from './BottomNav';

export default function AppShell({ children }: { children: React.ReactNode }) {
  const pathname = usePathname();
  // Checking in has nowhere else to go yet, and a TV shows only its screen
  if (pathname === '/tv' || pathname.startsWith('/join/')) {
    return <>{children}</>;
  }

  return (
    <>
      <Header />
      <main>{children}</main>
      <BottomNav />
    </>
  );
}
