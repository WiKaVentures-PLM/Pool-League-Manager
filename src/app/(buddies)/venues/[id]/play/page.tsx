'use client';

import { useCallback } from 'react';
import Link from 'next/link';
import { useParams } from 'next/navigation';
import PageWrapper from '@/buddies/components/layout/PageWrapper';
import GameTiles from '@/buddies/components/events/GameTiles';
import BackLink from '@/buddies/components/ui/BackLink';
import LoadState from '@/buddies/components/ui/LoadState';
import { useLoad } from '@/buddies/hooks/useLoad';
import { listEvents, listGameTypes } from '@/buddies/lib/venues/events';

export default function PlayPage() {
  const { id } = useParams<{ id: string }>();
  const { data, error, reload } = useLoad(useCallback(async () => {
    const [types, active] = await Promise.all([listGameTypes(id), listEvents(id, { active: true, limit: 50 })]);
    return { types, active };
  }, [id]));
  return (
    <PageWrapper>
      <BackLink href={`/venues/${id}`}>Venue</BackLink>
      <h1 className="text-xl font-bold text-gray-900 dark:text-white mb-4">What are you playing?</h1>
      {data ? <GameTiles placeId={id} types={data.types} active={data.active} /> : <LoadState error={error} retry={() => void reload()} />}
      <Link href={`/venues/${id}/game-types`} className="mt-4 block text-sm text-center font-medium text-green-700 dark:text-green-400 py-2">
        Games and rules
      </Link>
    </PageWrapper>
  );
}
