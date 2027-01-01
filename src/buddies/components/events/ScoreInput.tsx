import Button from '@/buddies/components/ui/Button';
import Input from '@/buddies/components/ui/Input';

export const parseScore = (text: string) => (/^-?\d{1,3}$/.test(text) ? Number(text) : undefined);

interface ScoreInputProps {
  id: string;
  label: string;
  value: string;
  onChange: (value: string) => void;
  autoFocus?: boolean;
}

/** A score that can be below zero. */
export default function ScoreInput({ id, label, value, onChange, autoFocus }: ScoreInputProps) {
  return (
    <div className="flex items-end gap-2">
      <div className="min-w-0 flex-1">
        <Input
          id={id}
          label={label}
          inputMode="numeric"
          autoFocus={autoFocus}
          value={value}
          onFocus={(e) => e.target.select()}
          onChange={(e) => onChange((e.target.value.trim().startsWith('-') ? '-' : '') + e.target.value.replace(/\D/g, '').slice(0, 3))}
        />
      </div>
      {/* Number keypads on phones have no minus sign */}
      <Button type="button" variant="secondary" aria-label="Below zero" aria-pressed={value.startsWith('-')} onClick={() => onChange(value.startsWith('-') ? value.slice(1) : `-${value}`)}>
        +/−
      </Button>
    </div>
  );
}
