# admin-ui frontend

Next.js (App Router) static export, served by the backend (`admin_ui.serve`) on
127.0.0.1 together with `/api`. There is no Node server at run time.

```bash
pnpm install
pnpm build
# lint, types, tests
pnpm lint && pnpm typecheck && pnpm test
```

From `admin-ui/`, `make run ENV=dev` builds this and starts the UI.
