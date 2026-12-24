import AVFoundation
import CryptoKit
import SwiftUI

/// The lively voice of the videos: an open voice model on this Mac (Qwen3-TTS, through MLX). Nothing is sent anywhere.
/// It is there only when its folder is: `Application Support/Merlin/Voice`, with `model` (the model's files) and `env` (a Python
/// environment that has mlx-audio). Without them, or when it fails, the Mac's own voice speaks.
///
/// Each scene is one sound file, made ahead, some scenes together. The program that makes them takes about 5 GB of memory, so it runs only
/// while there is something to make, and ends by itself soon after.
@MainActor
final class Narrator: ObservableObject {
    /// Nil: this Mac has no such voice (or a test runs, which must start nothing).
    static var shared: Narrator? = {
        let quiet = ["--unittest", "--unittest-part", "--uishots"]
        guard !CommandLine.arguments.contains(where: quiet.contains) else { return nil }
        let sounds = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Merlin/Voice", isDirectory: true)
        return Narrator(home: ClaudeSession.workingDirectory.appendingPathComponent("Voice", isDirectory: true), sounds: sounds)
    }()

    /// The voices that speak good English (the model's other ones have a strong accent). The first is the usual one.
    static let voices = [("aiden", "Aiden"), ("ryan", "Ryan")]
    /// The Mac's own voice, in the same menu.
    static let mac = "mac"

    /// What one scene says, and who says it.
    struct Line: Hashable {
        let text: String
        let voice: String

        init(_ beat: Film.Beat, voice: String) {
            (text, self.voice) = (beat.say, voice)
        }

        /// The name of its sound file. Other words or another voice: another file. (The number: how it is made.)
        var name: String {
            SHA256.hash(data: Data(["3", voice, Narrator.style, text].joined(separator: "\n").utf8)).prefix(16).map { String(format: "%02x", $0) }.joined() + ".wav"
        }
    }

    /// How every scene is said. The same words for all of them: another mood in each scene sounds like another person.
    nonisolated static let style = "Speak like a warm, friendly teacher who explains an idea to one student. Natural and engaged, in the same steady tone from start to end, with clear emphasis on the key words."

    private let home: URL, sounds: URL
    /// The sound files that are made (by name).
    @Published private(set) var made: Set<String> = []
    /// It could not start, or it stopped in the middle: the Mac's own voice speaks until the app starts again, or until a next film.
    @Published private(set) var failed = false
    private var asked: Set<String> = []
    private var helper: Process?
    private var input: FileHandle?
    private var rest = Data()

    init?(home: URL, sounds: URL) {
        guard ["model/config.json", "env/bin/python"].allSatisfy({ FileManager.default.fileExists(atPath: home.appendingPathComponent($0).path) }) else { return nil }
        (self.home, self.sounds) = (home, sounds)
        try? FileManager.default.createDirectory(at: sounds, withIntermediateDirectories: true)
        clean()
    }

    /// Only English for now: the other languages of a film go to the Mac's voices.
    nonisolated static func speaks(_ words: String) -> Bool { NSLinguisticTagger.dominantLanguage(for: words) == "en" }

    /// The file of this scene's sound, when it is made.
    func sound(_ line: Line) -> URL? {
        let url = sounds.appendingPathComponent(line.name)
        if made.contains(line.name) { return url }
        guard !asked.contains(line.name), FileManager.default.fileExists(atPath: url.path) else { return nil }
        made.insert(line.name)
        return url
    }

    /// Makes these scenes' sounds, in this order. What is made or asked for already is left out.
    func prepare(_ lines: [Line]) {
        let new = lines.filter { !$0.text.isEmpty && sound($0) == nil && !asked.contains($0.name) }
        guard !new.isEmpty, helper != nil || start() else { return }
        for line in new {
            guard let job = try? JSONSerialization.data(withJSONObject: ["text": line.text, "style": Self.style, "voice": line.voice, "out": sounds.appendingPathComponent(line.name).path]) else { continue }
            asked.insert(line.name)
            do { try input?.write(contentsOf: job + Data("\n".utf8)) } catch { return end(failed: true) }
        }
    }

    private func start() -> Bool {
        let p = Process(), pipes = p.attachPipes()
        p.executableURL = home.appendingPathComponent("env/bin/python")
        p.arguments = ["-I", "-u", "-c", Self.program, home.appendingPathComponent("model").path]
        p.environment = ["HF_HUB_OFFLINE": "1", "TRANSFORMERS_VERBOSITY": "error", "HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]
        p.qualityOfService = .userInitiated
        p.standardError = FileHandle.nullDevice
        signal(SIGPIPE, SIG_IGN) // it can end while we write to it
        pipes.stdout.fileHandleForReading.readabilityHandler = { [weak self] file in
            let data = file.availableData
            if data.isEmpty { file.readabilityHandler = nil }
            Task { @MainActor in self?.read(data, from: p) }
        }
        p.terminationHandler = { [weak self] p in Task { @MainActor in if self?.helper === p { self?.end(failed: self?.asked.isEmpty == false) } } }
        do { try p.run() } catch { failed = true; return false }
        (helper, input, rest, failed) = (p, pipes.stdin.fileHandleForWriting, Data(), false)
        return true
    }

    /// One line for each finished file: its name.
    private func read(_ data: Data, from p: Process) {
        guard helper === p else { return }
        rest += data
        while let stop = rest.firstIndex(of: 10) {
            let name = String(decoding: rest[rest.startIndex..<stop], as: UTF8.self)
            rest = Data(rest[rest.index(after: stop)...])
            if asked.remove(name) != nil { made.insert(name) }
        }
    }

    private func end(failed: Bool) {
        try? input?.close()
        (helper, input, asked) = (nil, nil, [])
        self.failed = failed
    }

    /// Sounds not used for a month go, and the oldest when there are more than 300 MB.
    private func clean() {
        let folder = sounds
        DispatchQueue.global(qos: .utility).async {
            let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
            let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []).filter { $0.pathExtension == "wav" }
                .map { url in (url, try? url.resourceValues(forKeys: keys)) }.sorted { ($0.1?.contentModificationDate ?? .distantPast) > ($1.1?.contentModificationDate ?? .distantPast) }
            var total = 0
            for (url, v) in files {
                total += v?.fileSize ?? 0
                if total > 300_000_000 || (v?.contentModificationDate ?? .now).timeIntervalSinceNow < -30 * 86400 { try? FileManager.default.removeItem(at: url) }
            }
        }
    }

    /// Reads one job on each line, and says the name of each finished file. It ends when the app does, or after 40 seconds without a job.
    ///
    /// The model says the same words a little differently each time, and its pitch jumps from scene to scene (3 semitones and more). So
    /// two scenes are made at a time, four takes of each, and the take that is nearest to the voice's usual pitch, melody and speed is kept.
    ///
    /// It also stops too long, at a comma as long as at a full stop, and sometimes between two words that belong together ("two … x").
    /// `breathe` finds which place in the words each silence is at, and leaves what a person would: almost nothing inside a phrase, a short
    /// breath at a comma, a longer one after a sentence, longest after a long sentence or a question.
    static let program = #"""
        import sys, os, json, re, select, wave
        import numpy as np, mlx.core as mx
        from mlx_audio.tts.utils import load_model
        say, sys.stdout = sys.stdout, sys.stderr
        fd, held, jobs = 0, b"", []
        mx.set_cache_limit(512 << 20)
        model = load_model(sys.argv[1])

        def take(wait):
            global held
            while select.select([fd], [], [], wait)[0]:
                got = os.read(fd, 65536)
                if not got: os._exit(0)
                held += got
                *lines, held = held.split(b"\n")
                jobs.extend(json.loads(l) for l in lines if l.strip())
                wait = 0.05

        def tidy(a):
            loud = np.flatnonzero(np.abs(a) > 0.006)
            if not len(loud): raise ValueError("silence")
            a = a[max(0, loud[0] - 480): loud[-1] + 1440]
            f = a[: len(a) // 480 * 480].reshape(-1, 480)
            r = np.sqrt((f ** 2).mean(1)); r = r[r > 0.01]
            if len(r): a = a * (0.11 / np.sqrt((r ** 2).mean()))
            a = np.tanh(a * 1.05) * 0.95
            n = min(len(a), 240); a[:n] *= np.linspace(0, 1, n); a[-n:] *= np.linspace(1, 0, n)
            return a

        def places(text):
            """Each place between two words: how far into the words it is, what stands there (2: a sentence ends, 1: a comma, 0: nothing), and how long the sentence is so far."""
            out, at, since, words = [], 0.0, 0.0, text.split()
            size = lambda w: max(len(re.sub(r"\W", "", w)), 1) + 1.5
            for w in words[:-1]:
                n = size(w) + (1.5 if len(re.sub(r"\W", "", w)) == 1 and w not in ("a", "I") else 0)
                at += n; since += n
                end = w.rstrip("\"')]\u201d\u2019")[-1:]
                kind = 2 if end and end in ".?!" else 1 if end and end in ",;:\u2014\u2013" else 0
                out.append((at, kind, since, end == "?"))
                if kind == 2: since = 0.0
            return out, at + size(words[-1])

        def silences(a):
            quiet = np.sqrt((a[: len(a) // 240 * 240].reshape(-1, 240) ** 2).mean(1)) < 0.007
            out, i = [], 0
            while i < len(quiet):
                k = i
                while k < len(quiet) and quiet[k]: k += 1
                if 0 < i and k < len(quiet) and k - i >= 12: out.append((i * 240, k * 240))
                i = max(k, i + 1)
            return out

        def match(a, text):
            """Which silence is at which place: the cheapest way to put them in the same order."""
            found, (spots, whole) = silences(a), places(text)
            if not found or not spots: return []
            when, gone = [], 0
            for s, e in found: when.append((s - gone) / 24000); gone += e - s
            spoken = (len(a) - gone) / 24000
            due = [p[0] / whole * spoken for p in spots]
            missed = [0.0]
            for p in spots: missed.append(missed[-1] + (0, 0.15, 1.0)[p[1]])
            rows = [{-1: (0.0, None)}]
            for i, (s, e) in enumerate(found):
                row = {}
                for j in range(i, len(spots)):
                    own = (0.35 + 2.2 * (e - s) / 24000, 0.12, 0.0)[spots[j][1]] + 0.4 * abs(when[i] - due[j])
                    ways = [(cost + own + missed[j] - missed[k + 1] + 1.6 * abs(when[i] - due[j] - (when[i - 1] - due[k] if k >= 0 else 0)), k) for k, (cost, _) in rows[-1].items() if k < j]
                    if ways: row[j] = min(ways)
                if not row: return []
                rows.append(row)
            j = min(rows[-1], key=lambda j: rows[-1][j][0] + missed[-1] - missed[j + 1])
            out = []
            for i in range(len(found), 0, -1):
                out.append((*found[i - 1], *spots[j][1:])); j = rows[i][j][1]
            return out[::-1]

        def breathe(a, text):
            """The same words with a person's pauses, and how many seconds it had stopped inside a phrase."""
            parts, at, wrong = [], 0, 0.0
            for s, e, kind, since, asks in match(a, text):
                d = (e - s) / 24000
                if kind == 0: want = min(d, 0.07); wrong += d - want
                elif kind == 1: want = min(d, 0.09 + 0.22 * d)
                else: want = min(d, 0.26 + 0.0035 * min(since, 60) + 0.08 * max(0, min(d, 1) - 0.5) + (0.08 if asks else 0))
                cut = int((d - want) * 24000)
                if cut < 240: continue
                l = (s + e - cut) // 2
                piece, fade = a[at:l].copy(), np.linspace(0, 1, 120)
                piece[-120:] = piece[-120:] * (1 - fade) + a[l + cut - 120:l + cut] * fade
                parts.append(piece); at = l + cut
            return np.concatenate(parts + [a[at:]]), wrong

        def pitch(a):
            out = []
            for i in range(0, len(a) - 1920, 480):
                x = a[i:i + 1920] * np.hanning(1920)
                if np.sqrt((x ** 2).mean()) < 0.01: continue
                r = np.fft.irfft(np.abs(np.fft.rfft(x, 8192)) ** 2)[:480]
                k = 68 + int(np.argmax(r[68:342]))
                if r[k] > 0.5 * r[0]: out.append(24000 / k)
            return np.array(out)

        def off(a, wrong, job):
            """How far a take is from the voice's usual one: pitch, melody, speed, and stops where nobody stops."""
            usual, heard = {"aiden": 138, "ryan": 158}.get(job["voice"], 140), pitch(a)
            pace = len(job["text"].split()) / (len(a) / 24000)
            if len(heard) < 5: return 99
            z = 12 * np.log2(heard / usual)
            z = z[np.abs(z) < 14]
            return abs(12 * np.log2(np.median(heard) / usual)) + 0.7 * abs(z.std() - 3.6) + 3 * abs(np.log2(pace / 3.1)) + 1.5 * wrong + (0 if 1.3 < pace < 6 else 50)

        TAKES = 4
        while True:
            take(0 if jobs else 40)
            if not jobs: break
            now, jobs[:] = jobs[:2], jobs[2:]
            for seed in (1, 2, 3):
                again, parts = [], {}
                mx.random.seed(seed)
                each = [j for j in now for _ in range(TAKES)]
                most = int(max(len(j["text"].split()) for j in now) * 9 + 60)
                for r in model.batch_generate([j["text"] for j in each], voices=[j["voice"] for j in each], instructs=[j["style"] for j in each], lang_code="english", temperature=0.6, max_tokens=most):
                    parts.setdefault(r.sequence_idx, []).append(np.array(r.audio.astype(mx.float32)).reshape(-1))
                for i, j in enumerate(now):
                    takes = []
                    for k in range(i * TAKES, (i + 1) * TAKES):
                        try: takes.append(breathe(tidy(np.concatenate(parts[k])), j["text"]))
                        except Exception: pass
                    takes = sorted(((off(a, wrong, j), n, a) for n, (a, wrong) in enumerate(takes)), key=lambda t: t[:2])
                    if not takes or (seed < 3 and takes[0][0] > 40):
                        again.append(j); continue
                    with wave.open(j["out"] + ".part", "wb") as w:
                        w.setnchannels(1); w.setsampwidth(2); w.setframerate(24000)
                        w.writeframes((takes[0][2] * 32767).astype("<i2").tobytes())
                    os.replace(j["out"] + ".part", j["out"])
                    print(os.path.basename(j["out"]), file=say, flush=True)
                now = again
                if not now: break
            if now: sys.exit(1)
            mx.clear_cache()
        """#
}
