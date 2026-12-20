import { Link } from 'react-router-dom';
import { BRAND_NAME } from '../../lib/constants';

export default function Logo({ to = '/' }) {
  return (
    <Link to={to} className="flex items-center gap-2.5 font-display text-xl font-bold">
      <span className="grid h-8 w-8 place-items-center rounded-xl bg-brand text-brand-fg" aria-hidden="true">
        <svg viewBox="0 0 24 24" className="h-5 w-5" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round">
          <circle cx="9" cy="12" r="5" />
          <circle cx="15" cy="12" r="5" />
        </svg>
      </span>
      {BRAND_NAME}
    </Link>
  );
}
