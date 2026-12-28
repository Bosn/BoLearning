# Changelog

## 0.5.0

- Choose a model service, including OpenAI, Claude, Gemini, DeepSeek, Ollama and compatible APIs. Review the destination, authorize requests, then load models or test a model ID. Each destination keeps its own key and model choice.
- Start offline in the sandboxed Mac edition with eight English-language lessons on everyday Japanese and reading Go. The source build retains its repository library, Codex CLI and local Go runner.

[Release specification](docs/specs/0.5.0.md)

## 0.4.7

- Request new questions about mistakes during lesson practice and spaced review. A correct, unassisted first answer on a follow-up counts toward the lesson while preserving the original wrong answer.
- Opening a review immediately after practice now waits for an answer in that review session.

[Release specification](docs/specs/0.4.7.md)

## 0.4.6

- Render Markdown code fences in practice prompts as syntax-highlighted code blocks with a copy action.

[Release specification](docs/specs/0.4.6.md)

## 0.4.5

- Grade open-ended recall answers with the configured AI model and show feedback alongside the reference answer.
- Highlight Go syntax as learners edit coding exercises, with offline colors and no code suggestions or autocomplete.

[Release specification](docs/specs/0.4.5.md)

## 0.4.4

- Highlight fenced code in lessons and tutor replies, with offline support for Go, C, C++, Java, TypeScript, JavaScript and other languages in light and dark appearances.

[Release specification](docs/specs/0.4.4.md)

## 0.4.3

- Fit long code blocks into the tutor transcript and make the tutor divider adjustable.
- Allow clearing the displayed conversation and model context for one lesson revision.
- Preserve submitted questions and completed replies in private, linked learning events for analysis.

[Release specification](docs/specs/0.4.3.md)

## 0.4.2

- The lesson tutor now shows your question as soon as you send it. A compact indicator beneath it shows where the reply will appear.
- Use Stop in the composer while the tutor is replying. If you stop a typed question or the request fails, its text returns to the composer. Quick requests preserve your unsent draft.
- A successful reply appears and is saved once with its question. The library stays at format 2 and requires no migration.
- Add BoLearn's Daily recall widget to your Mac desktop from Edit Widgets for a daily retrieval prompt. Click the small widget to open Today, or use the medium widget to open Today or Review. The prompts work offline and use no private course data.

[Release specification](docs/specs/0.4.2.md)

## 0.4.1

- Minimize material generation to keep studying. Open the task center from the sidebar or app menu to check progress and return to a task.
- Individual readings, practice sets and chapter or course batches share a queue. Up to three courses run concurrently. Each course writes one item at a time, and waiting courses start in arrival order.
- A submitted task keeps its provider, model options and instructional language while you change settings for another course.
- Each material task shows its reported token total (input plus output), including new usage reported while it runs in the background.
- Quitting stops outstanding requests and keeps completed materials. The library stays at format 2 and requires no migration.

[Release specification](docs/specs/0.4.1.md)

## 0.4.0

- Redesigned the whole interface on a design contract of its own: a sidebar with Today, Courses, Review, Skill map and Insights, a serif display face, one color per course, and one primary action on each screen, in both appearances and all four languages.
- Courses are now designed backward from what you want to be able to do. A new goal can carry your level, purpose, scope, time per sitting and style. Each chapter states its outcome and each lesson its objective, kind and duration. A structure check reports what departs from the design rules, and you can ask for changes in a sentence before starting.
- Lessons are written as a learning cycle with questions to answer before revealing each answer, and are drawn with real headings, lists, tables, code, callouts and reveal cards.
- Practice gains hints, answer-from-memory questions that you grade yourself against a model answer, keyboard control, and a summary of each set. The app now orders answer options itself.
- Everything you have answered returns for review after 1, 3, 7, 14, 30, 60 and 120 days. A miss stays due until you recall it, then starts again. Review shows what is due, what is coming, and runs a session mixed across courses.
- Today plans each day to fit a daily goal and study days: review first, then one lesson, with a reason for every step. Courses can be active, review only or paused, can have a target date, and show a projected finish. Streaks respect rest days.
- Opening a course shows its home: the route, the plan, the skills and how much has settled into memory. Any lesson can be marked as already known.
- A reply from the model that cannot be read or fails validation is repaired once automatically.
- Fixed a build failure on slower machines and a packaging failure in which the release executable would have contained the build directory's path.
- The learning method now lives in a separately tested module, and continuous integration builds, tests, renders the interface and packages the app on macOS.
- The learning library stays at storage format 2 and needs no migration. New optional fields and two new plan files are added. Earlier answers count toward the review schedule, so a long-standing library may begin with many reviews due. A library used with 0.4.0 should not be opened with an earlier version.

[Release specification](docs/specs/0.4.0.md)

## 0.3.0

- Added post-study difficulty and course sequencing feedback. Three consecutive ratings of distinct items can trigger a scoped suggestion. Learners choose whether to change the difficulty, mark familiar material as known, or defer difficult items.
- Recommendations, practice order and future generated material respect accepted adjustments. Learners can revisit their decisions in history and practise at the adjusted level alongside the original exercises.
- Added local interaction logs for screen and feature usage, clicks, and active dwell time. The private library is ignored by Git and checked before use.
- Reorganized learning history around studied chapters, lessons, practice progress, Japanese daily study and skill challenges. Technical provider metadata remains available in the private records.
- Storage format 2 gains optional difficulty estimates, feedback events and optional practice sets. Existing outlines, questions and answers remain readable without migration. Interaction logs are written under the private library.

[Release specification](docs/specs/0.3.0.md)

## 0.2.2

- Added live activity details, elapsed time and estimated progress to AI requests across the app. Provider events and short learner-facing approach summaries update the display during generation.
- Goal and background inputs lock during outline generation. Pause or cancel keeps the draft editable, and resuming restarts the unfinished request. Completed batch items stay saved.
- Outline previews use the study window's available space and show chapters and lessons expanded. Course pages provide direct access to viewing and editing the outline.
- The learning library stays at format 2 and requires no migration.

[Release specification](docs/specs/0.2.2.md)

## 0.2.1

- Simplified goal creation to the learning goal and starting point. Language courses infer the language being studied from the goal.
- New materials and tutor replies use the current app language, including in existing courses. The default follows macOS. Previously saved materials and study records retain their original content.
- Codex subscription settings now offer Fast and UltraFast when the account's selected model supports them. Existing Fast preferences carry forward, and opening provider settings refreshes the older model list.
- The study desk has one prominent New learning goal button, with first-course guidance and a sample goal for beginners.
- Added Zen Mode with native macOS full screen, collapsible course navigation and centered study layouts for large displays.
- Outline previews, lectures and exercises show provider-reported input and output token counts. Chapter and course generation summarize the reported usage of the batch.
- The learning library remains at storage format 2 and requires no migration.

[Release specification](docs/specs/0.2.1.md)

## 0.2.0

- Introduced the native four-language macOS learning workspace with two user-configured model providers.
- Added editable course outlines, local lectures, exercises, review scheduling, capability challenges, and history.
- Added Go execution and Japanese vocabulary, listening, and scenario practice.
- Storage format 2 adds a generation ID to course snapshots. Format 1 libraries are backed up under the private backups directory before conversion; lessons and append-only events retain their IDs.

[Release specification](docs/specs/0.2.0.md)
