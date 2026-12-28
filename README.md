# BoLearn

**English** · [简体中文](README-CN.md)

BoLearn is a local-first study app for macOS. Give it a goal such as “write a Go command-line tool” or “order lunch in Japanese.” It works backward from what you want to do, drafts a course you can edit, and plans when to learn something new and when to practice it again.

[![BoLearn Today with a review session, the next lessons and a daily time budget](docs/screenshots/today.png)](docs/screenshots/today.png)

## How studying works

- **Design a course around a task.** Describe your starting point, the outcome and how much time you have. Read the proposed chapters and completion criteria, ask for a revision, or edit the outline yourself.
- **Know what to do when you sit down.** Today fits due reviews and a next lesson into your daily plan. Set study days, give a course a target date, or switch it to review only while you focus elsewhere.
- **Practice the skill you came to learn.** Read a worked example, try a question before revealing its answer, then practice from memory. Run Go code against test cases or listen to and answer a Japanese vocabulary prompt. A lesson tutor can give a hint about the exercise in front of you.
- **See what you can still recall.** Independent answers advance a knowledge point through intervals from one day to 120 days. A miss, a guess or a hint keeps it due. The skill map shows which ideas need attention and the evidence behind a passed skill challenge.
- **Keep a course useful as you improve.** Mark familiar lessons as known. Repeated difficulty feedback can trigger a proposal to change future material, and you choose which adjustments to apply.

## Inside the app

All five screenshots use the repository’s fictional demo library. Open any image at full size.

| Read a Go lesson and try its checks | Practice everyday Japanese |
| --- | --- |
| [![Go lesson about returning and wrapping errors, with a reading route and code example](docs/screenshots/go-lesson.png)](docs/screenshots/go-lesson.png) | [![Daily Japanese vocabulary question with four possible answers](docs/screenshots/japanese-practice.png)](docs/screenshots/japanese-practice.png) |
| **Plan a spaced review session** | **Explore the skills in a course** |
| [![Review dashboard showing items due, their courses and the upcoming review forecast](docs/screenshots/review.png)](docs/screenshots/review.png) | [![Skill map showing a course’s skill branches and the memory state of its knowledge points](docs/screenshots/skill-map.png)](docs/screenshots/skill-map.png) |

## Mac App Store edition

This sandboxed build includes eight offline lessons on everyday Japanese and reading Go. It keeps a separate library, does not execute code and does not use the Codex CLI. [Support](docs/SUPPORT.md) · [Privacy](docs/PRIVACY.md) · [Provider list](docs/specs/0.5.0.md)

## Build from source on macOS

You need macOS 14 or later, Git, Python 3 and the full Xcode app. Open Xcode once to finish setup. In **Xcode → Settings → Locations → Command Line Tools**, select that Xcode installation. The first command below checks that the String Catalog compiler is available.

```sh
xcrun --find xcstringstool
git clone https://github.com/Bosn/BoLearning.git BoLearn
cd BoLearn
./scripts/build-app.sh
open dist/BoLearn.app
```

The app opens directly from `dist/` and finds the cloned workspace there. To install it for regular use, quit BoLearn, drag `dist/BoLearn.app` to **Applications** in Finder, and open it from there. If prompted on first launch, click **Choose repository…** and select the cloned **BoLearn** folder. You can change the folder later under **Settings → Library**.

## Try it

**Explore with sample data.** The following commands create a separate demo workspace containing Go, Japanese and database courses. Launch this copy to try saved lessons and reviews offline.

```sh
demo_workspace="$(mktemp -d)"
python3 scripts/ci/demo_library.py "$demo_workspace"
BOLEARN_WORKSPACE="$demo_workspace" dist/BoLearn.app/Contents/MacOS/BoLearn
```

**Create your own course.** Open Settings and select a provider. For a ChatGPT subscription, sign in with ChatGPT in the locally installed Codex CLI, then choose **Connect and load models**. For a model API, check the displayed destination, allow requests, enter your own key and load models. You can also enter a model ID to test it directly. Keys are stored in macOS Keychain. Provider fees may apply. Local Ollama needs no key. Choose **New learning goal**, review the outline, and start your first lesson. Install Go to run programming exercises and a Japanese system voice for listening practice.

**Use the desktop widget.** Install the packaged app in Applications and open it once. Choose **Edit Widgets** on the desktop and add BoLearn’s **Daily recall** widget. Its offline prompt changes each day. The small widget opens Today and the medium widget also links to Review.

## What stays on your Mac

BoLearn needs no separate account. Course files, saved lessons, answers, tutor conversations, progress and exports live in the selected workspace’s Git-ignored `learning-data/` folder. Saved materials, local exercises and scheduled reviews work offline. Course generation and tutor replies send the relevant goal, lesson or question context to the model provider you select. The interface supports English, Simplified Chinese, Japanese and Korean.

## Building the sandboxed edition

Run `python3 scripts/store/project.py` and open `dist/store/BoLearn.xcodeproj` in Xcode. Select your own signing team and set the project build setting `BOLEARN_ID` to your own bundle identifier. Archive the BoLearn scheme for macOS. Treat generated projects and archives as local build products. Run `swift test -Xswiftc -DAPP_STORE --filter 'StoreEditionTests|ModelEndpointTests'` to test the store configuration.

## Development

```sh
swift test
python3 scripts/check_localizations.py
python3 scripts/changelog.py --check
```

macOS runs the full test suite. Linux runs the `BoLearnCore` tests for the learning method. The Swift package opens in Xcode, and the packaging script builds an ad-hoc signed app.

<details>
<summary>Screenshot, widget and desktop checks</summary>

- Set `BOLEARN_SHOTS` to an output folder before running `swift test` to render the interface from fictional fixtures. The [macOS screenshot tour](Sources/BoLearn/App/SnapshotTour.swift) captures the running debug app across its main screens.
- Run `./scripts/tests/widget-smoke.sh dist/BoLearn.app` to check the packaged widget. Add `--simulate` for Apple’s WidgetKit Simulator, or run `./scripts/tests/widget-preview.sh` for both sizes, four languages and both appearances.
- The desktop smoke test uses an offline synthetic provider to create, revise and study a course. It also checks review, navigation, language switching and privacy with a demo library. From a terminal with Accessibility access, run `swiftc scripts/tests/desktop-smoke.swift -o /tmp/desktop-smoke && /tmp/desktop-smoke dist/BoLearn.app`. Optional locale arguments include `en` and `ko`. Set `BOLEARN_SMOKE_SHOTS` to choose the output folder.

</details>

[Product specification](docs/PRODUCT_SPEC.md) · [Design contract](docs/DESIGN.md) · [Specification archive](docs/specs/README.md) · [Changelog](CHANGELOG.md) · [Contributing](AGENTS.md)

## License

[Apache License 2.0](LICENSE)
