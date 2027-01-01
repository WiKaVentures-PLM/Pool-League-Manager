import { describe, expect, it } from 'vitest';
import { handsOf, scoreHand, sheetRows, signed, totalOf, type Call, type Hand } from './pepper';

const hand = (number: number, bidder: number, other: number, call: Call, bid: number, taken: number): Hand => {
  const [bidder_points, other_points] = scoreHand(call, bid, taken, 6);
  return { id: `${number}-${bidder}`, number, bidder, other, call, bid, taken, tricks: 6, bidder_points, other_points };
};

describe('scoreHand', () => {
  it('gives the tricks when the bid is made', () => expect(scoreHand('bid', 4, 5, 6)).toEqual([5, 1]));
  it('takes the bid when it is missed', () => expect(scoreHand('bid', 4, 3, 6)).toEqual([-4, 3]));
  it('little pepper is 7', () => {
    expect(scoreHand('little', 0, 6, 6)).toEqual([7, 0]);
    expect(scoreHand('little', 0, 5, 6)).toEqual([-7, 1]);
  });
  it('big pepper is 14', () => {
    expect(scoreHand('big', 0, 6, 6)).toEqual([14, 0]);
    expect(scoreHand('big', 0, 5, 6)).toEqual([-14, 1]);
  });
});

describe('the score sheet', () => {
  const hands = [hand(1, 1, 2, 'bid', 4, 5), hand(1, 3, 4, 'bid', 3, 3), hand(2, 2, 1, 'bid', 5, 4)];
  it('keeps a running total for each side', () => {
    const rows = sheetRows(handsOf({ hands }, [2, 1]), [2, 1]);
    expect(rows.map((r) => r.scored)).toEqual([[1, 5], [-5, 2]]);
    expect(rows.map((r) => r.total)).toEqual([[1, 5], [-4, 7]]);
  });
  it('a typed in score is a row without a hand number', () => {
    const set: Hand = { ...hands[0], id: 'set', call: 'set', bidder_points: 20, other_points: 15 };
    const rows = sheetRows([set, hands[0]], [1, 2]);
    expect(rows.map((r) => r.number)).toEqual([null, 1]);
    expect(rows.map((r) => r.total)).toEqual([[20, 15], [25, 16]]);
  });
  it('leaves out other tables', () => expect(totalOf({ hands }, [3, 4])).toEqual([3, 3]));
  it('starts at nothing', () => expect(totalOf({ hands }, [1, 5])).toEqual([0, 0]));
  it('shows the sign', () => expect([5, 0, -4].map(signed)).toEqual(['+5', '0', '−4']));
});
