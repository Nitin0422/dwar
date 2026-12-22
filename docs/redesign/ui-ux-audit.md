# UI/UX audit

Reviewed in Chromium at 1440 x 900 and 390 x 844 with seeded flags, groups,
members and audit entries. Severity reflects the effect on an operator.

## What already works

- Server-rendered pages that need no asset setup.
- Consistent button and card classes, and sensible form semantics.
- A visible focus ring in the main content, and adequate text contrast.
- Written empty states on every list.

## Across all screens

| Severity | Finding | Direction |
|---|---|---|
| High | Every row has a solid red button. Destroy is the loudest item on the page and, with no working confirmation, one click deletes | Quiet outlined danger style, separated from Edit. See decision 2 for confirmation |
| High | Flash messages have no CSS. "Flag was successfully destroyed." looks like stray body text | Styled, announced message bar |
| High | Navigation never shows the current section: no style, no `aria-current` | Clear current state |
| Medium | The look is generic: indigo accent, navy bar, pale cards | Identity based on what the product does |
| Medium | Two `h1`s per page: the brand and the title | Brand becomes a link, title stays the `h1` |
| Medium | Every page has the same browser title, "Dwar Admin" | Per-page titles |
| Medium | Lists repeat themselves: "Flags", then "All flags", with a subtitle and a hint | One heading. Move the cap notice to the table footer |
| Medium | Content stretches the full window, so rows are hard to track on wide screens | Maximum content width |
| Medium | CSS mixes px and rem, and repeats raw hex values beside the tokens | One spacing and type scale, tokens only |
| Low | Uppercase table headings add noise | Sentence case |

## On small screens

| Severity | Finding | Direction |
|---|---|---|
| High | Flags needs 677px of table width in 356px, so Edit, Destroy and targeting are off screen with no cue | Stack each row on narrow screens |
| High | Audit needs 716px in 356px, hiding actor and changes | Same |
| Medium | Groups needs 521px in 356px | Same |
| Medium | "New flag" and "Back to groups" wrap and overflow their 32px buttons | Stop buttons wrapping, and stack the header |
| Medium | Controls are 32px tall | 44px on touch devices |

## Flags list

- **High: the main question takes work to answer.** All states except
  `enabled` are the same grey pill, so `disabled` looks like a live 80% rollout.
- **High: a flag targeting no groups looks normal.** It shows "(no groups)" in
  grey, although it is off for everyone.
- **Medium: descriptions are hidden.** Search matches them, so a result can
  appear with no visible reason. The placeholder also says "by key" only.
- **Medium:** the search field has no accessible label, and there is no link to
  clear a search.
- **Low:** raw values such as `groups_and_percentage` serve as labels.

## Flag form

- **High: fields do not show when they matter.** Percentage and groups look
  active in every state. A percentage entered for a disabled flag is silently
  reset to 0.
- **High: states are unexplained.** The dropdown lists five raw values. Their
  meaning is only in the README.
- **Medium:** the key's allowed characters appear only after an error.
- **Medium:** percentage has no visual sense of scale, and no note that raising
  it keeps existing users.
- **Medium:** errors are listed at the top, with nothing marking the field.
- **Low:** Back is labelled differently from "Back to groups", and Save sits far
  from it.

## Groups

- **Medium:** three buttons per row compete, and Manage members, the most common
  job, has no priority.
- **Low:** "Pagination is not yet implemented" is a developer note in the UI.
- **Low:** blank descriptions leave an empty cell.

## Group members

- **High: the add form sits below an uncapped list.** In a large group it is far
  off screen.
- **High: adding fails as shipped**, and the message says it will work. See the
  [architecture audit](architecture-audit.md).
- **Medium:** the search field has no label, and results are unstyled text.
- **Low:** deleted members are marked only by "(removed)" in the label.

## Audit trail

- **Medium:** changes run together as one sentence: `key: x; state: y`.
- **Medium:** long changes are cut at 160 characters and cannot be expanded.
- **Medium:** create, update and destroy look identical.
- **Low:** times have no time zone and wrap onto two lines.
