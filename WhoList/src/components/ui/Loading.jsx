import { Loader2 } from 'lucide-react';
import { cn } from '../../lib/cn';

export default function Loading({ label = 'Loading…', className }) {
  return (
    <div role="status" className={cn('flex flex-col items-center justify-center gap-3 py-16 text-muted', className)}>
      <Loader2 className="h-6 w-6 animate-spin text-brand" aria-hidden="true" />
      <span className="text-sm">{label}</span>
    </div>
  );
}

// Placeholder block for card-shaped content while it loads.
export function Skeleton({ className }) {
  return <div className={cn('animate-pulse rounded-xl bg-surface-2', className)} />;
}
