# Merlin

A macOS menu-bar helper for side questions about text on screen. Swift + SwiftPM, no Xcode. Needs macOS 26. It drives the local `claude` CLI, with no API key.

## Layout
- `Sources/Merlin/`: the app and its tests (`*Tests.swift`). Large folder: search for symbols, read only the lines you need.
- `Sources/SwiftMath/`: vendored LaTeX typesetter. Do not edit.
- `README.md`: full feature and test documentation. If the docs and the code disagree, the code wins.

## Build and test
```
swift build -c release
.build/release/Merlin --unittest
```
- Run both after each code change. A release build can take more than 10 minutes, so run it in the background.
- Headless and safe: `--unittest`, `--uishots`, `--chromeshots`, `--glyphshots`, `--sectorshots`, `--settingsshots`.
- `--livecheck` and `--assistantcheck` make real model calls. They cost tokens.
- Other test and demo flags can open windows or use the microphone. Ask before running them.

## Rules
- Warn the user before `./build.sh --install`. It stops the running app and replaces it.
- No windows or demos on the user's screen without consent.
- Merlin must not depend on the user's `~/.claude` hooks or `CLAUDE.md`.
- Do not download tools without permission.

## Git and publishing
- Commit on `main`. The local history stays private.
- The GitHub repo is public and takes one squashed commit per publish. Never run a plain `git push` of `main`.
- Never force-push. Never pull or merge `origin/main` into `main`.
- Before a publish: no keys or tokens in the tree, no ignored file tracked, no pictures of real chats, author uses the `users.noreply.github.com` address.
