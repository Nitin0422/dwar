# dwar

Dwar is a mountable Rails engine for feature flags. Define flags in a built-in
admin UI, roll them out to everyone, to a percentage of users, or to specific
groups of users, and check them from your application code with a single call:
`Dwar.enabled?(:my_flag, current_user)`. All flag state lives in your own
database — no external services, no JavaScript build step.

- **Requirements:** Rails 7.1 to 8.x · Ruby `>= 3.2`
- **Tested on:** SQLite and PostgreSQL. MySQL is untested.

## Install

Add the gem and install it:

```ruby
# Gemfile
gem "dwar"
```

```sh
bundle install
bin/rails generate dwar:install
bin/rails db:migrate
```

The generator copies Dwar's migrations into your app and creates
`config/initializers/dwar.rb` with every option shown and commented out.
Re-running it never duplicates migrations or overwrites your edits.

Mount the engine in `config/routes.rb`:

```ruby
mount Dwar::Engine => "/dwar"
```

> **Heads-up:** the admin UI is fail-closed — it returns `403` until
> `config.authorization` is set, and group-member search needs
> `config.user_finder`. Configure
> authorization first (see [Configure](#configure)), then open the admin UI at
> `http://localhost:3000/dwar`. Dummy-harness developers: from the gem root follow
> [CONTRIBUTING.md](https://github.com/Nitin0422/dwar/blob/main/CONTRIBUTING.md)
> (`bundle exec rake dummy:dev_db` before server,
> `bundle exec rake dummy:test_db` before tests) — the rake wrappers delegate to
> `db:create db:migrate` (see `Rakefile`).

## Configure

Edit `config/initializers/dwar.rb`. The two settings most apps need are the
user picker (used when adding group members in the admin UI) and the admin
gate:

```ruby
Dwar.configure do |config|
  # How the admin user picker searches your users. Receives a query string,
  # returns user records. Keep the LIKE pattern sanitized, scoped, and capped:
  config.user_finder = ->(query) {
    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(query)}%"
    User.where("name LIKE ?", pattern).order(:name).limit(50)
  }
  config.user_display = :name

  # Who may open the admin UI. Without this, every admin request is denied.
  # The parent controller is where current_user comes from:
  config.parent_controller = "ApplicationController"
  config.authorization = ->(controller) { controller.current_user&.admin? }
end
```

The hook calls `current_user` from outside the controller, so it must be a
public method. If yours is private, use `controller.send(:current_user)`.

With `parent_controller` set, your `ApplicationController` filters also run on
Dwar's pages. A filter that redirects to one of your own routes needs the
`main_app` prefix there, for example `redirect_to main_app.login_path`.

See the full option list under [Configuration](#configuration) below.

## Use flags in your code

1. Open the admin UI and create a flag, e.g. `new_checkout`. New flags start
   disabled, so they evaluate to `false` right away.
2. Check the flag wherever you need the branch:

```ruby
if Dwar.enabled?(:new_checkout, current_user)
  render :new_checkout
else
  render :classic_checkout
end
```

Pass the signed-in user (or any object with a stable `id`) whenever the flag
might use percentage or group targeting. For a simple on/off flag, the actor
is optional:

```ruby
Dwar.enabled?(:new_checkout)                       # fully enabled => true
Dwar.enabled?(:new_checkout, current_user)          # percentage/group checks need an actor
```

Flag keys may contain lowercase letters, numbers, `_`, `/`, `.`, and `-`
(e.g. `checkout/new_flow`, `search-v2`).

## How flags work

Each flag is in exactly one state:

| State | Meaning |
|---|---|
| `disabled` | Off for everyone. This is also a kill switch: flip a misbehaving flag back to `disabled` and it turns off from the next request or job. |
| `enabled` | On for everyone, no user needed. |
| `percentage` | On for a fixed percentage of users (e.g. `25` = roughly a quarter of users). |
| `groups` | On only for users who belong to one of the flag's groups. |
| `groups_and_percentage` | On for users who belong to one of the flag's groups **and** fall inside the percentage. |

When you call `Dwar.enabled?`, the flag is resolved in this order:

1. Unknown flag key → `false`.
2. `disabled` → `false`.
3. `enabled` → `true`.
4. `percentage` → `true` only if a user was passed **and** that user's bucket is below the percentage.
5. `groups` → `true` only if a user was passed **and** they belong to a targeted group.
6. `groups_and_percentage` → `true` only if a user was passed **and** they belong to a targeted group **and** their bucket is below the percentage.

A few guarantees worth knowing:

- **Percentage rollouts are stable.** Every user is deterministically assigned
  a bucket from `0` to `99` based on the flag key, actor type, and user id, so the
  same user always lands in the same bucket. Raising a flag from 10% to 50%
  only adds users — nobody who had the feature loses it. `100` includes
  everyone, `0` includes no one.
- **Group targeting uses memberships.** Create a group (e.g. `beta_testers`),
  add users to it via the admin UI's user search, then attach the group to a
  flag. A user matches if they belong to any of the flag's groups.
- **Safe defaults.** An unknown flag returns `false`. Percentage and group
  checks without a user return `false`. `Dwar.enabled?` never raises on
  unknown keys or missing/invalid actors (the feature simply stays off).
  Database errors are raised, never treated as "off".
- **Changes reach every process.** Results are remembered only for the current
  request or job, so an edit applies to the next one in every web and worker
  process. Long-running work picks up changes within 10 seconds. No deploy, no
  restart.
- **Subclasses count as their base model.** With single-table inheritance, a
  `Staff < User` record is treated as a `User` for groups and percentages.

## Admin UI

The admin UI is server-rendered and lives under the mount path (`/dwar` by
default). The home page is the flags list.

- **Flags** (`/admin/flags`): create, edit, and delete flags; search by key or
  description; each flag shows its state and who gets it, with a small door
  drawing that shows how far the flag is open. Deleting a flag removes its group targeting as well. The
  list shows up to 200 flags ordered by key; search runs first, so it still
  reaches flags beyond that cap. The flag form offers up to 200 groups plus
  any groups the flag already targets, so editing never silently drops
  existing targeting.
- **Groups** (`/admin/groups`): create groups with unique names; the list
  shows member counts; deleting a group removes its memberships and detaches
  it from flags. The list shows up to 200 groups ordered by name; pagination
  is not yet implemented.
- **Memberships** (`/admin/groups/:id/memberships`): list a group's members,
  add members through the user search box, remove members. Adding the same
  user twice is rejected.
- **Audits** (`/admin/audits`): the newest 200 changes showing who changed
  what, and when. People appear by their `user_display` name and ID.

There is no Users page by design — `GET /admin/users(.json)?q=` is a
JSON-only picker backing the group-membership search (`user_finder` /
`user_display`).

### Membership picker JS

The members page loads its search script from the engine, so there is nothing to
set up beyond `user_finder`. The script lives at
`app/assets/javascripts/dwar/user_picker.js` in the gem.

To use your own copy, load it before the engine's script in an overridden view,
and the engine uses yours instead:

```html
<script src="/assets/dwar/user_picker.js"></script>
```

If the script cannot start, the page shows a short notice and logs the cause to
the browser console. Members can only be added by choosing a search result.

The admin's inline scripts and styles carry your app's Content Security Policy
nonce when `content_security_policy_nonce_generator` is set.

Every admin page requires the `authorization` check to pass. With no hook
configured (or a non-callable value), every request returns a `403` with
"Dwar admin is disabled: no authorization hook configured". A callable hook
that returns a falsy value returns a `403` with "Dwar admin access denied: the
authorization hook returned a falsy value" — the two messages distinguish
"not configured" from "configured but denied". A hook that raises fails loud
as a `500`.

## Configuration

All options are set in `config/initializers/dwar.rb` and are optional at boot.
`user_finder` is only required when you use the admin user search.

| Option | Type | Default | Meaning / example |
|---|---|---|---|
| `user_finder` | callable `->(query) { users }` | `nil` | How the admin user search finds records. Receives a query string, returns user records. Scope and cap the results inside the finder (e.g. `.order(:name).limit(50)`). Unset → the search endpoint returns a `503` error. Example: `config.user_finder = ->(query) { User.where("name LIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(query)}%").order(:name).limit(50) }` |
| `user_display` | method name (`Symbol`/`String`) or callable | `:to_s` | How users are labeled in the admin UI. A method name is called on each record (`record.public_send(:name)`); a callable is called with the record. Falls back to `to_s` when unset or unknown. Example: `config.user_display = :name` |
| `parent_controller` | `String` | `"ActionController::Base"` | The controller Dwar's admin inherits from. Set it to `"ApplicationController"` to use a `current_user` defined there. Read once at load, so restart after changing it. |
| `authorization` | callable `->(controller) { bool }` | `nil` | Who may open the admin UI, evaluated with access to your controller helpers such as `current_user`. Unset → every admin request is denied. Example: `config.authorization = ->(controller) { controller.current_user&.admin? }` |
| `cache` | Boolean | `true` | Whether `Dwar.enabled?` results are remembered within one request or job, for at most 10 seconds. Set to `false` to re-evaluate on every call. |
| `audit_actor` | callable `->(controller) { user }` | `nil` | Who admin changes are attributed to in the audit trail. Unset → audits are recorded without an actor. Example: `config.audit_actor = ->(controller) { controller.current_user }` |

## License

MIT — see [LICENSE.txt](LICENSE.txt).
