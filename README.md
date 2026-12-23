# Merlin

A macOS menu-bar helper for side questions about text on your screen. It asks Claude through the `claude` command line tool, so it needs no API key.

## What it does

- **Highlight and ask.** Select text in any app. An ask box appears above it: click it, type a question and press Return. Press Return on an empty box to open the chat.
- **Ask without a highlight.** Option+Shift+Tab opens a chat at the mouse.
- **Snip and ask.** Hold Tab and press `\`, then drag a box around a diagram, a scanned page or any text you cannot select.
- **Chips and follow-ups.** Simpler, Example?, Define terms, Summarize (overall meaning, or keywords) and Go deeper.
- **Web and screen.** Claude can search the web and see your screen when a question needs it. Tap Shift twice to add a screenshot.
- **Side panels.** When a chat fills the screen, your Library is on the left (a click adds a screenshot or a note to the question) and the source is on the right.
- **Pictures.** Ask for a drawing, a diagram or a chart. Claude writes it as SVG, and Merlin shows the picture, with Copy, Save and Code. Claude cannot make photos.
- **Photos and files.** The plus button adds a photo, a PDF, a Word file or a text file to your question. Your Mac reads the file; its words or pictures go to Claude.
- **Maths and tables.** Equations are typeset. Comparisons and definitions show as tables.
- **Learn mode.** Answers follow the size of the question and highlight the key terms.
- **Your rules.** Settings > Rules holds your Context and Rules. They go into every chat.

## Chats

- Chats stay on screen until you close or minimize them. You can have up to 10.
- The small sidebar at the top right shows each chat as working, done or failed. Click a row to open its chat.
- Hold Tab and press `]` to fold the sidebar.
- Drag the top of a chat to move it. Drag an edge to resize it.

## Library

Open it with Cmd+Shift+L.

- Everything is on one page, newest first. Search it, or show only chats, notes or screenshots.
- Click a card to open it. Esc goes back. The arrow keys, Return and Delete work too.
- Every chat is saved on your Mac, named and filed into a sector. You can turn this off.
- Keep saves an answer to Notes. Notes are also written as Markdown to `Documents/Merlin Notes`.
- Screenshots you take (Cmd+Shift+3, 4, 5 or a snip) are saved. Your Mac reads their text and gives each one a title.
- Re-label asks Claude Haiku for a better title. It sends the app name, the window title and the text, not the picture.
- Deleted items wait in the Bin for 30 days.

Change the shortcuts in Settings > Shortcuts.

## Models and data

- Chats use `claude-sonnet-5-6` (the menu bar's Model item can pick Haiku or Opus). Chat names, sector descriptions and Re-label use Haiku.
- The text you highlight, your questions, and any screenshot, photo or file sent with them go to Claude. Merlin has no server and no analytics.
- Your data is in `~/Library/Application Support/Merlin`.

## Install

You need macOS 26, the Swift toolchain and the `claude` CLI, signed in.

```sh
./scripts/setup-signing.sh   # once, so macOS keeps the permissions between builds
./build.sh --install         # builds, replaces ~/Applications/Merlin.app and starts it
```

Allow **Accessibility** (to read the highlight) and **Screen Recording** (for snips and screen context).

## Build and test

```sh
swift build -c release
.build/release/Merlin --unittest
```

`--uishots <dir>`, `--settingsshots <dir>`, `--chromeshots <dir>`, `--glyphshots <dir>` and `--sectorshots <dir>` draw pictures without opening a window. `--livecheck <dir>` makes real Claude calls and costs tokens.

## Removed features

Merlin once had voice, agents, a local model, an MCP server, video summaries, separate lesson drawings and quizzes. They are in the git history. Old chats still open: those blocks show as plain text, and the files on disk stay where they are.
