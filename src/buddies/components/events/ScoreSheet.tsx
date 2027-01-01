'use client';

import { useCallback, useState } from 'react';
import { ChevronDown } from 'lucide-react';
import Card from '@/buddies/components/ui/Card';
import { useLoad } from '@/buddies/hooks/useLoad';
import { listGameHands, type EventDetail, type EventGame } from '@/buddies/lib/venues/events';
import { callLabel, plain, sheetRows, signed, type Hand } from '@/buddies/lib/venues/pepper';

const nameOf = (event: EventDetail, entry: number) => event.entries.find((e) => e.entry === entry)?.name ?? 'Former player';

/** A row for each hand: who bid what, what each team scored, and their totals so far. */
export default function ScoreSheet({ event, sides, hands }: { event: EventDetail; sides: readonly [number, number]; hands: Hand[] }) {
  return (
    <table data-testid="score-sheet" className="w-full table-fixed text-sm text-gray-900 dark:text-white">
      <thead>
        <tr className="border-b border-gray-200 text-xs text-gray-500 dark:border-gray-700 dark:text-gray-400">
          <th scope="col" className="w-[34%] px-3 py-2 text-left font-medium">Hand</th>
          {sides.map((entry) => <th key={entry} scope="col" className="truncate px-3 py-2 text-right font-medium">{nameOf(event, entry)}</th>)}
        </tr>
      </thead>
      <tbody className="divide-y divide-gray-100 dark:divide-gray-700">
        {sheetRows(hands, sides).map(({ hand, number, scored, total }) => (
          <tr key={hand.id}>
            <th scope="row" className="px-3 py-2 text-left font-normal">
              {number && <span className="block font-medium">{number}</span>}
              <span className="block text-xs text-gray-500 dark:text-gray-400">{number ? callLabel(hand) : 'Score set'}{number && (hand.call === 'bid' || hand.taken < hand.tricks) && `, took ${hand.taken}`}</span>
            </th>
            {sides.map((entry, i) => (
              <td key={entry} className="whitespace-nowrap px-3 py-2 text-right tabular-nums">
                {number && <span className={`mr-3 ${scored[i] < 0 ? 'text-red-600 dark:text-red-400' : entry === hand.bidder ? 'font-medium text-green-700 dark:text-green-400' : 'text-gray-500 dark:text-gray-400'}`}>
                  {signed(scored[i])}
                </span>}{' '}
                <span className="inline-block w-8 text-lg font-bold">{plain(total[i])}</span>
              </td>
            ))}
          </tr>
        ))}
      </tbody>
    </table>
  );
}

/** The sheet of a finished game. */
export function SavedSheet({ event, game, className = '' }: { event: EventDetail; game: EventGame; className?: string }) {
  const { data, error } = useLoad(useCallback(() => listGameHands(game.id), [game.id]));
  const [one, two] = game.sides.map((s) => s.entry);
  if (one === null || two === null) return null;
  return (
    <Card padding="none" className={className}>
      {data && data.length > 0 ? <ScoreSheet event={event} sides={[one, two]} hands={data} />
        : <p className="p-3 text-sm text-gray-500">{data ? 'Only the final score was entered.' : error || 'Loading...'}</p>}
    </Card>
  );
}

/** A finished game in a list. Opens to its score sheet. */
export function PastGame({ event, game }: { event: EventDetail; game: EventGame }) {
  const [open, setOpen] = useState(false);
  const winner = game.sides.find((s) => s.won);
  const loser = game.sides.find((s) => !s.won);
  return (
    <div>
      <button aria-expanded={open} onClick={() => setOpen(!open)} className="flex min-h-[2.75rem] w-full items-center gap-2 px-4 py-2 text-left text-sm text-gray-600 dark:text-gray-300">
        <span className="tabular-nums text-gray-400">{game.position}</span>
        <span className="min-w-0 flex-1">
          <span className="font-medium text-gray-900 dark:text-white">{winner?.name}</span> beat {loser?.name} {winner?.score} to {loser?.score}
        </span>
        <ChevronDown className={`h-4 w-4 shrink-0 text-gray-400 ${open ? 'rotate-180' : ''}`} />
      </button>
      {open && <div className="px-3 pb-3"><SavedSheet event={event} game={game} /></div>}
    </div>
  );
}
