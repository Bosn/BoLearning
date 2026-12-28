# BoLearn interface design

This document is the design contract for the BoLearn interface from version 0.4.2. Change it in the same commit as any change to the tokens, shared components or screen structure it describes. Product behavior lives in the [product specification](PRODUCT_SPEC.md).

## Character

BoLearn is a quiet study room, not a game. A learner opens it to do one focused thing, sees what that thing is, and is left alone to do it. Three rules follow.

1. **One next step.** Every screen has a single primary action, and it is the only filled jade button on the screen (`boPrimary`).
2. **Reading comes first.** Lesson text is set like a well-made book: a measured line length, generous leading and real typographic hierarchy. Chrome recedes while the learner reads or answers.
3. **Show the reason.** Progress, recommendations and schedules always state the evidence behind them in words. Color and shape support the words and never replace them.

## Tokens

All colors, type, radii and spacing come from `Theme` in `Sources/BoLearn/Design/Theme.swift`. Views do not write color literals, point sizes or corner radii of their own.

### Color

Values are sRGB, light then dark. Every color adapts to the appearance automatically.

| Token | Light | Dark | Use |
| --- | --- | --- | --- |
| `canvas` | `#F5F3EE` | `#121413` | Window and page background |
| `surface` | `#FFFFFF` | `#1B1E1C` | Cards, panels, sheets |
| `sunken` | `#ECE9E1` | `#0C0E0D` | Wells and code blocks |
| `track` | `#1B1D1B` at 11% | `#FFFFFF` at 11% | The unfilled part of a ring, bar or level meter |
| `hairline` | `#1B1D1B` at 10% | `#FFFFFF` at 10% | One-pixel borders and dividers |
| `ink` | `#1B1D1B` | `#ECEEE9` | Primary text |
| `inkSecondary` | `#5C625C` | `#A3A9A2` | Supporting text |
| `inkTertiary` | `#8A908A` | `#717771` | Metadata, placeholders, disabled |
| `jade` | `#147566` | `#5EC7AD` | The brand accent: primary actions, progress, selection |
| `onAccent` | `#FFFFFF` | `#0B1A16` | Text and icons on a jade fill |
| `ember` | `#AB4D1F` | `#F2A361` | Energy and urgency: streaks, essentials, items due |
| `success` | `#2F9460` | `#5CCB8F` | A correct answer, a completed step |
| `caution` | `#B5790F` | `#E5B454` | A note that needs attention |
| `danger` | `#C2432E` | `#F0806B` | Errors and destructive actions |
| `review` | `#6A5ACD` | `#A99DF2` | Spaced review and memory strength |
| `Syntax.keyword` | `#713A91` | `#E5B7FF` | Code keywords and directives |
| `Syntax.string` | `#1B6637` | `#A4D48D` | Code strings and patterns |
| `Syntax.type` | `#13665F` | `#74D8C7` | Code types, built-ins and markup tags |
| `Syntax.function` | `#144E94` | `#8CC2FF` | Code functions, properties and selectors |
| `Syntax.literal` | `#963F18` | `#F8B176` | Numbers, booleans and constants |
| `Syntax.comment` | `#535F56` | `#9BAEA2` | Code comments |
| `Syntax.operatorSymbol` | `#475569` | `#B0B9C7` | Code operators |

A soft fill is the same color at 12% opacity (16% in dark). Each course takes one of eight tints (jade, indigo, ember, plum, ocean, moss, rose, slate) chosen from its identifier, so a course keeps its color everywhere it appears. Status never relies on color alone: every colored state also carries an icon or a word.

### Type

| Style | Size | Weight | Face | Use |
| --- | --- | --- | --- | --- |
| Display | 34 | Bold | Display | Page titles |
| Title 1 | 26 | Semibold | Display | Lesson and course titles |
| Title 2 | 20 | Semibold | System | Section titles |
| Title 3 | 16 | Semibold | System | Card titles |
| Body | 14 | Regular | System | Interface text |
| Reading | 16 | Regular | System | Lesson text, 7 pt extra leading, at most 700 pt wide |
| Callout | 13 | Regular | System | Secondary lines |
| Caption | 12 | Regular | System | Metadata |
| Eyebrow | 11 | Semibold | System, tracked | Labels above a title |
| Code | 13 | Regular | Monospaced | Code and terminal output |

The display face is a serif: New York for Latin text, Songti SC for Chinese and Hiragino Mincho ProN for Japanese. Korean titles use the system face in the same weights, because macOS ships no Korean serif with a bold weight. Interface text takes the face of the interface language. Learner content, such as a course title or a lesson heading, takes the face of its own script, so an English lesson reads the same in every interface language. Numbers that change use monospaced digits.

### Shape, depth and space

- Radii: card 16, well 12, control 10, chip 8. Pills are capsules.
- A card is a `surface` fill with a `hairline` border. In the light appearance it also casts a soft two-layer shadow. In the dark appearance the border alone separates it.
- Spacing follows a 4-point grid: 4, 8, 12, 16, 24, 32, 48. Pages use a 32-point margin and a 1080-point maximum content width (1320 in Zen Mode).
- Motion is short and functional: 0.2 seconds ease-out for state changes and a gentle spring for progress. With Reduce Motion, changes are immediate.

## Components

Shared components live in `Sources/BoLearn/Design/`. Reach for these before writing a new control.

| Component | Purpose |
| --- | --- |
| `PageScaffold` | Page header (display title, subtitle, trailing actions) over scrolling content at the standard width |
| `.card()` | The standard surface, with optional tint |
| `SectionTitle`, `Eyebrow` | Headings inside a page |
| `Pill` | Short status or attribute, soft or filled |
| `ProgressRing`, `MeterBar`, `LevelMeter` | Progress toward a whole, a linear measure, and a five-step skill level with its target |
| `StatTile` | One number with its label and trend line |
| `IconBadge` | A course or feature mark: a symbol on a tinted rounded square |
| `EmptyState` | What this place is for and the one action that fills it |
| `DifficultyDots`, `PriorityMark`, `KeyCap` | Small indicators for difficulty 1 to 5, priority P0 to P3, and a keyboard shortcut |
| `MarkdownView` | Lesson text: headings, lists, tables, code, callouts and reveal-to-check questions |
| Button styles `boPrimary`, `boSecondary`, `boGhost`, `boChip(selected:)` | Filled jade, bordered neutral, text-only, and a selectable chip |

Fenced code uses the monospaced code type on `sunken`. Supported languages apply the syntax palette to tokens and use `ink` for the remaining text. Plain code uses `ink` throughout. Preserve selection, indentation, line breaks and horizontal scrolling at both the lesson and tutor widths. The header shows the fence language and a localized action that copies the source text.

Practice prompts with fenced code reuse the same code block before the answer controls. Keep the practice prompt type for the surrounding prose so the question remains easy to find.

The Go practice editor uses the same monospaced code face, `sunken` surface and syntax palette. Apply colors only to the text layout so edits, copy and undo operate on plain source. Keep the standard-input well and output console in the plain code style. The editor offers no completion, code suggestions or inline predictions.

## Structure

The window has a sidebar and a content area. The sidebar holds five destinations, the learner's active courses, the task center, Focus (Zen Mode) and Settings. The app menu also opens the task center when the sidebar is hidden.

Material progress can be minimized to return to the study window. The task center lists the courses with work, their state and completed material counts. Opening a course task shows its scope, current material, progress, controls and reported token total. The total uses input plus output and advances as reports arrive, including when the learner is studying elsewhere. The view identifies pending or partial usage. State has a readable label in every appearance.

| Destination | Shortcut | Question it answers |
| --- | --- | --- |
| Today | ⌘1 | What should I do now, and how long will it take? |
| Courses | ⌘2 | What am I learning, and how far along is each course? |
| Review | ⌘3 | What is due to be remembered, and what is coming? |
| Skill map | ⌘4 | What can I do, at what level, and how fresh is it? |
| Insights | ⌘5 | How consistently am I studying, and what have I done? |

A course opens on its **course home**: the goal, the route as chapters and lessons, the skills it builds and the plan. A lesson opens in the **study workspace**: the route on the left, the lesson in the middle and the tutor on the right. Both side panels can be hidden. A lesson is worked through in two steps, Learn then Practice, shown as a stepper under its title.

Show a secondary follow-up action above the question navigator when a lesson has unresolved mistakes. Open the resulting set in a sheet with a first-try confirmation count above the standard practice card. Mark a source confirmed on a new question with a checkmark seal and a localized description in the navigator. In a scheduled review, the same action replaces the question in its current slot and keeps the review footer.

A recall card has a plain-text answer well and a primary Submit answer action. While grading, the well is locked and the submit action makes room for a compact, localized progress indicator and a Cancel action. Place the verdict and its feedback above a read-only reference answer and key points, followed by the standard practice actions.

The lesson tutor places a sent question immediately in a learner bubble aligned to the right. Beneath it, a compact, indeterminate indicator occupies the tutor's reply position. Give the indicator a localized accessibility label. While the learner waits, the composer's Send action changes to Stop. The complete reply takes the indicator's place and uses the same Markdown treatment as earlier replies.

Drag the lesson tutor's divider to set a preferred width. Available space caps the displayed width and the route gives way when needed. Measure the code and other Markdown blocks before laying out a reply bubble. The tutor header offers a confirmed clear action for the current conversation.

The Daily recall desktop widget pairs one short retrieval prompt with a clear way back to study. The small widget has one tap target that opens Today. The medium widget gives Today and Review distinct, labelled targets. The prompt comes from a weekly rotation of bundled text. Both sizes must be legible in the macOS widget gallery and on the desktop in each supported language.

## Writing

- Name things by what the learner does: "Today", "Review", "Continue". Avoid system words such as "dashboard", "queue" or "generate" where a plainer one exists.
- A recommendation is a sentence with a reason: "Review 12 items. They are due today across two courses."
- Buttons are verbs in sentence case. Errors say what happened and what to do next.
- Every string ships in English, Simplified Chinese, Japanese and Korean, written naturally in each language.

## Model setup and the sandboxed library

Use the same provider row stack in Settings and in sheets. Place the provider picker first. For a custom service, show the HTTPS base address field and apply action. Show the destination, permission toggle, wrapping disclosure and privacy link before the credential and optional model fields. Keep the removal action available without permission. Use existing secondary and ghost button styles. Show discovery or manual verification according to the model field. In the sandboxed edition the library card reveals its folder in Finder, About links to privacy, and a failed library open offers retry. All labels and disclosures use the four String Catalog languages.
