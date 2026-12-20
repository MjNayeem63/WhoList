# Circlist

A social platform where people build lists of other people. Built with React, Vite, Tailwind CSS and Supabase.

## Run locally

```bash
npm install
cp .env.example .env     # then fill in the two Supabase values
npm run dev
```

## Supabase setup

1. Create a project at supabase.com.
2. SQL Editor: run `supabase/migrations/0001_init.sql`, then `0002_rls.sql`.
3. Authentication -> Providers -> Email: keep "Confirm email" on.
4. Project Settings -> API: copy the Project URL and the anon public key into `.env`.
5. After you register, make yourself admin (SQL Editor):
   `update public.profiles set role = 'admin' where username = 'your_username';`

## Deploy (GitHub + Vercel)

1. Push this folder to a GitHub repository (`.env` is git-ignored).
2. On vercel.com choose "Add New Project" and import the repository (Vite is detected automatically).
3. Add `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY` under Environment Variables.
4. Deploy. `vercel.json` already routes every path to `index.html` so React Router works.
5. In Supabase: Authentication -> URL Configuration, set the Site URL to your Vercel URL
   (needed for email verification and password reset links).

## Structure

- `src/components/ui` : Button, Input, Modal, Loading, EmptyState, ErrorState
- `src/components/layout` : Navbar, Footer, Logo, ThemeToggle, PublicLayout
- `src/context` : ThemeContext (light/dark), AuthContext (session + profile)
- `src/lib` : supabase client, constants, helpers
- `supabase/migrations` : version-controlled SQL
