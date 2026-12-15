# Implementation plan

Status: **approved**, to be delivered as one pull request built from small
commits.

## Functional guarantee

The redesign commits change only `app/views/**`, tests and documentation.
Controllers, models, routes, migrations, `lib/` code and `user_picker.js` stay
as they are.

These stay the same: URLs, HTTP methods, parameter names and values, redirects,
status codes, flash text, list limits and order, authorization, audit records and
cache behaviour.

Two approved bug fixes do change behaviour. Each has its own commit so it can be
reverted alone.

## Decisions

1. **Accent colour:** approved. The assertion for `#4f46e5` becomes `#0b5f5e`.
2. **Delete confirmation:** approved. A small script in the layout honours the
   existing `data-turbo-confirm` attributes when Turbo is absent.
3. **Adding members:** approved. The members page loads the picker itself, unless
   the host already has.
4. **State selector:** approved. Radio buttons with explanations replace the
   dropdown, and submit the same values.

## Slices

Each slice is one or more commits on a single branch, and leaves the tests
passing.

### 1. Foundation

- Move the CSS to a partial and define the tokens, type and spacing.
- Rebuild the header, current navigation, page titles and flash messages.
- Add shared partials for page header, error summary and empty state.
- Restyle buttons, fields and panels.

**Done when:** all screens work with the new base and only the decision 1
assertion has changed.

### 2. Flags list

- Add the `_opening` partial, descriptions, search label and Clear link.
- Add stacked rows for small screens.

**Done when:** tests cover all five states, 0%, 100% and groups with none chosen,
and each picture matches what `Dwar.enabled?` returns.

### 3. Flag form

- Add the state selector, dimming, field hints and field-level error marking.
- Render the radio buttons without Rails' extra blank hidden field, so the
  submitted parameters match today's.

**Done when:** every state saves the same data as before, including groups saved
on a disabled flag and groups beyond the 200 limit.

### 4. Groups and members

- Restyle the group list and form, and reorder row actions.
- Move the add form up, and style the picker results.
- Leave the inline script and hint in `memberships/index.html.erb`.

**Done when:** searching, keyboard selection and adding work with the current
`user_picker.js`, and both Node harnesses pass.

### 5. Audit trail and final pass

- Restyle actions, times and expandable changes.
- Check every screen and state for accessibility and narrow widths.
- Update `README.md` and `docs/ARCHITECTURE.md` where they describe the UI.

**Done when:** the checks below pass on every screen.

## Checks for every slice

- `bundle exec rake test` and `bundle exec standardrb` pass. The baseline is 313
  tests and 1,566 assertions. CI covers Rails 7.1, 7.2 and 8.0.
- Node 18 or newer is active. The default Node here is v12, which the test
  harnesses do not support.
- Redesign commits touch only the permitted files.
- Form field names and values match the baseline for the same records.
- Screenshots at 1440, 768 and 390px, before and after.
- Keyboard-only use, visible focus, 200% zoom and reduced motion.
- Text contrast of at least 4.5:1, and 3:1 for controls.

## Risks

| Risk | Response |
|---|---|
| Markup changes break pinned tests | The list in `architecture-audit.md` is the contract |
| Host apps override older views | Keep class names, partial names and locals |
| Hosts have an old `user_picker.js` | Style against the attributes and inline styles it already writes |
| `:has()` unsupported | Nothing is hidden, so the form still works |
| A slice goes wrong | Revert its commits. There are no data changes |
