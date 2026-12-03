# Contributing to BoLearn

## Internationalization

Every change to user-visible UI must ship in the same change with complete Simplified Chinese, English, Japanese, and Korean localization. Use the String Catalogs for menus, actions, empty states, errors, chart labels, and accessibility text. Check placeholders, plurals, and layouts with long translations. Run `python3 scripts/check_localizations.py` before submitting. Keep course content language, target language, and UI language independent.

## Privacy

Everything committed or pushed to the remote repository must be free of private information. This applies to code, configuration, commit messages, documentation, changelogs, screenshots, logs, test fixtures, and build artifacts. Use purpose-made fictional data for public examples and tests. Keep real goals, materials, prompts, answers, behavior and habit histories, usage statistics, exports, archives, and migration backups under the repository's ignored `learning-data/` directory. Never force-add it. Credentials belong to the system Keychain or the provider's own credential store.

Review staged paths and content before committing. Check already tracked paths and commit history before the first public release. Ignore rules do not remove previously tracked data.

## Design

Follow the interface design contract in `docs/DESIGN.md`. Take every color, type style, radius and spacing value from `Theme`, and build screens from the shared components in `Sources/BoLearn/Design/`. When a token, a shared component or the screen structure changes, change the contract in the same commit.

## Learning method

The rules that decide what a learner studies, reviews and sees next live in `Sources/BoLearnCore` with their tests: the generation instructions, the structure check, the review schedule and the daily planner. Keep that module free of interface, storage and provider code so its tests run on Linux as well as macOS. A change to an instruction, a schedule or the planner is a product change. Cover it with a test and record it in the specification.

## Verification

The application target builds only on macOS. `swift test` runs everything on a Mac. On other systems it runs the `BoLearnCore` tests, and continuous integration on macOS is the compiler for the rest: push a branch named `work/<topic>` for a build, test and image run, or `release/<version>` to also package the app and run the desktop smoke test. Report application code as unverified until a macOS build and test run has passed.

Look at what you build. Tests can render any view to an image (`Tests/BoLearnTests/SnapshotSupport.swift`), and continuous integration keeps those images with each run. For a change to a screen, render it in both appearances and in all four languages, and inspect the images before submitting.

## Maintenance

Write every `AGENTS.md`, product specification, changelog and maintenance record in English. The app's four interface languages remain part of its localization requirements.

Keep the current product contract in `docs/PRODUCT_SPEC.md` and the specification history in `docs/specs/`. Preserve the original design and the first implementation baseline. For every added or changed feature and every bug fix, add a specification to the relevant release document. For a fix, describe the triggering conditions, the observed failure, the corrected behavior and how to verify it. Record compatibility or migration details where relevant. Add new release documents to `docs/specs/README.md` and update the current specification when the product contract changes.

Include a public software-change entry under `docs/changes/` with each application change. Run `python3 scripts/changelog.py` to regenerate `CHANGELOG.md` and `python3 scripts/changelog.py --check` to verify it. Include the specification and maintenance records in the same proposed change as the corresponding code.

## Publishing updates

`Bosn/BoLearning` has an independent public history. Prepare updates in a checkout of this repository with their matching tests, specifications and change records. Use fictional data for examples and screenshots. Review the exact diff, image metadata, commit identity, tag and release assets before publication.

For every synchronized update, obtain fresh, explicit maintainer confirmation of the destination, reviewed changes and intended actions before pushing a branch or tag, opening a pull request, or publishing a release. Earlier approvals apply only to the named publication. Keep synchronization manual.
