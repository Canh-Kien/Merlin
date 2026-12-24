# Askling

*Askling was called Merlin. The source folder and the data folder still have that name.*

A macOS menu-bar helper for side questions about text on your screen. It asks Claude through the `claude` command line tool, so it needs no API key.

## What it does

- **Highlight and ask.** Select text in any app. An ask box appears above it: click it, type a question and press Return. Press Return on an empty box to open the chat.
- **Ask without a highlight.** Option+Shift+Tab opens a chat at the mouse.
- **Snip and ask.** Hold Tab and press `\`, then drag a box around a diagram, a scanned page or any text you cannot select.
- **Follow-ups.** Ask more in the same chat, or press Go deeper for a longer answer. If an answer fails, the chat says why and Try again asks the same question.
- **Ask about a part of an answer.** Highlight words inside an answer and the ask box opens there. The question goes to the same chat, with the part above it.
- **Model and effort.** Settings > General > New chats sets the Claude model and how hard it thinks. The same place sets what a highlight shows: the full ask box, or a small logo that opens it.
- **Web and screen.** Claude can search the web and see your screen when a question needs it. Tap Shift twice to add a screenshot.
- **Four sizes.** Small, Default, Large and Full Screen, from the button at the top of a chat. On the full screen, the text or snip that you ask about stays in view on the right.
- **Pictures.** Ask for a drawing, a diagram or a chart. Claude writes it as SVG, and Askling shows the picture, with Copy, Save and Code. Claude cannot make photos.
- **Photos, files and your Library.** The plus button adds a photo, a PDF, a Word file, a text file, or something from your Library to your question. Your Mac reads the file; its words or pictures go to Claude.
- **Dictate and take a photo.** The microphone button writes what you say into the question box. Your voice stays on your Mac. The plus button also takes a photo of your page. The microphone and the camera are on only while you use them.
- **Maths and tables.** Equations, signs, units and chemical formulas are typeset. Comparisons and definitions show as tables.
- **Study tools.** Pick one with the grid button in the question box, or on the right of the full screen. *Research* searches online and links every fact. *Practice* writes exam questions, with diagrams, at Easy, Medium or Hard, and keeps each worked answer covered until you open it. *Simplify* says it again at Basic, Standard or Technical. *Mark my work* finds the line where you lose marks. *Explainer video* makes a short animated lesson that plays in the chat or on the full screen, with captions and a voice: your Mac's own, or a livelier open model (Qwen3-TTS) when it is set up in `Application Support/Merlin/Voice` (see `Narrator.swift`). Practice and videos use Opus, the others use Sonnet.
- **Teaching styles.** Pick how answers teach, in the plus menu: Why first, Your turn, Picture it, Hints only or Key points. In Settings, Answers, one typed line makes your own.
- **Your rules.** Settings > Rules holds your Context and Rules. They go into every chat.

## Chats

- Chats stay on screen until you close them or put them away. There is no limit.
- The two beings beside the newest answer show what happens: they take turns while Claude thinks, lines pass between them while it searches, and one turns red when it fails.
- Rest the mouse on the handle at the right edge of the screen. Your chats slide in as boxes with one word each, newest first, with the saved ones below. Point at a box to see the full title, and click it to open the chat. Click the logo beside them to open the Library. Hold Tab and press `]` does the same without the mouse.
- The handle turns yellow when a chat you put away has a new answer.
- Drag the top of a chat to move it.

## Library

Open it with Cmd+Shift+L.

- Everything is on one page, newest first. Search it, or show only chats, notes or screenshots.
- Click a card to open it. Esc goes back. The arrow keys, Return and Delete work too.
- Every chat is saved on your Mac, named and filed into a sector. You can turn this off.
- The bookmark at the top of a chat keeps the newest answer in Notes, and keeps the chat at the top of the Library. Notes are also written as Markdown to `Documents/Merlin Notes`.
- Screenshots you take (Cmd+Shift+3, 4, 5 or a snip) are saved. Your Mac reads their text and gives each one a title. Search finds their words, and also what they show: try "graph" or "map".
- Re-label asks Claude Haiku for a better title. It sends the app name, the window title and the text, not the picture.
- Deleted items wait in the Bin for 30 days.

Change the shortcuts in Settings > Shortcuts.

## Models and data

- Chats use `claude-sonnet-5-6` (the menu bar's Model item can pick Haiku or Opus). Chat names, sector descriptions and Re-label use Haiku.
- The text you highlight, your questions, and any screenshot, photo or file sent with them go to Claude. Askling has no server and no analytics.
- Your data is in `~/Library/Application Support/Merlin`.

## Install

You need macOS 26, the Swift toolchain and the `claude` CLI, signed in.

```sh
./scripts/setup-signing.sh   # once, so macOS keeps the permissions between builds
./build.sh --install         # builds, replaces ~/Applications/Askling.app and starts it
```

Allow **Accessibility** (to read the highlight) and **Screen Recording** (for snips and screen context).

## Build and test

```sh
swift build -c release
.build/release/Merlin --unittest
```

`--uishots <dir>`, `--settingsshots <dir>`, `--chromeshots <dir>`, `--glyphshots <dir>` and `--sectorshots <dir>` draw pictures without opening a window. `--livecheck <dir>` makes real Claude calls and costs tokens.

## Removed features

The app once had voice, agents, a local model, an MCP server, video summaries, separate lesson drawings and quizzes. They are in the git history. Old chats still open: those blocks show as plain text, and the files on disk stay where they are.
