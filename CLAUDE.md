# Merlin

A macOS menu-bar helper for side questions about text on screen. Swift + SwiftPM, no Xcode. Needs macOS 26. It drives the local `claude` CLI, with no API key. Chats use `claude-sonnet-5-6` (`ModelChoice.answerID`) unless you pick Haiku or Opus in the menu bar or in Settings. `Models.swift` says which model does which job.

## Layout
- `Sources/Merlin/`: the app and its tests (`*Tests.swift`). Large folder: search for symbols, read only the lines you need.
- `Sources/SwiftMath/`: vendored LaTeX typesetter. Do not edit.
- `README.md`: short feature and test overview. If the docs and the code disagree, the code wins.
- `Drawing.swift`: pictures in answers. Claude writes SVG, which is cleaned and drawn in a web view that is never shown (scripts off, nothing loads).
- `Dictation.swift` and `Camera.swift`: the only users of the microphone and the camera. Tests must keep the fakes in `VoiceTests.swift`.
- Voice clips, agents, local mode, MCP, video summaries, lesson drawings and quizzes were removed. Old chats and stored settings keys must keep working (`OldBlocks.swift`); never delete the user's data on disk, except when the user deletes it in the app (a chat deleted for good also loses its old `Visuals/<chat id>` folder).

## Build and test
```
swift build -c release
.build/release/Merlin --unittest
```
- Run both after each code change. A release build can take more than 10 minutes, so run it in the background.
- Headless and safe: `--unittest`, `--uishots`, `--chromeshots`, `--glyphshots`, `--sectorshots`, `--settingsshots`.
- `--livecheck` makes real model calls. It costs tokens.
- Other test and demo flags can open windows. Ask before running them.

## Rules
- Install each finished new version without asking, with `ship.py go` (see Git and publishing), then tell the user. Don't run `./build.sh --install` by hand. It stops the running app and replaces it. First: the work is committed, and no other session is building, installing or part-way through a change.
- No windows or demos on the user's screen without consent.
- Merlin must not depend on the user's `~/.claude` hooks or `CLAUDE.md`.
- Do not download tools without permission.

## Git and publishing
- Commit on `main`. The local history stays private.
- The GitHub repo is public and takes one squashed commit per publish. Never run a plain `git push` of `main`.
- Never force-push. Never pull or merge `origin/main` into `main`.
- Publish each finished, tested change without asking, but only after a check of everything the push adds (text and pictures) for keys, private data and personal details. If anything is unclear, do not push: show the user first.
- Before a publish: no keys or tokens in the tree, no ignored file tracked, no pictures of real chats, author uses the `users.noreply.github.com` address.
- To install and publish a finished, committed change, run `python3 ~/.claude/tools/ship/ship.py go -m "<what changed>"` in the background. It tests, checks for keys, backs up, installs, and pushes one squashed commit. Don't do those steps by hand.
- If it prints a review list, read every line, open every picture on it, and then run it again with `--seen <ID>`. If anything there is private or unclear, don't: show the user first.
- Exit code 4 means that another session is shipping. Wait, then run `status`.
