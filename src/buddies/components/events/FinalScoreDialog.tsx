'use client';

import { useState } from 'react';
import Button from '@/buddies/components/ui/Button';
import Input from '@/buddies/components/ui/Input';
import Modal from '@/buddies/components/ui/Modal';
import type { FinalScore } from '@/buddies/lib/venues/events';
import ScoreInput, { parseScore } from './ScoreInput';

interface FormProps {
  winner: string;
  loser: string;
  playTo: number | null;
  onSave: (score: FinalScore) => void;
}

function Form({ winner, loser, playTo, onSave }: FormProps) {
  const [won, setWon] = useState(playTo === null ? '' : String(playTo));
  const [lost, setLost] = useState('');
  const score = [parseScore(won), parseScore(lost)];
  const wrong = score[0] !== undefined && score[1] !== undefined && score[0] <= score[1];
  return (
    <form
      className="space-y-4"
      onSubmit={(e) => {
        e.preventDefault();
        if (score[0] !== undefined && score[1] !== undefined && !wrong) onSave([score[0], score[1]]);
      }}
    >
      <Input id="winner-score" label={`${winner} (won)`} inputMode="numeric" value={won} onChange={(e) => setWon(e.target.value.replace(/\D/g, '').slice(0, 3))} />
      <ScoreInput id="loser-score" label={loser} autoFocus value={lost} onChange={setLost} />
      {wrong && <p role="alert" className="text-sm text-red-500">The winner needs the higher score.</p>}
      <Button type="submit" className="w-full" disabled={score[0] === undefined || score[1] === undefined || wrong}>Save Score</Button>
    </form>
  );
}

/** Asks for the score of a finished card game. Open while winner is set. */
export default function FinalScoreDialog({ winner, onClose, ...rest }: Omit<FormProps, 'winner'> & { winner: string | null; onClose: () => void }) {
  return (
    <Modal isOpen={winner !== null} onClose={onClose} title="Final score">
      {winner !== null && <Form winner={winner} {...rest} />}
    </Modal>
  );
}
