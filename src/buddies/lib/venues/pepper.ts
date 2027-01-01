import type { EventDetail, EventGame } from './events';

/** little and big: a call to take every trick, for LITTLE or BIG points. */
export type Call = 'bid' | 'little' | 'big';

/** A row on the score sheet. */

export interface Hand {
  id: string;
  number: number;
  /** Both are entries. When the score was set, just the two teams. */
  bidder: number;
  other: number;
  /** set: someone typed in the score. The points are the difference it made. */
  call: Call | 'set';
  /** What a missed bid costs. */
  bid: number;
  /** Tricks the bidding team took. */
  taken: number;
  tricks: number;
  bidder_points: number;
  other_points: number;
}

export type NewHand = Omit<Hand, 'bidder_points' | 'other_points' | 'call'> & { call: Call };

type Sides = readonly [number, number];

/** 24 cards between four people. */
export const USUAL_TRICKS = 6;

const LITTLE = 7;
const BIG = 14;
export const bidValue = (call: Call, bid: number) => (call === 'bid' ? bid : call === 'little' ? LITTLE : BIG);

/** What the bidding team and the other team score. The database works it out the same way. */
export function scoreHand(call: Call, bid: number, taken: number, tricks: number): [number, number] {
  const value = bidValue(call, bid);
  const made = taken >= (call === 'bid' ? bid : tricks);
  return [made ? (call === 'bid' ? taken : value) : -value, tricks - taken];
}

/** The hands so far of the game these two are playing. */
export const handsOf = (event: Pick<EventDetail, 'hands'>, sides: Sides) =>
  event.hands.filter((h) => sides.includes(h.bidder) && sides.includes(h.other));

export interface SheetRow {
  hand: Hand;
  /** Counts only hands that were played. Null when the score was set. */
  number: number | null;
  /** For each side: what this hand gave them, and their total after it. */
  scored: [number, number];
  total: [number, number];
}

/** The score sheet: each hand, with the running total. */
export function sheetRows(hands: Hand[], sides: Sides): SheetRow[] {
  let total: [number, number] = [0, 0];
  let played = 0;
  return hands.map((hand) => {
    const number = hand.call === 'set' ? null : ++played;
    const scored = sides.map((side) => (side === hand.bidder ? hand.bidder_points : hand.other_points)) as [number, number];
    total = [total[0] + scored[0], total[1] + scored[1]];
    return { hand, number, scored, total };
  });
}

export const totalOf = (event: Pick<EventDetail, 'hands'>, sides: Sides): [number, number] =>
  sheetRows(handsOf(event, sides), sides).at(-1)?.total ?? [0, 0];

/** The score of a match that is being played by the hand. Null when it is not. */
export function liveScores(event: Pick<EventDetail, 'hands' | 'scoring'>, game: EventGame): [number, number] | null {
  const [one, two] = game.sides.map((s) => s.entry);
  if (event.scoring !== 'pepper' || game.status !== 'scheduled' || one === null || two === null) return null;
  return handsOf(event, [one, two]).length > 0 ? totalOf(event, [one, two]) : null;
}

export const plain = (points: number) => (points < 0 ? `−${-points}` : `${points}`);
export const signed = (points: number) => (points > 0 ? `+${points}` : plain(points));

export const callLabel = (hand: Pick<Hand, 'call' | 'bid'>) =>
  (hand.call === 'bid' ? `bid ${hand.bid}` : hand.call === 'little' ? 'little pepper' : hand.call === 'big' ? 'big pepper' : 'score set');
