import { Link } from 'react-router-dom';
import Logo from './Logo';
import { BRAND_NAME, BRAND_TAGLINE } from '../../lib/constants';

export default function Footer() {
  return (
    <footer className="border-t border-border bg-surface-2/50">
      <div className="mx-auto flex max-w-6xl flex-col gap-6 px-4 py-10 sm:flex-row sm:items-center sm:justify-between sm:px-6">
        <div className="space-y-2">
          <Logo />
          <p className="text-sm text-muted">{BRAND_TAGLINE}</p>
        </div>
        <nav className="flex flex-wrap gap-x-6 gap-y-2 text-sm text-muted" aria-label="Footer">
          <Link to="/login" className="hover:text-text">Log in</Link>
          <Link to="/register" className="hover:text-text">Create account</Link>
          <Link to="/terms" className="hover:text-text">Terms</Link>
          <Link to="/privacy" className="hover:text-text">Privacy</Link>
        </nav>
      </div>
      <div className="border-t border-border py-4 text-center text-xs text-muted">
        © {new Date().getFullYear()} {BRAND_NAME}. All rights reserved.
      </div>
    </footer>
  );
}
