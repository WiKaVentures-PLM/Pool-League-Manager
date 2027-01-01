'use client';

import { useState } from 'react';
import { Undo2 } from 'lucide-react';
import { v4 as uuid } from 'uuid';
import Button from '@/buddies/components/ui/Button';
import Card from '@/buddies/components/ui/Card';
import Modal from '@/buddies/components/ui/Modal';
import Stepper from '@/buddies/components/ui/Stepper';
import type { EventActions } from '@/buddies/hooks/useEvent';
import { recordHand, setScore, undoHand, type EventDetail } from '@/buddies/lib/venues/events';
import { USUAL_TRICKS, bidValue, handsOf, plain, scoreHand, signed, totalOf, type Call, type NewHand } from '@/buddies/lib/venues/pepper';
import Saving from './Saving';
import ScoreInput, { parseScore } from './ScoreInput';
import ScoreSheet from './ScoreSheet';
import TeamPlayers from './TeamPlayers';

interface HandFormProps {
  bidder: string;
  other: string;
  tricks: number;
  onSave: (hand: Pick<NewHand, 'call' | 'bid' | 'taken' | 'tricks'>) => void;
}

function HandForm({ bidder, other, tricks: usual, onSave }: HandFormProps) {
  const [tricks, setTricks] = useState(usual);
  const [bid, setBid] = useState<{ call: Call; bid: number } | null>(null);
  const [taken, setTaken] = useState<number | null>(null);
  const tile = (on: boolean) => `min-h-[3rem] rounded-lg border px-2 py-2 text-center text-gray-900 dark:text-white ${
    on ? 'border-green-600 bg-green-50 ring-1 ring-green-600 dark:bg-green-900/30' : 'border-gray-300 dark:border-gray-600'}`;
  const points = bid && taken !== null ? scoreHand(bid.call, bid.bid, taken, tricks) : null;
  return (
    <div className="max-h-[75vh] space-y-4 overflow-y-auto p-0.5">
      <fieldset>
        <legend className="mb-1 text-sm font-medium text-gray-700 dark:text-gray-300">What did they bid?</legend>
        <div className="grid grid-cols-4 gap-2">
          {Array.from({ length: tricks - 1 }, (_, i) => i + 1).map((n) => (
            <button key={n} type="button" aria-label={`Bid ${n}`} aria-pressed={bid?.call === 'bid' && bid.bid === n} onClick={() => setBid({ call: 'bid', bid: n })} className={`${tile(bid?.call === 'bid' && bid.bid === n)} text-lg font-semibold tabular-nums`}>
              {n}
            </button>
          ))}
        </div>
        <div className="mt-2 grid grid-cols-2 gap-2">
          {(['little', 'big'] as const).map((call) => (
            <button key={call} type="button" aria-pressed={bid?.call === call} onClick={() => { setBid({ call, bid: 0 }); setTaken(tricks); }} className={`${tile(bid?.call === call)}`}>
              <span className="block text-sm font-semibold">{call === 'little' ? 'Little Pepper' : 'Big Pepper'}</span>
              <span className="block text-xs text-gray-500 dark:text-gray-400">All {tricks}, for {bidValue(call, 0)}</span>
            </button>
          ))}
        </div>
      </fieldset>
      <fieldset>
        <legend className="mb-1 text-sm font-medium text-gray-700 dark:text-gray-300">How many tricks did they take?</legend>
        <div className="grid grid-cols-5 gap-2">
          {Array.from({ length: tricks + 1 }, (_, n) => (
            <button key={n} type="button" aria-label={`Took ${n}`} aria-pressed={taken === n} onClick={() => setTaken(n)} className={`${tile(taken === n)} text-lg font-semibold tabular-nums`}>{n}</button>
          ))}
        </div>
      </fieldset>
      <Stepper label="Tricks in a hand" value={tricks} min={2} max={24} onChange={(next) => { setTricks(next); setBid(null); setTaken(null); }} />
      {points && (
        <p data-testid="hand-result" className="text-center text-sm text-gray-700 dark:text-gray-300">
          <span className={`font-semibold ${points[0] < 0 ? 'text-red-600 dark:text-red-400' : 'text-green-700 dark:text-green-400'}`}>{bidder} {signed(points[0])}</span>, {other} {signed(points[1])}
        </p>
      )}
      <Button size="lg" className="w-full" disabled={!points} onClick={() => onSave({ call: bid!.call, bid: bid!.bid, taken: taken!, tricks })}>
        {!bid ? 'Pick the bid' : taken === null ? 'Pick the tricks' : 'Save Hand'}
      </Button>
    </div>
  );
}

interface ScoreFormProps {
  names: [string, string];
  score: [number, number];
  target: number;
  actions: EventActions;
  onSave: (score: [number, number]) => void;
}

function ScoreForm({ names, score, target, actions, onSave }: ScoreFormProps) {
  const [text, setText] = useState(score.map(String));
  const [one, two] = text.map(parseScore);
  const ends = one !== undefined && two !== undefined && one !== two && Math.max(one, two) >= target;
  const same = one === score[0] && two === score[1];
  return (
    <form className="space-y-4" onSubmit={(e) => { e.preventDefault(); if (one !== undefined && two !== undefined && !ends && !same) onSave([one, two]); }}>
      {names.map((name, i) => (
        <ScoreInput key={i} id={`set-score-${i + 1}`} label={name} value={text[i]} onChange={(next) => setText(text.map((old, n) => (n === i ? next : old)))} />
      ))}
      {ends && <p role="alert" className="text-sm text-red-500">{target} or more wins the game. Use Enter Final Score for that.</p>}
      {actions.error && <p role="alert" className="text-sm text-red-500">{actions.error}</p>}
      <Button type="submit" className="w-full" disabled={actions.busy || one === undefined || two === undefined || ends || same}>Save Score</Button>
    </form>
  );
}

interface PepperScorerProps {
  event: EventDetail;
  sides: readonly [number, number];
  actions: EventActions;
  canPlay: boolean;
  /** Someone won without every hand being scored here: asks for the final score. */
  onFinal: (winner: number) => void;
  /** A line under each team's score. */
  note?: (entry: number) => string;
}

/** Scores pepper hand by hand: tap the team that bid. */
export default function PepperScorer({ event, sides, actions, canPlay, onFinal, note }: PepperScorerProps) {
  const [bidder, setBidder] = useState<number | null>(null);
  const [asking, setAsking] = useState(false);
  /** The id of a typed in score, while it is being typed. */
  const [setting, setSetting] = useState<string | null>(null);
  const nameOf = (entry: number) => event.entries.find((e) => e.entry === entry)?.name ?? 'Former player';
  const otherOf = (entry: number) => (entry === sides[0] ? sides[1] : sides[0]);
  const hands = handsOf(event, sides);
  const total = totalOf(event, sides);
  const key = `hand-${sides.join('-')}`;
  const saving = actions.unsaved[key] !== undefined;
  const target = event.play_to ?? 42;
  const tied = total[0] === total[1] && total[0] >= target;
  return (
    <>
      <div className="mb-2 grid grid-cols-2 gap-3">
        {sides.map((entry, i) => (
          <button
            key={entry}
            data-testid={`bid-${i + 1}`}
            disabled={!canPlay || saving}
            onClick={() => { actions.clearError(); setBidder(entry); }}
            className={`flex min-h-[9rem] flex-col items-center justify-center rounded-xl border-2 bg-white p-3 text-center active:bg-green-50 dark:bg-gray-800 dark:active:bg-green-900/30 ${
              total[i] > total[1 - i] ? 'border-green-600' : 'border-gray-200 dark:border-gray-700'}`}
          >
            <span className="max-w-full break-words font-semibold text-gray-900 dark:text-white">{nameOf(entry)}</span>
            <TeamPlayers event={event} entry={entry} className="max-w-full" />
            <span data-testid={`hand-total-${i + 1}`} className="my-1 text-5xl font-bold tabular-nums text-gray-900 dark:text-white">{plain(total[i])}</span>
            {note && <span className="text-xs text-gray-500">{note(entry)}</span>}
          </button>
        ))}
      </div>
      <p role="status" className="mb-3 text-center text-sm">
        {saving ? <Saving /> : <span className="text-gray-500">{tied ? 'Tied, so play another hand. ' : ''}{canPlay ? `Tap the team that bid. First to ${target}.` : `First to ${target}`}</span>}
      </p>
      {hands.length > 0 && (
        <Card padding="none" className="mb-3">
          <ScoreSheet event={event} sides={sides} hands={hands} />
        </Card>
      )}
      {canPlay && (
        <div className="mb-3 grid grid-cols-2 gap-3">
          {hands.length > 0 && (
            <Button variant="secondary" disabled={actions.busy || saving} onClick={() => void actions.run(() => undoHand(event.id, sides, hands.length))}>
              <Undo2 className="mr-1 h-4 w-4" /> {hands[hands.length - 1].call === 'set' ? 'Undo Score Edit' : 'Undo Last Hand'}
            </Button>
          )}
          <Button variant="secondary" disabled={actions.busy || saving} onClick={() => { actions.clearError(); setSetting(uuid()); }}>{hands.length > 0 ? 'Edit Score' : 'Set Starting Score'}</Button>
          <Button variant="ghost" className={`text-gray-600 dark:text-gray-300 ${hands.length > 0 ? 'col-span-2' : ''}`} disabled={actions.busy || saving} onClick={() => setAsking(true)}>Enter Final Score</Button>
        </div>
      )}

      <Modal isOpen={bidder !== null} onClose={() => setBidder(null)} title={bidder === null ? '' : `${nameOf(bidder)} bid`}>
        {bidder !== null && (
          <HandForm
            bidder={nameOf(bidder)}
            other={nameOf(otherOf(bidder))}
            tricks={event.tricks ?? USUAL_TRICKS}
            onSave={(values) => {
              const hand: NewHand = { id: uuid(), number: hands.length + 1, bidder, other: otherOf(bidder), ...values };
              setBidder(null);
              actions.save(key, hand, () => recordHand(event.id, hand));
            }}
          />
        )}
      </Modal>
      <Modal isOpen={setting !== null} onClose={() => { setSetting(null); actions.clearError(); }} title={hands.length > 0 ? 'Edit score' : 'Starting score'}>
        {setting !== null && (
          <ScoreForm
            names={[nameOf(sides[0]), nameOf(sides[1])]}
            score={total}
            target={target}
            actions={actions}
            onSave={async (score) => { if (await actions.run(() => setScore(event.id, setting, hands.length + 1, sides, score))) setSetting(null); }}
          />
        )}
      </Modal>
      <Modal isOpen={asking} onClose={() => setAsking(false)} title="Who won?">
        <div className="grid grid-cols-2 gap-3">
          {sides.map((entry) => (
            <Button key={entry} variant="secondary" className="min-w-0 break-words" onClick={() => { setAsking(false); onFinal(entry); }}>{nameOf(entry)}</Button>
          ))}
        </div>
      </Modal>
    </>
  );
}
