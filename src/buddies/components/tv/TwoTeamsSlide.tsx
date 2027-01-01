import type { ReactNode } from 'react';
import { Crown } from 'lucide-react';
import { hasFinalScore, type EventDetail, type SideNumber } from '@/buddies/lib/venues/events';
import { callLabel, handsOf, plain, sheetRows, signed, totalOf, type SheetRow } from '@/buddies/lib/venues/pepper';
import { tableRecords } from '@/buddies/lib/venues/open-table';
import { TEAM_COLORS } from '@/buddies/components/events/TeamScore';
import FitName from './FitName';
import { FooterCard, Names, Panel, TEAM_TONES, Versus, nameOf } from './parts';

const SHEET_ROWS = 13;
const games = (count: number) => `${count} game${count === 1 ? '' : 's'} won`;

/** Pepper: each team's score in the game on now, and the score sheet between them. Uses the bottom row
 * too; below goes under the first team, and the QR code under the second. */
export function PepperSlide({ event, sides, king, below }: { event: EventDetail; sides: readonly [number, number]; king?: number; below?: ReactNode }) {
  const total = totalOf(event, sides);
  const all = sheetRows(handsOf(event, sides), sides);
  // The latest hands, as many as fit
  const rows = all.slice(-SHEET_ROWS);
  const wins = (entry: number) => event.games.filter((g) => g.sides.some((s) => s.entry === entry && s.won)).length;
  const panel = (i: 0 | 1) => {
    const entry = sides[i];
    const side = (i + 1) as SideNumber;
    return (
      <Panel tone={entry === king ? 'gold' : TEAM_TONES[side]} data-testid={`tv-team-${side}`} className="flex flex-col items-center justify-center gap-3 px-5 py-4 text-center">
        <Names event={event} entry={entry} />
        <p data-testid={`tv-total-${side}`} className="text-[8.5rem] font-black leading-none tabular-nums">{plain(total[i])}</p>
        {event.kind === 'open_table' && (
          <p className="flex items-center gap-2 text-2xl font-bold text-gray-300">
            {entry === king && <><Crown className="h-8 w-8 shrink-0 text-yellow-400" fill="currentColor" /><span className="text-yellow-400">King</span></>}
            {games(wins(entry))}
          </p>
        )}
      </Panel>
    );
  };
  const cell = (row: SheetRow, i: 0 | 1) => (
    <td className={`whitespace-nowrap tabular-nums ${i === 0 ? 'text-left' : 'text-right'}`}>
      {i === 0 && <span className="inline-block w-14 text-3xl font-black">{plain(row.total[0])}</span>}
      <span className={`inline-block w-12 text-xl font-bold ${row.scored[i] < 0 ? 'text-red-400' : 'text-gray-300'}`}>{row.number && signed(row.scored[i])}</span>
      {i === 1 && <span className="inline-block w-14 text-3xl font-black">{plain(row.total[1])}</span>}
    </td>
  );
  return (
    <div className="grid h-full min-w-0 grid-cols-[minmax(0,1fr)_25rem_minmax(0,1fr)] grid-rows-[minmax(0,1fr)_12rem] gap-5">
      {panel(0)}
      <Panel data-testid="tv-sheet" className="row-span-2 flex flex-col overflow-hidden px-4 py-3">
        {rows.length === 0 ? <p className="my-auto text-center text-2xl text-gray-400">First hand</p> : (
          <table className="w-full table-fixed">
            <tbody>
              {rows.map((row, r) => (
                <tr key={row.hand.id} className={`h-10 ${r > 0 ? 'border-t border-gray-800' : ''} ${r === rows.length - 1 ? 'bg-white/10' : ''}`}>
                  {cell(row, 0)}
                  <td className="w-36 truncate text-center text-base font-semibold leading-tight text-gray-400">
                    {callLabel(row.hand)}
                  </td>
                  {cell(row, 1)}
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </Panel>
      {panel(1)}
      <div className="flex min-w-0">{below ?? <FooterCard wide label="To win">First to {event.play_to}</FooterCard>}</div>
    </div>
  );
}

/** The same two teams all night: everything they have scored, added up. */
export function TwoTeamsSlide({ event }: { event: EventDetail }) {
  const records = tableRecords(event);
  return (
    <Versus>
      {event.state!.table.map((entry, i) => {
        const record = records.find((r) => r.entry === entry);
        const side = (i + 1) as SideNumber;
        return (
          <Panel key={entry} tone={TEAM_TONES[side]} data-testid={`tv-team-${side}`} className="flex flex-col items-center justify-center gap-3 px-10 py-4 text-center">
            <Names event={event} entry={entry} />
            <p className="text-[8.5rem] font-black leading-none tabular-nums">{record?.points ?? 0}</p>
            <p className="text-3xl font-bold text-gray-300">{games(record?.wins ?? 0)}</p>
          </Panel>
        );
      })}
    </Versus>
  );
}

/** The last few games. */
export function twoTeamsFooter(event: EventDetail, most = 3) {
  const last = event.games.slice(-most).reverse();
  if (last.length === 0) return <FooterCard wide label="First game">Scores add up all night</FooterCard>;
  const { table } = event.state!;
  return (
    <>
      {last.map((game, i) => (
        <FooterCard key={game.id} label={i === 0 ? `Last game (${game.position})` : `Game ${game.position}`} tone={i === 0 ? 'green' : 'plain'}>
          {table.map((entry, side) => {
            const result = game.sides.find((s) => s.entry === entry);
            return (
              <div key={entry} className={`flex items-center justify-between gap-3 text-2xl ${result?.won ? TEAM_COLORS[(side + 1) as SideNumber] : 'text-gray-400'}`}>
                <div className="min-w-0 flex-1"><FitName>{nameOf(event, entry)}</FitName></div>
                {hasFinalScore(event) && <span className="tabular-nums">{result?.score}</span>}
              </div>
            );
          })}
        </FooterCard>
      ))}
    </>
  );
}
