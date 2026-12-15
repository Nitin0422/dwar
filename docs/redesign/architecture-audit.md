# Architecture audit

Baseline commit: `deaa431`. No application code was changed for this audit.

## There is one engine, not two

The redesign brief describes a parent Rails Engine that contains a separate
"Flags Engine". This repository does not have that structure.

- The only `Rails::Engine` subclass is `Dwar::Engine` (`lib/dwar/engine.rb:6`).
- The only `mount` is the dummy app mounting it (`test/dummy/config/routes.rb:2`).
- There are no nested gemspecs, git submodules or engine gem dependencies. The
  gemspec's only runtime dependency is `rails`.
- `feature-flags-engine` appears in `docs/prd.md`, but as the workspace name
  for this same project.

So **Dwar is the flags engine**. The real boundary is between the engine and
whichever host application mounts it. If a second engine exists in another
repository, it is not covered here.

| Layer | Location | Role | Shipped in the gem |
|---|---|---|---|
| Host app | Any Rails app; here `test/dummy` | Owns users, sign-in and the mount path | No |
| Dwar engine | Repository root | Flags, groups, memberships, audits, admin UI, `Dwar.enabled?` | Yes |

The gemspec packages `lib`, `app`, `config`, `db`, the README and the licence.
New partials under `app/` ship automatically. `docs/` does not ship.

## Routes and controllers

Paths are relative to the mount point, `/dwar` by default. Every controller
inherits `Dwar::Admin::BaseController`.

| Path | Controller | Actions |
|---|---|---|
| `/` | `admin/flags` | index |
| `/admin/flags` | `FlagsController` | index, new, create, edit, update, destroy |
| `/admin/groups` | `GroupsController` | index, new, create, edit, update, destroy |
| `/admin/groups/:group_id/memberships` | `MembershipsController` | index, create, destroy |
| `/admin/users` | `UsersController` | index, JSON only |
| `/admin/audits` | `AuditsController` | index |

The dummy app adds `/user_picker_demo`, a development harness.

## Views and shared pieces

- One layout: `app/views/layouts/dwar.html.erb`. It holds the header,
  navigation, flash messages and all the CSS.
- One shared partial: `admin/shared/_user_picker.html.erb`.
- Two form partials: `flags/_form`, `groups/_form`.
- Page headers, empty states, error summaries and tables share CSS classes,
  but their markup is copied between views.
- There are no view helpers or components. `FlagsController` and
  `AuditsController` expose a few `helper_method`s.

## CSS, JavaScript and assets

| Concern | Current state |
|---|---|
| CSS | One inline `<style>` block of about 230 lines in the layout |
| JavaScript | One file, `user_picker.js`, with no dependencies, plus an inline initialiser on the members page |
| Build step | None, by product requirement (`docs/prd.md`, section 10) |
| Asset pipeline | The engine configures none. The README asks hosts to copy the picker file |
| Fonts, icons, Turbo | None |

Inline CSS is what lets the admin look right in any host without setup. The
redesign should keep it.

## Authentication, authorization and navigation

- The engine has no sign-in. `BaseController#authorize_admin!` calls
  `config.authorization`. No hook or a falsy result gives a plain-text `403`.
  A hook that raises gives a `500`.
- `BaseController` inherits `ActionController::Base` directly, so host layouts,
  filters and styles do not leak in.
- Authorization is all or nothing. Navigation shows the same three links to
  anyone allowed in.
- The layout has no link back to the host app and shows no signed-in user.

## How layouts and assets cross the boundary

- The engine always renders its own complete HTML document. It never uses the
  host's layout.
- A host can override any engine view or partial by creating the same path in
  its own `app/views`. Existing partial names, locals and `dwar-*` classes are
  therefore an informal public surface.
- Hosts hold **their own copy** of `user_picker.js`, which may be old. That file
  writes inline styles on results, including a `#eef` highlight. New picker
  styling has to work with existing copies.

## Existing defects found during the audit

These predate the redesign. All but the last were reproduced in a browser
against a scratch copy, with Rails 8.0 and seeded data.

1. **Delete has no confirmation.** Destroy and Remove buttons carry
   `data-turbo-confirm`, but the layout never loads Turbo. One click on
   "Destroy" deleted a flag with no prompt.
2. **Members cannot be added as shipped.** The layout neither loads
   `user_picker.js` nor gives hosts a place to include it, so a host must
   override an engine view. Without the script, the hidden user id stays empty
   and the form always fails with "Actor must exist".
3. **The fallback message is misleading.** In that state the page says "you can
   still submit this form". It submits, but cannot succeed.
4. **A strict Content Security Policy would block the UI (from reading the
   code, not reproduced).** The inline `<style>` and `<script>` carry no nonce.

Fixing 1, 2 or 4 changes behaviour. Fixes for 1 and 2 were approved as separate
commits, and 4 remains open. See the decisions in [implementation-plan.md](implementation-plan.md).

## What the tests fix in place

The baseline is 313 tests, 1,566 assertions, no failures, and a clean
`standardrb` run. The suite checks a lot of markup, which makes it a useful
guard. The redesign must keep:

- A literal `<style>` tag first in `<head>`, and a literal `<table>` tag.
- `<td>` with no attributes around group member counts and audit record names.
- `fieldset.dwar-group-picker > legend` reading "Groups", and
  `label.dwar-checkbox` containing only the group name.
- `div.dwar-actions form.button_to` containing
  `button[type=submit].dwar-btn--danger`, with the text "Destroy" for flags.
- All `data-dwar-*` attributes, field names, ids and `data-turbo-confirm`.
- The members page's inline script and hint inside `memberships/index.html.erb`,
  because a Node harness reads that source file directly.
- CSS rules pinned as text: `main .dwar-btn.dwar-btn--primary`,
  `main .dwar-btn.dwar-btn--danger`, `main td { vertical-align: middle; }`,
  `main #error_explanation { display: block; }`, `.dwar-checkbox-list`,
  `overflow-y: auto`, and the generic form rule before the search rule.
- Copy such as "No flags found.", "Showing up to 200 flags", "Manage members",
  "Back to groups", "Members of" and "Audit trail".
- The empty search page must not contain the word "something".

One pinned value conflicts with a new palette: `--dwar-accent: #4f46e5` in
`test/controllers/dwar/admin/sections_test.rb`.
