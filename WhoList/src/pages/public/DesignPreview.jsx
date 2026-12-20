import { useState } from 'react';
import { Users } from 'lucide-react';
import Button from '../../components/ui/Button';
import Input from '../../components/ui/Input';
import Modal from '../../components/ui/Modal';
import Loading from '../../components/ui/Loading';
import EmptyState from '../../components/ui/EmptyState';
import ErrorState from '../../components/ui/ErrorState';
import { isSupabaseConfigured } from '../../lib/supabaseClient';
import { BRAND_NAME } from '../../lib/constants';

// Temporary page to check the design system. It is replaced by the real Landing page (Page 1).
export default function DesignPreview() {
  const [open, setOpen] = useState(false);

  return (
    <div className="mx-auto max-w-4xl space-y-10 px-4 py-12 sm:px-6">
      <header>
        <h1 className="text-4xl font-bold">{BRAND_NAME} design system</h1>
        <p className="mt-2 text-muted">
          Supabase connection:{' '}
          <span className={isSupabaseConfigured ? 'text-success' : 'text-danger'}>
            {isSupabaseConfigured ? 'configured' : 'not configured (.env missing)'}
          </span>
        </p>
      </header>

      <section className="space-y-3">
        <h2 className="text-2xl font-semibold">Buttons</h2>
        <div className="flex flex-wrap gap-3">
          <Button>Primary</Button>
          <Button variant="secondary">Secondary</Button>
          <Button variant="ghost">Ghost</Button>
          <Button variant="danger">Danger</Button>
          <Button loading>Loading</Button>
          <Button size="sm">Small</Button>
          <Button size="lg">Large</Button>
        </div>
      </section>

      <section className="space-y-3">
        <h2 className="text-2xl font-semibold">Inputs</h2>
        <div className="grid gap-4 sm:grid-cols-2">
          <Input label="Full name" placeholder="Your name" />
          <Input label="Username" placeholder="your_name" error="This username is taken" />
        </div>
      </section>

      <section className="space-y-3">
        <h2 className="text-2xl font-semibold">Card and modal</h2>
        <div className="animate-rise rounded-2xl border border-border bg-surface p-6 shadow-card transition hover:-translate-y-0.5">
          <h3 className="text-lg font-semibold">A sample card</h3>
          <p className="mt-1 text-sm text-muted">Cards use the surface color, a soft border and a gentle hover lift.</p>
          <Button className="mt-4" onClick={() => setOpen(true)}>Open modal</Button>
        </div>
        <Modal
          open={open}
          onClose={() => setOpen(false)}
          title="Sample modal"
          footer={<Button onClick={() => setOpen(false)}>Done</Button>}
        >
          <p className="text-sm text-muted">Press Esc or click outside to close.</p>
        </Modal>
      </section>

      <section className="space-y-3">
        <h2 className="text-2xl font-semibold">States</h2>
        <Loading />
        <EmptyState icon={Users} title="No lists yet" description="Create your first list to get started." action={<Button>Create list</Button>} />
        <ErrorState message="We could not load this list." onRetry={() => {}} />
      </section>
    </div>
  );
}
