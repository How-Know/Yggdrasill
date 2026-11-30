# AGENTS.md

Guidance for coding agents (Cursor, etc.) working in this repository. Replies to the
owner are in Korean.

## Repository map

| Path | What |
|------|------|
| `apps/yggdrasill` | Academy learning app (Flutter desktop/tablet) |
| `apps/yggdrasill_manager` | Platform operator app (Flutter desktop). Hosts Think (legacy chat UI, mostly unused) |
| `apps/yggdrasill_student`, `apps/yggdrasill_kiosk_web`, `apps/survey-web` | Student, kiosk, and survey clients |
| `supabase/migrations` | Postgres schema, RLS, RPCs |
| `supabase/functions` | Edge Functions (Deno). Shared AI code is in `_shared/ai` |
| `docs/architecture` | Design decisions per area. Read the relevant one before changing that area |
| `docs/specs` | Decision specs (older ones exported from Think). Treat them as the implementation brief |
| `tools/code_bridge` | Operator-PC worker that runs Think's code requests with the Cursor SDK (legacy) |
| `tools/think_relay` | MCP server (user-level Cursor config) to read Think memories/conversations and ask Think (legacy) |

## Before you change things

- UI work: read `docs/design-system.md` first (`.cursor/rules/design-system.mdc`).
- AI features: read `docs/architecture/ai-think.md` (`.cursor/rules/ai-think.mdc`).
  The OpenAI key lives only in the Edge Function secret `OPENAI_API_KEY`; apps never call OpenAI directly.
- Learning records, problem analytics: see the matching file in `docs/architecture` and `.cursor/rules`.
- Implementing a spec from `docs/specs`: follow its scope and "do not" list. If the spec has open
  questions, ask the owner before coding. If the implementation must differ from the decision,
  stop and ask; the decision is recorded in `ai_memories` first (see below), not changed in code.

## Decisions and principles (`ai_memories`)

The owner's decisions, principles and identity notes live in the Supabase table `public.ai_memories`.
Think (the chat UI in the manager app) is mostly retired; agents read this table directly.

- Before choosing a direction, look up related rows. Use `status=eq.active` rows as the basis;
  `superseded` rows are history (`supersedes_id` points from the new row to the old one).
- Useful columns: `kind` (`decision` / `principle` / `identity`), `status`, `title`, `content`,
  `decision_context`, `decision_reason`, `alternatives`, `tags`, `spec_path`, `updated_at`.
- RLS allows only superadmins, so the anon key returns 0 rows. Access needs the service_role key, sent as
  `Authorization: Bearer <service_role>` with `apikey: <anon key>` (the anon key is in
  `apps/yggdrasill_manager/env.local.json`). Never write the service_role key into the repo.
  - Claude Code cloud: the `yggdrasill` environment's proxy injects the `Authorization` header for
    `jkanrdxaidumlvpntudy.supabase.co`; send only the `apikey` header.
  - Local (Cursor, Codex, Claude Code on the operator PC): use the key from the local env, never committed.
- Example:
  ```bash
  curl -s -G "https://jkanrdxaidumlvpntudy.supabase.co/rest/v1/ai_memories" \
    --data-urlencode "status=eq.active" \
    --data-urlencode "title=ilike.*검수*" \
    --data-urlencode "select=kind,title,content,updated_at" \
    --data-urlencode "order=updated_at.desc" \
    -H "apikey: $SUPABASE_ANON_KEY"
  ```
  Use `--data-urlencode` for Korean keywords; `content=ilike.*...*` searches the body.
- Read only by default. Insert, update or supersede a memory only when the owner asks for it; a new
  decision that replaces an old one gets a new row and the old row becomes `superseded`.
- If the decision is unclear or missing, ask the owner instead of inventing one.

## Delivering work (Claude Code cloud sessions)

The owner works with Cursor and Codex on the PC and Claude Code in the cloud, and expects one-shot
delivery from Claude: implement → run the checks below → commit → push to the session branch and
fast-forward `main` → report in plain Korean (the owner is new to coding; avoid git jargon).
- Push to `main` only as a fast-forward. If `main` moved and a merge would conflict, stop and ask.
- After pushing, remind the owner to pull `main` on the PC ("main 최신으로 받아줘" to Cursor/Codex).

## Checks

- Flutter: `flutter analyze <changed files>` and `flutter test` inside the app directory.
- Edge Functions: `npx -y deno@2 check <entry>` and `npx -y deno@2 test <dir>`.
  AI tests use `FakeAiProvider` and must not assert exact model wording.
- Never commit `.env*`, `env.local.json`, or any API key.
