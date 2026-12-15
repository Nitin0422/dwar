# Page inventory

There are eight HTML screens, one JSON endpoint and one development page. All
the screens belong to the single Dwar engine and use `layouts/dwar`.

| Screen | Path under `/dwar` | Template |
|---|---|---|
| Flags list | `/`, `/admin/flags` | `flags/index` |
| New flag | `/admin/flags/new` | `flags/new`, `_form` |
| Edit flag | `/admin/flags/:id/edit` | `flags/edit`, `_form` |
| Groups list | `/admin/groups` | `groups/index` |
| New group | `/admin/groups/new` | `groups/new`, `_form` |
| Edit group | `/admin/groups/:id/edit` | `groups/edit`, `_form` |
| Group members | `/admin/groups/:id/memberships` | `memberships/index`, `_user_picker` |
| Audit trail | `/admin/audits` | `audits/index` |

## Flags list

- **Purpose:** see what is live and for whom, find a flag, and turn one off fast.
- **Layout:** page header, then one card with search and a table.
- **Interactions:** search, New flag, Edit, Destroy.
- **Data:** key, state, targeting summary. Up to 200 rows, ordered by key.
- **States:** populated, no flags, no search matches, flash after a change.
- **Reused:** page header, card, badge, buttons, empty state classes.

## New flag and Edit flag

- **Purpose:** define a flag and decide who gets it.
- **Layout:** one 680px card with every field stacked.
- **Interactions:** key, description, state, percentage, groups, Save, Back.
- **Data:** up to 200 groups, plus any the flag already targets.
- **States:** new, editing, validation errors (`422`), capped group list.
- **Rules to preserve:** percentage resets to 0 unless the state uses it.
  Selected groups are saved in every state, even when the state ignores them.

## Groups list

- **Purpose:** maintain the audiences that flags target.
- **Layout:** page header, then one card with a table.
- **Interactions:** New group, Manage members, Edit, Destroy.
- **Data:** name, description, member count. Up to 200 rows, ordered by name.
- **States:** populated, empty, flash.

## New group and Edit group

- **Purpose:** name and describe a group.
- **Layout:** one 680px card.
- **Interactions:** name, description, Save, Back to groups.
- **States:** new, editing, validation errors.

## Group members

- **Purpose:** control who is in a group.
- **Layout:** a members table card, with the add form in a second card below.
- **Interactions:** search for a user, add, Remove, Back to groups.
- **Data:** member label, actor type and id. This list has no cap.
- **States:** populated, empty, member record deleted, validation errors, and
  search script missing.
- **Reused:** `_user_picker`, also rendered by the demo page.

## Audit trail

- **Purpose:** find out who changed what, and when.
- **Layout:** page header, then one card with a five-column table.
- **Interactions:** none.
- **Data:** time, action, record, actor, changes. The newest 200. Changes are cut
  at 160 characters with no way to read the rest.
- **States:** populated, empty, record removed, no actor.

## Not part of the redesign

- `GET /admin/users.json`: the search endpoint behind the picker.
- The `403` responses: plain text from the controller. Styling them would need
  a controller change.
- `/user_picker_demo`: dummy app only, not shipped.
