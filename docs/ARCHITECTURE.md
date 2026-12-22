# dwar — Architecture

Authoritative technical overview of the `dwar` engine. The README covers
quickstart and configuration; this document covers how the pieces fit together
and the contracts contributors must not break.

## Namespace isolation (FR-9)

- The engine is `Dwar::Engine < Rails::Engine` (`lib/dwar/engine.rb`) with
  `isolate_namespace Dwar`. All models, controllers, helpers, and view paths
  live under `Dwar::` (`Dwar::Flag`, `Dwar::Admin::FlagsController`, …).
- The engine never monkey-patches host classes. `Dwar::ApplicationRecord` is
  `abstract_class = true` only — it deliberately does **not** claim the single
  `primary_abstract_class` slot (Rails 8.1 raises if more than one exists per
  application); the host app's own `ApplicationRecord` owns it.
- Database tables use the `dwar_` prefix (`dwar_flags`, `dwar_groups`,
  `dwar_flag_groups`, `dwar_group_memberships`, `dwar_audits`).
- The engine never mounts itself. Mounting is host-side
  (`mount Dwar::Engine => "/dwar"` in the host's `config/routes.rb`). Engine URL helpers adapt to
  the mount path automatically.
- The actor (end user) is owned by the host app: memberships store a
  polymorphic `actor_type`/`actor_id` reference with **no foreign key** to host
  tables, and actors only need to expose a stable `id`.
- The dummy app (`test/dummy`) is the engine's test harness and example host,
  versioned alongside the engine. It is **not** packaged into the built gem
  (the gemspec `files` whitelist covers `lib`, `app`, `config`, `db`,
  `CHANGELOG.md`, `README.md`, and `LICENSE.txt` only). User-facing picker demo code lives in
  the dummy app, not the gem.

## Schema (4 + 1 tables)

Migrations live in `db/migrate` and are shipped to hosts by the install
generator (`rails generate dwar:install`, T14), which copies them with fresh
timestamps and skips already-copied ones.

| Table | Key columns / constraints |
|---|---|
| `dwar_flags` | `key` (unique, format `\A[a-z0-9_/.-]+\z`), `description`, `state` (string enum, default `"disabled"`), `percentage` (integer, default `0`) |
| `dwar_groups` | `name` (unique), `description` (optional) |
| `dwar_flag_groups` | join flag ↔ targeted groups; `flag_id`/`group_id` FKs with `on_delete: :cascade` (explicit `to_table:` — plain `foreign_key: true` would infer unprefixed tables); unique compound `(flag_id, group_id)` |
| `dwar_group_memberships` | polymorphic actor: `group_id` FK (cascade) + `actor_type`/`actor_id` with **no** actor FK; unique compound `(group_id, actor_type, actor_id)`. `actor_id` is a **string** column (T12 migration) so integer, UUID, and other host key shapes fit; lookups bind `actor.id.to_s` explicitly so integer ids keep matching stored `"42"` on every adapter. Matching is verbatim (`"42" != "042"`, no stripping/padding) |
| `dwar_audits` | `auditable_type`/`auditable_id` (strings — integer, UUID, and other host key shapes), `action` (`create`/`update`/`destroy`), `change_summary` (serialized JSON), optional `actor_type`/`actor_id` (strings, NULL when unconfigured), timestamps. **No foreign keys by design:** audited records are routinely destroyed (their rows must survive) and membership actors live outside the engine's tables. Indexes on `(auditable_type, auditable_id)`, `created_at`, `(actor_type, actor_id)` |

Flag states (`Dwar::Flag` enum, string-backed): `disabled`, `enabled`,
`percentage`, `groups`, `groups_and_percentage`. `percentage` is validated as
an integer `0..100` only for the two percentage-style states; every other
state ignores it at evaluation time and the flags controller resets it to `0`
on write so a stale value can never persist silently.

## Flag evaluation (FR-3, T06)

Public API: `Dwar.enabled?(flag_key, actor = nil)` → boolean, never raises because of
its inputs; database errors propagate
(`lib/dwar/evaluator.rb`, re-exported from `lib/dwar.rb`). Uncached core:

1. Unknown flag key → `false`.
2. `disabled` → `false`.
3. `enabled` → `true`.
4. `percentage` → `false` unless an actor is supplied; then `true` iff
   `Bucketing.bucket(key, Actor.type_of(actor), Actor.id_of(actor)) < percentage`.
5. `groups` → `false` unless an actor is supplied; then `true` iff a
   `GroupMembership` row exists for the actor (`actor_type` + stringified
   `actor_id`) in any targeted group. No bucket check.
6. `groups_and_percentage` → membership **and** bucket must both pass.

`Dwar::Actor` (`lib/dwar/actor.rb`) is the one place that identifies an actor.
ActiveRecord types use `polymorphic_name`, so single-table-inheritance
subclasses count as their base class, as Rails stores them in `actor_type`.

Defensive rules preserving the never-raise contract: actors with nil/blank
ids, or objects without an `id`, yield `false` instead of raising (bucketing
is never called with invalid args; membership lookup binds `to_s`); the cache
key normalization mirrors this. Uncached evaluation is at most three cheap DB
lookups: the flag row, its group ids, and one membership `EXISTS` query. It
skips the ActiveRecord query cache, which would hide changes from long jobs.

## Deterministic bucketing (FR-4, T05)

`Dwar::Bucketing.bucket(flag_key, actor_class, actor_id)` → integer `0..99`
(`lib/dwar/bucketing.rb`). This is a **public stability promise**: the scheme
must not change post-release or every rollout re-buckets.

- **Scheme (versioned):** `tuple = "dwar-v1|<flag_key>|<actor_class>|<actor_id>"`;
  `bucket = Digest::SHA256.digest(tuple)[0, 4].unpack1("N") % 100`.
  `SCHEME_PREFIX` (`"dwar-v1"`) marks the version — any future tuple/digest
  change MUST bump it and regenerate the pinned values in
  `test/bucketing_test.rb`. SHA-256 provides distribution stability, not
  cryptography; the mod-100 bias from `2**32 % 100` is ~2.3e-8 relative.
- The `"|"` separator is collision-safe because flag keys are validated
  against `Dwar::Flag::KEY_FORMAT` (`/\A[a-z0-9_\/.-]+\z/`), which forbids `"|"`.
- **Normalization:** flag keys via `to_s` (`:rollout` ≡ `"rollout"`); actor
  classes via `to_s` (`User` ≡ `"User"`); actor ids via `to_s` (`42` ≡ `"42"`).
  `nil`/empty inputs are rejected with `ArgumentError`. Actor ids match
  verbatim against persisted ids — no stripping, no zero-padding.
- The evaluator owns the boundary math (`bucket < percentage`); bucketing owns
  only the stable integer.

## Evaluation caching (T07)

Read-through cache (`lib/dwar/cache.rb`), ON by default via
`Dwar.config.cache`; `false` re-evaluates every call.

- **Scope:** entries live for one request or job. `Dwar::Engine` opens and
  closes the scope through the Rails executor, so changes made in any process
  reach the next request or job everywhere. Outside a scope nothing is cached.
- **Limits:** a scope drops its entries after `MAX_AGE` (10 seconds) and at
  `MAX_ENTRIES` (1,000), so long jobs stay fresh and bounded.
- **Key shape:** `[flag key, actor type, actor id, global generation, flag
  version]`. Actor normalization is defensive (`nil` → `["", ""]`) so the
  never-raise contract holds with caching on.
- **Invalidation — coarse and correct:** every committed write bumps a global
  generation counter *and* the touched flags' versions, so entries in every
  open scope of the process stop matching. Per-flag versions exist for future
  selective invalidation.
- **Hooks:** `after_commit` on `Flag` (both the current and previous key, so
  renames invalidate), `FlagGroup` (resolves flag keys from ids), `Group` and
  `GroupMembership` (resolve targeting flag keys from group ids) — all via
  `Dwar::Cache.bump_flags*`. `after_commit` only, so rolled-back transactions
  invalidate nothing. Key resolution is best-effort and never raises, so hooks
  cannot break the write that triggered them; callers that cannot resolve keys
  (e.g. after a cascade destroy) still bump the generation.
- **Caveat:** writes that bypass callbacks (`update_column`, `update_all`,
  `delete_all`, raw SQL) leave stale entries until the scope ends or expires. Audit rows deliberately have no cache hooks.
- **Concurrency:** one mutex guards all state; the lock is never held while
  the fetch block hits the database, and a computation that races with an
  invalidation is discarded instead of stored. The hit/miss counters,
  `generation`, and `reset!` are internal test instrumentation, not
  public API (`reset!` replaces the lock — call only with no concurrent
  evaluation).
- **Semantics guarantee:** within one scope a result may be up to 10 seconds old
  when another process changes a flag; otherwise cached equals uncached.

## Fail-closed authorization (FR-10, T08)

All admin controllers inherit `Dwar::Admin::BaseController` (itself a subclass
of `config.parent_controller`), whose
`before_action :authorize_admin!` evaluates `config.authorization` with the
controller as context:

- No hook (`nil`) or non-callable → `403` with "no authorization hook
  configured".
- Hook returns falsy → `403` with a distinct "access denied" message.
- Hook returns truthy → proceed.
- Hook raises → propagates as a 500 (fail-loud — never fail-open).

The two deny messages are intentionally distinct: "not configured" points at
missing setup, while "access denied" points at a hook that ran and refused.

Default-denied is deliberate: the admin area is inert until the host app
explicitly configures access. Hosts scope tenancy/auth inside their own
`user_finder`/hook; the engine does not second-guess them.

## Audit trail (T13)

Explicit, same-transaction recording (`lib/dwar/auditing.rb`), invoked by the
admin controllers — **not** model callbacks:

- Each mutating request resolves the actor once via `Auditing.resolve_actor`
  (same controller-context contract as the authorization hook; `nil` hook or
  falsy return → `[nil, nil]` null actor; a raising hook propagates so the
  write never commits unattributed-by-accident), then wraps the model write
  **and** the `Auditing.record!` call in one `Dwar::ApplicationRecord`
  transaction. An audit validation failure rolls the write back and surfaces —
  never silently swallowed. Direct model writes (console, seeds) leave no
  trail, by design.
- Flag create/destroy store a point-in-time snapshot (key, description, state,
  percentage, group names); flag updates store a curated diff of changed
  attributes plus an added/removed group-name diff. Group create/update/destroy
  analogously (name, description). Membership add/remove stores group identity
  (from the controller's loaded group — safe even after the row is gone) plus
  the polymorphic actor reference. Join-table churn is not audited directly:
  targeting is captured as a group-name diff on the flag. Summaries use
  denormalized labels (group names, not full records) to bound size and PII.
- `Dwar::Audit` validates `auditable_type`/`auditable_id`/`action` presence
  and `action ∈ {create, update, destroy}`; `newest_first` orders by
  `(created_at, id)` so same-second rows keep write order. The admin list
  (`AuditsController#index`) is read-only, newest-first, capped at 200 rows
  (pagination deferred), with best-effort record labels batched per auditable
  type (destroyed records render as `"Type #id (removed)"`, never a crash) and
  a "Changed by" column: the actor's current `user_display` name above its
  `"User #1"` reference, the reference alone when no name resolves, or an em
  dash when `actor_type` is blank. Names are looked up on read, never stored.

## List caps (QA-07)

The flags and groups indexes cap their rows at 200 (`FlagsController::FLAG_LIMIT`,
`GroupsController::GROUP_LIMIT`), matching the audits list. Pagination is
deferred; each view shows a notice explaining the cap. Flags search runs before
the limit, so a query still reaches flags beyond the first 200. The flag form's
group picker is capped at 200 options (`GROUP_OPTIONS_LIMIT`) but unions in any
groups the flag already targets, so editing an old flag never silently drops
targeting that falls outside the cap.

## Admin views and styling

- All CSS is inlined from `admin/shared/_styles`, so hosts need no asset setup.
  Use the `--dwar-*` tokens there instead of raw values. The design rationale is
  in [redesign/design-strategy.md](redesign/design-strategy.md).
- `admin/shared/_opening` draws how far a flag is open. It must agree with
  `Dwar::Evaluator`; a flags index test checks every state.
- `admin/shared/_confirm` makes `data-turbo-confirm` work without Turbo.
- Hosts can override any view or partial by path, so treat partial names, their
  locals and `dwar-*` classes as a public surface.

## Admin JS footprint

Besides the small inline confirmation script, one shipped JS file: `app/assets/javascripts/dwar/user_picker.js`
(vanilla JS, no framework, no build step). `DwarUserPicker.init(input, {url,
hiddenField, list?, debounceMs?})` debounces keystrokes (default 200ms, `0`
disables the delay — the lookup still runs asynchronously via
`setTimeout(fn, 0)`), fetches `url?q=…` (appending with `?`/`&` as needed), renders a
selectable list (mousedown/Enter selects into the visible label + hidden id;
arrows/Escape navigate/dismiss), guards responses with a monotonic request
 token so a slow earlier response never overwrites newer results, and never
 throws — empty queries and fetch/parse failures render the empty state. The
 memberships page inline init keeps the same never-throws posture but shows
 a visible hint (`data-dwar-picker-missing`, `role="status"`, hidden by
 default) plus a console warning on every otherwise-silent path — missing
 library, missing markup/endpoint, throwing init, or init returning no
 handle — instead of returning silently; the form still submits
 (progressive enhancement). The visible hint stays generic while the
 console warning points at the README wiring docs. The engine ships no asset-pipeline config, so
 `shared/_user_picker_library` inlines the file into the members page. A copy
 the host loaded earlier wins (see README "Membership picker JS");
 the dummy app's dev-only demo harness
 (`UserPickerDemoController`, routes `/user_picker_demo`) serves this file
 directly for manual verification. Picker results are capped at 50 items
 (`UsersController::PICKER_RESULT_LIMIT`); hosts must scope/cap inside
 `user_finder` itself. Picker logs carry the error class only, never the query
 or record data (PII).
