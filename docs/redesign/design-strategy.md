# Design strategy

## The idea: a door, and how far it is open

*Dwar* (द्वार) means door or gate in Nepali and Hindi. A feature flag is the same
thing: closed, open, or open to some people. The interface should show that
directly, so an operator can scan the list and see what is live.

The audience is developers and operators who visit briefly, often under
pressure. The main job is to answer "who can see this feature right now?" and
change it safely. Everything else stays quiet.

## The signature: the opening

A small sliding door sits beside each flag. Dark is closed. Marigold is the light
coming through.

```text
disabled                [██████████]  Nobody
percentage, 25          [░░░███████]  25% of users
enabled                 [░░░░░░░░░░]  Everyone
groups                  [░█░█░█░█░█]  Members of beta_testers
groups + percentage 40  [░█░███████]  40% of members of beta_testers
groups, none chosen     [██████████]  Nobody, no groups chosen
```

- Width is the real percentage.
- Slats, like a lattice window, mean only certain people pass. They do not
  suggest a proportion.
- The picture follows the evaluator, so a groups flag with no groups is closed.
- The words beside it carry the full meaning, and the drawing is hidden from
  screen readers. Nothing depends on colour.
- It is inline SVG using `width` attributes, so it needs no JavaScript or inline
  `style`.

This is the one bold element. It appears in the flags list and the flag form and
is not used as decoration elsewhere.

## Colour

| Name | Value | Use | Contrast |
|---|---|---|---|
| Ink | `#16282D` | Text, closed door | 15.3:1 on white |
| Plaster | `#EFF3F2` | Page background | Ink is 13.7:1 on it |
| White | `#FFFFFF` | Tables, forms, fields | |
| Painted door | `#0B5F5E` | Primary buttons, links, focus | 7.5:1 on white |
| Marigold | `#EDA60A` | The opening only | 7.3:1 against ink |
| Danger | `#A8201A` | Destructive actions, errors | 7.3:1 on white |

Supporting values: muted text `#52646A` (6.2:1 on white, 5.5:1 on plaster), rules
`#D3DCDB`, door hover `#084847`, danger hover `#86150F`, success background
`#E1F0EC`, error background `#FBEBE9`. The control border stays `#6B7280`, which is
4.8:1 on white and fixed by an existing test.

Marigold is only 2.1:1 on white. It is never used for text, and the opening
always has an ink frame.

## Typography

No web fonts. They would need host asset setup or add weight to every page.

- **Interface:** `Seravek, "Gill Sans Nova", Ubuntu, Calibri, "DejaVu Sans",
  source-sans-pro, sans-serif`. These are installed humanist faces, warmer than
  the usual system default. The exact face varies by operating system.
- **Flag keys:** `ui-monospace, "Cascadia Code", Menlo, Consolas, monospace`.
  Keys are code that people copy, and monospace separates `.` `-` `_` and `/`.
  It is not used for other labels.
- **Scale:** 13, 15, 18 and 26px. Body is 15px at 1.5. Weights are 400 and 600.
- Sentence case throughout, and tabular figures for counts and times.

## Layout

- Left-aligned, with a maximum width of 1120px. Forms are 720px.
- Spacing steps: 4, 8, 12, 16, 24, 40px.
- Radius by role: 4px for controls, 8px for panels. No shadows.
- White panels on plaster. A list is one panel, with no card heading that
  repeats the page title.

### Flags list

```text
Dwar   Flags  Groups  Audits
       -----
Flags                                              [New flag]

[ Search by key or description           ] [Search]  Clear

Flag                State        Who gets it
checkout/new_flow   Percentage   [░░░███████] 25% of users    Edit  Destroy
One-page checkout
legacy_exports      Disabled     [██████████] Nobody          Edit  Destroy
Old CSV exporter
------------------------------------------------------------------------
Showing up to 200 flags, ordered by key.
```

### Flag form

```text
Back to flags
Edit flag

Key           [ checkout/new_flow ]
              Lowercase letters, numbers, _ / . and -
Description   [                   ]

Who gets this feature?
( ) Disabled               Off for everyone
( ) Enabled                On for everyone
(•) Percentage             A fixed share of users
( ) Groups                 Only members of chosen groups
( ) Groups and percentage  A share of those members

Percentage    [ 25 ] %     Raising this keeps everyone who already has it.
Groups        Not used while the flag is set to Percentage.

[Save flag]
```

- Radio buttons send the same `flag[state]` values as the dropdown. "Disabled"
  stays the default.
- Percentage and groups dim when the chosen state ignores them. They stay
  visible and editable and are still submitted, so saved data does not change.
  This uses CSS `:has()`. Older browsers show every field undimmed, as today.

### Other screens

- **Groups:** Manage members leads each row, Edit follows, Destroy stays quiet.
- **Members:** the add form moves above the list, with a visible label and
  styled search results.
- **Audit trail:** each action gets a distinct text label and tone. Times stay on
  one line with their zone. Long changes open in a native `<details>` element.
- **Small screens:** each row stacks, with labels, so every value and action is
  reachable without sideways scrolling.

## Words

- Labels say what happens: "Nobody", "25% of users".
- Verbs and flash messages stay the same, because tests and users rely on them.
- Developer notes such as "Pagination is not yet implemented" are removed.

## Engine boundaries

- Everything stays in the Dwar engine. There is no second engine to share with.
- CSS stays inline in the layout, moved into its own partial for editing. No
  build step, gem or host setup is added.
- New partials live in `dwar/admin/shared`. Existing partial names, locals and
  `dwar-*` classes remain, so host overrides keep working.
- `user_picker.js` is not edited. Styles for results must override the inline
  styles in copies that hosts already have.

## Risks in this direction

- The door picture is new to users. The adjacent words make it safe to ignore.
- System fonts vary by platform, so layouts must tolerate different widths.
- Dark mode is not included. The tokens leave room for it later.
