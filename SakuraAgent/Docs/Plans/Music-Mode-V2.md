# Music Mode and Runtime Choice (Version 2.0)

**Status:** Planned, nothing built. Ships as version 2.0 (`MARKETING_VERSION` 1.0 → 2.0, see Phase 13). All product decisions below are made; the technical facts marked "spike" are verified in Phase 0 before building on them.

## Checklist
- [x] Phase 0: Spike (the checks that block building are done, 2026-12-19; real-world checks moved to "Later" below)
  - [x] **App sandbox is off** (`ENABLE_APP_SANDBOX = NO`), so no sandbox limits on the microphone, network, child processes or downloaded runtimes; the microphone usage string already exists (voice input) and should be reworded to mention music
  - [x] (Superseded by the Audiveris finding below) Homebrew `openjdk@25` and Adoptium Temurin 25 exist; no longer needed
  - [x] Audiveris 5.11.0 (2026-07-11) is **AGPL-3.0**, published as macOS `.dmg` installers (arm64 about 85 MB, x86_64 about 87 MB), **not** as Maven jars; Maven Central query timed out (inconclusive, not needed if the installer is used)
  - [x] python-build-standalone exists (latest release tag 20261215)
  - [x] **Audiveris installer bundles its own Java** (checked 2026-12-19 after you installed it): `Audiveris.app` is 162 MB with OpenJDK 25.0.3 LTS (Azul Zulu) in `Contents/runtime` and Tesseract OCR. Headless mode works: `-batch -export -output <folder> <file>` writes MusicXML. So scanning needs no separate Java and Phase 8/9 Java work is dropped
- [x] Phase 1: Music model, MusicXML/MIDI import, sample scores (including Für Elise)
  - [x] Model: `MusicPitch`, `MusicScore` (clef, note, measure, part), `PlaybackOrder` (repeats and first/second endings)
  - [x] `MusicXMLParser` for uncompressed `score-partwise` files (parts, staves, voices, chords, backup/forward, ties, grace notes, clefs, key and time, tempo, repeats, endings)
  - [x] Unit tests (`MusicPitchTests`, `PlaybackOrderTests`, `MusicXMLParserTests`): 32 passing in Xcode (more below)
  - [x] `.mxl` import (`MXLArchiveReader`: system `unzip`, container manifest, safe paths, size cap), Standard MIDI import (`MIDIFileParser`, `MIDIScoreBuilder`: quantizing, hand split at middle C, chords, voices, ties, rests), `ScoreImporter` (one entry for `.musicxml/.xml/.mxl/.mid/.midi`)
  - [x] D.C./D.S./coda/fine in `PlaybackOrder` (`MusicNavigationMarks`, read from `<sound>`); 59 Phase 1 tests passing, build clean with no warnings
  - [x] Tuplets (`MusicTupletRatio`) and slurs in the model and MusicXML parser; MIDI import writes triplets as plain durations (no tuplet marks) for now
  - [x] Bundled sample: Für Elise (`Resources/Music/Samples/Fur-Elise-WoO59.mid`, Mutopia, public domain, LilyPond-generated so timing is exact; source in `SOURCES.md` and `THIRD_PARTY_LICENSES.md`); `BundledSampleScores` loader; imports as a two-staff 3/8 piece and opens with the E-D♯ motif. A MusicXML copy and a simpler piece such as "Ode to Joy" can be added later; MIDI has no tuplet or ornament marks
  - [x] Phase 1 complete: 101 Music tests passing (Phases 1 and 4), build clean with no warnings
  - [x] Phase 1 gap fixes (2026-12-20): B♭ clarinet transposition read from `<transpose>` (`MusicPart.transposeSemitones`, sounding pitch for playback); time symbols (C, cut), key mode, multi-measure rests, measure-repeat signs, cue notes (smaller, silent), x noteheads, two-note tremolo and trill wavy lines read; `ScorePlaybackBuilder` gives marks a playing meaning (dynamics and hairpins to loudness, accents, staccato, trills/mordents/turns spelled out in the key, grace notes, rolled arpeggios, fermata holds, ties, tempo, repeats and jumps, cue notes silent); two MusicXML samples (Ode to Joy for piano and for B♭ clarinet, `Ode-to-Joy-*.musicxml`); 30 more tests
  - [x] Existing libraries checked (2026-12-20): none is a drop-in. Swift: IvorMXL (MIT, MusicXML 4.0 typed parse/validate/write, syntax only, brand new, macOS 15 and Swift 6.3), ScoreKit (MIT, narrower than ours: no dynamics/slurs/articulations/pedal), dn-m/MusicXML (work in progress). Python: music21 (BSD, very complete, but needs Python and is heavy; Music is meant to need none). Decision: keep our own parser and model. Reconsider IvorMXL for the Phase 12 MusicXML *writer* or as a validator once it matures; music21 can be used offline to cross-check files
- [x] Phase 2: Sheet music renderer (read-only, then interactive): working, with Für Elise rendering correctly (ghost notes and drag/drop come with Phases 6 and 7; the visible-only drawing and 3+ voice rests are optional polish)
  - [x] Bravura font bundled (SIL OFL, license file beside it); glyphs drawn from the font's vector outlines (`MusicFontGlyphs`, `SMuFL`)
  - [x] `StaffGeometry` (treble/bass/alto/tenor, ledger lines, key signatures, stem rule) and `ScoreLayoutEngine` (system breaking, spacing, grand staff and braces, accidentals with measure memory, chord seconds, stems, beams with secondary beams, flags, rests incl. whole-measure, dots, ties and slurs incl. across systems, grace notes, voices, repeats, endings, measure numbers, mid-piece key/meter/clef changes); pickup (anacrusis) measures
  - [x] `ScoreCanvasView`/`ScoreSheetView` (SwiftUI `Canvas`): per-note colors with check/cross markers, tap hit-testing, playback cursor, VoiceOver description per note (English and Japanese); layout computed off the main thread; Xcode preview of Für Elise
  - [x] 55 layout/geometry tests plus pickup tests, build clean
  - [x] Markings: trill, mordent, inverted mordent, turn and fermata; dynamics (p to ffff, fp, sfz and more); pedal; crescendo/diminuendo hairpins (also across line breaks); 8va/8vb/15ma brackets (notes redrawn an octave off, as printed); tuplet numbers and brackets (number only when beamed). Read from MusicXML; 10 more tests
  - [x] Piano and clarinet notation coverage: articulations (staccato, staccatissimo, accent, tenuto, marcato), breath marks and caesuras (clarinet), arpeggio (rolled chords), single-note tremolo, finger numbers, grace-note slashes, glissando lines, tempo/metronome marks, expression words (dolce, rit.), rehearsal marks, segno/coda signs, double barlines; 17 tests in `ScoreMarkingsTests`
  - [x] Phase 2 finish (2026-12-20): pedal lines (Ped. line, change notches, star), two-note tremolo slashes, merged multi-measure rests (thick bar with count); all tests pass, no warnings or errors
  - [ ] Deferred polish (add as real scores show a need): cross-staff beaming, visible-only drawing, 3+ voice rest placement, glissando and trill lines across line breaks, cursor positions inside merged multi-rests
  - [ ] Not yet: drawing only visible systems (Für Elise draws fast enough as is), voice-aware rest placement beyond two voices, ghost notes (Phase 6), drag and drop (Phase 7)
- [x] Phase 3: **Find sheet music** (web search tool, classical/public-domain downloads, link-only for pop/paywalled). **Primary way to get scores: needs no Java or Python.** Build this before Phase 9
  - [x] Done (2026-12-20): `Music/Find/`: `SheetMusicCatalog` (Mutopia downloadable from `/ftp/` as .mid/.pdf, URL pattern and public-domain label confirmed; OpenScore and IMSLP link-only because OpenScore's repo holds MuseScore .mscx, its MusicXML needs a musescore.com login, and IMSLP downloads need a click-through), commercial-store deny list, `SheetMusicResultClassifier` (Open vs Link only), `SheetMusicResultRanker`, `SheetMusicQueryBuilder` (instrument, Beginner/Intermediate/Advanced default, `site:` queries, Mutopia search page), `SheetMusicDownloadPolicy` + `SheetMusicDownloader` (https, trusted host, redirects checked, content type, 25 MB cap, safe name, never overwrites), `SheetMusicFinder` (offline detection), `find_sheet_music` chat tool wired next to web search; 30 tests; no warnings or errors
  - [ ] Moves to Phase 11 (needs the Music window): the "Find sheet music" box with Open / Link only buttons, the confirmation dialog showing host and size (a size is read from the response headers before saving), and handing the saved file to the importer or scanner
  - [ ] Direct sources first: OpenScore (CC0 MusicXML), Mutopia (public domain; MIDI/LilyPond), IMSLP (some MusicXML); search is the fallback
- [x] Phase 4: Swift audio analysis engine (Accelerate FFT, instrument profiles for B♭ clarinet and piano)
  - [x] `PitchMath` (frequency/MIDI/cents, A4 reference, calibration offset), `InstrumentTransposition` (B♭ clarinet written vs sounding)
  - [x] `PitchTracker` (YIN with `vDSP`, octave-error resistant, silence and noise rejection); 23 tests passing, ±5 cents from C2 to C7
  - [x] Done (2026-12-26): `InstrumentProfile` (piano, B♭ clarinet, generic: range, transposition, tolerances, onset style), `SpectrumAnalyzer` (vDSP real FFT, Hann, noise floor, odd/even ratio), `ExpectedNoteDetector` (expected notes with partial evidence, octave-shadow check, wrong-note finder, calibration offset), `SpectralFluxOnsetDetector` (log flux, noise gate, nearby-bin maximum, hysteresis) and `PitchChangeOnsetDetector` (clarinet: pitch change held 3 frames, re-tongue after a real dip), `TempoEstimator` (from the gaps between onsets, tolerant of a missed note; used instead of envelope autocorrelation), `AudioAnalyzer` (sliding window and hop, per-frame pitch, spectrum, onsets; 2048-sample pitch window for single-line instruments), `MicrophoneCapture` behind `AudioSampleSource` (permission, `AVAudioEngine` tap; needs no entitlement because the app is not sandboxed and not hardened; usage text still says voice input, reworded in Phase 11); 20 tests on generated sound; no warnings or errors
  - [ ] Still needs real hardware (in "Later"): latency and accuracy with her clarinet and piano, noise-gate and flux thresholds tuned on real recordings
- [x] Phase 5: Instrument selector (Auto default), **Tuner mode** (a regular tuner; tune prompt at first use per session), the shared **Pitch Meter**, and a **Training** button inside the Tuner
  - [x] `PitchMeterModel` and `PitchMeterView` (EQ-style bar, note name, works with or without a score); the regular tuner stays simple, and its **Training** button opens the teaching view (`TeachTheNoteCoordinator`)
  - [x] `PitchVerifier` and `AnalysisTuning` (FFT tuning: longer windows for the tuner and low piano notes, parabolic peak refinement, harmonic-product octave check); `MusicListeningSession` wires the microphone to the meter, tuner and Auto detector
  - [x] `TunerView` with the Training button, `TeachTheNoteView`, reference tone, A4 control, clarinet tuning targets, calibration; Japanese strings added
  - Notes: fingering text is deferred (only the clarinet register is shown); hosting the tuner and Pitch Meter in the Music window waits for Phase 11; an optional Core ML pitch engine (SwiftF0 / Basic Pitch) stays a later option behind the analyzer, to evaluate on real recordings
- [x] Phase 6: **Play Along** (blue hit, red miss/late, ghost notes, chords with partial credit)
  - [x] `PlayAlongScorer`, `PlayAlongSummary`, `PlayAlongPlan` (tempo scale, staff choice, loop, count-in), `WaitForMeCursor`, `HeardNoteCollector` (pure, tested)
  - [x] `PlayAlongSession` (clock from the audio, live judgements, wait for me), ghost notes in `ScoreCanvasView`, `PlayAlongView` (Listen, tempo, hands, loop, wait for me, end summary, Pitch Meter on the right)
  - [x] Audible count-in click (`CountInClickPlayer`) and the moving cursor line
  - [ ] Later: the Music window that hosts the view (Phase 11), and tuning the timing latency on real playing (`HeardNoteCollector.latencySeconds`, in the Later list)
  - [ ] Small **Pitch Meter window** on the right side of Play Along: the note being heard and an EQ-style bar for how far above or below the expected note she is
- [x] Phase 7: **Learn to Write** (hints, drag and drop, playback, no auto-writing)
  - [x] `ScoreEditor` (blank single or grand staff, placement that keeps measures full, chords, accidentals, undo/redo, snapping), `ScoreLayout.placementTarget`, drag from the palette or pick and tap, the note name shown while pointing
  - [x] `WriteHintModel` (three hint levels, clef nudge), `WriteChecker` (played versus written), `LearnToWriteSession`, `LearnToWriteView`
  - [x] `ScorePlayer` (built-in instrument sounds), `MusicXMLWriter` and `WrittenScoreStore` (save, open, never overwrite unless asked)
  - [ ] Later: a parent-set default hint level (Phase 11 settings), a score-correction mode that reuses the editor for scans (Phase 9), the Music window that hosts the view (Phase 11), trying the sound and the drag with real hands
- [x] Phase 8: **Runtime source choice** for Node and Python (system/Homebrew, own copy, or chosen location; chosen once and kept)
  - [x] Stage 1 (2026-12-27): `Features/Runtimes/` with `RuntimeKind`, `RuntimeSource` (system, own copy, chosen location), `RuntimeVersion`, `RuntimeSourceChoiceStore`, `RuntimeOwnCopyPaths`, `RuntimeLocator` (reads the saved choice, never falls back to another copy, records a working install as System without asking), `RuntimeLocationValidator`; `defaultLocateNode` and both Python lookups now go through the locator with their old search order as the default; 12 tests, all 1644 existing tests still pass
  - [x] Stage 2 (2026-12-27): `RuntimeReleaseResolver` (Node: newest LTS from nodejs.org's `index.json`, checksum from `SHASUMS256.txt`; Python: python-build-standalone `install_only` build of the 3.12 line from the latest GitHub release, checksum from `SHA256SUMS`), `RuntimeDownloadPolicy` (https on the publishers' hosts only), `OwnRuntimeInstaller` (disk space, SHA-256, every archive entry checked before unpacking, runs `--version` before switching, keeps the old copy on any failure, remove), `RuntimeUpdateChecker` (same major/minor line only, and no network request unless the own copy is the chosen, installed source); 19 tests with fake network and archive tools
  - [x] Stage 3 (2026-12-27): `RuntimeSettingsModel` (status rows, choose system / own copy / checked location, update, remove, Python change asks first and then resets the SymPy and SearXNG venvs), `RuntimeSourcePickerView` (also opened from the Node and Python help views), Settings > Runtimes (`RuntimesSettingsSectionView`: change source, reinstall/update, repair, remove, show in Finder), Japanese strings; Python's minimum is 3.10 (SearXNG); 9 more tests, 1672 passing, no warnings
  - [x] Real download checked (2026-12-27): the live resolver and installer fetched Node 26.15.1 and Python 3.12.16 from the official hosts, matched the checksums, unpacked, ran `--version` and recorded the versions (temporary test, removed)
  - [ ] Later: the picker and Settings > Runtimes on a first run, on a Mac without Homebrew
- [x] Phase 9: **Scan sheet music** (**optional, built after Phase 3**; for photos/scans of her own books). Audiveris engine (best accuracy; downloaded at first use with its own Java, license warning, update checks only when installed) plus optionally a lighter Python engine (oemer or homr, labeled less accurate; license and quality checked first)
  - [x] Done (2026-12-27): `Music/Scan/`: `MusicReaderComponent`, `LicenseWarningPolicy` and `MusicReaderLicenseAcceptanceStore` (warning only for non-permissive licenses, returns when a license changes), `MusicReaderPaths`/`MusicReaderInstallState` (read from disk, no network), `MusicReaderReleaseResolver` (official release, SHA-256 from the published digest), `MusicReaderInstaller` (https on the Audiveris repository only, checksum, app taken out of the `.dmg` without a manual mount, run once before switching, old copy kept on failure), `MusicReaderUpdateChecker` (no request unless installed), `AudiverisBridge` (separate child process, `-batch -export`, time limit, imports the MusicXML/MXL), `ScoreRecognitionValidator` (measure length, instrument range, missing clef), `ScanInputPreparer` (other picture types to PNG), `ScanSheetMusicModel` and `ScanSheetMusicView` (license sheet, progress, review beside the picture, "N measures need a look", Correct and use, save with a copy of the picture); 35 tests, Japanese strings
  - [x] Checked for real (2026-12-27): the Audiveris 5.11.0 arm64 `.dmg` downloads, matches the published SHA-256, its license prompt is answered and `Audiveris.app` copies out with `ditto`; its launcher prints the batch options
  - [ ] Not built (optional, per the plan): the Swift fallback for clean single-staff pages, the lighter Python engine (oemer/homr), Vision page-straightening, and the correction view's jump-to-measure highlighting (the list shows the first measure to check)
  - [ ] Later: run the real reader on a real photo or PDF of piano music and judge accuracy
- [x] Phase 10: **Transcribe Only** (settings option; instrument, clef split, rhythm)
  - [x] `Music/Transcribe/`: `AudioFileSamples` (any format macOS decodes, mono, 15-minute cap), `PolyphonicPitchDetector` (harmonic scoring with removal of each found note's harmonics, local-peak check), `TranscriptionNoteBuilder` (bridges dropouts, splits re-struck notes, window edge correction), `KeyEstimator` (Krumhansl-Schmuckler) and `MeterEstimator` (4/4 default, 3/4 and a pickup only with clear evidence), `TranscriptionPipeline` (auto instrument from overlap, range and odd harmonics; clarinet written a major second above, `transposeSemitones = -2`; builds through `MIDIScoreBuilder`), `TranscribeModel` and `TranscribeView` (record or file, off unless `MusicSettings.allowsAutomaticTranscription`)
  - [x] Tests with generated audio: `TranscriptionTests` (17) and `TranscribeModelTests` (6)
  - [ ] Not built: the optional LLM tie-breaking and explanation (the deterministic path is the whole feature), `SoundAnalysis` instrument families, a Settings toggle (comes with Phase 11)
  - [ ] Known limits: a note exactly an octave above another sounding note is not reported separately; the lowest piano notes are too close to tell apart; 6/8 and other compound meters are not guessed
  - [ ] Later: judge accuracy on a real piano and clarinet recording
- [x] Phase 11: Settings, Music window and toolbar entry, microphone permission, Japanese strings, docs
  - [x] `Music/Window/` (`MusicWindowModel`, `MusicWindowView`): `Window("Music", id: AppWindowID.music)` with Play Along, Learn to Write, Transcribe (only when allowed), Tune, Find, Scan; Open menu (file, samples); one-time "tune first?" suggestion; a downloaded PDF or picture goes straight to Scan; toolbar Music button in `MainChatWindowView` (`#if !NO_MUSIC`)
  - [x] `Music/Find/` `FindSheetMusicModel` and `FindSheetMusicView` ("Find sheet music" box: Open or Link only per result; the confirmation dialog shows host and size from a HEAD request, `SheetMusicSizeProbe`; nothing downloads before Yes)
  - [x] Settings > Music (`MusicSettings`, `MusicSettingsSectionView`): transcription option (off), starting tempo, count-in, wait for me, hints, tune suggestion, default instrument; Play Along and Learn to Write start from them
  - [x] Microphone: no audio-input entitlement (App Sandbox is off); `NSMicrophoneUsageDescription` text and Japanese updated in both configurations; `Docs/Decisions/Sandbox-And-Entitlements.md` updated
  - [x] Japanese strings; Music sections in `Docs/User-Guide.md` and `Docs/Manual-QA-Script.md`; 16 tests in `MusicWindowTests`
  - [ ] Later: check the Music window by eye (layout of the tabs and the Find list) and the microphone prompt on a clean first run
- [x] Phase 12: **Compose (final use case): a gallery of notes and notations for the chosen instrument, dragged and dropped into the score to write her own music**
  - [x] `Music/Compose/`: `ComposeEdits` (pure edits on a copy of the score, kept by `ScoreEditor.edit` only when they succeed: spans with snapping, clamping and no overlap, time and key signatures, clef change, repeats, endings, barlines, tempo, dynamics, words, articulations, ornaments, ties, slurs, glissando, fingering, arpeggio, tremolo), `ComposeGallery` (items and `NotationOptionSet` data per instrument, `validChoices`, apply and remove), `ComposeRangeChecker`, `ComposeSession`, `ComposeView` (gallery with music-font pictures, drop and tap placement, Marks menu, right-click option choice, span length buttons, range banner, Save and Export), `MIDIFileWriter`; a Compose tab in the Music window
  - [x] `MusicXMLWriter` now writes what Compose makes: directions in time order (with backup and forward for a mark inside a note), repeats, endings, barlines, key mode, cut and common time, slurs, ties, ornaments, articulations, fingering, arpeggio, tremolo, glissando, later tempo marks; round trip tested
  - [x] Tests: `ComposeTests` (28) and `ComposeSessionTests` (14): snapping and clamping, option menus offering only valid choices, attach and detach, undo, instrument-specific gallery, range flags, MusicXML and MIDI round trips
  - [ ] Not built: tuplets (the editor's four divisions a quarter cannot hold a triplet; needs a finer grid), grace notes, two voices per staff, 32nd notes, dragging a span's end handle (the − and + buttons move it a beat at a time, reachable by keyboard and VoiceOver), right-click directly on a placed note (the Marks menu on the selected note and right-click on gallery items do the same job), a custom time signature beyond the listed ones, fermata pauses in MIDI export
  - [ ] Later: try Compose by eye with a real piece, including drag and drop feel
- [ ] Phase 13: Tests, build and warnings check, manual QA, version bump to 2.0, package
- [x] Build options: `BuildFeatures/vN.features` inventory, `Scripts/build-features.sh`, `build.sh --version N`, `NO_<FLAG>` guards; documented in README.md and AGENTS.md
- [x] `THIRD_PARTY_LICENSES.md` updated (runtime-downloaded components, Node/Python runtimes, bundled Java note, fonts and scores)

### Later (real-world checks, not blocking the build)
Do these once the pieces exist to try them on:
- [ ] Run Audiveris on a real photo/PDF of piano music (for example a Für Elise page) and judge accuracy; decide whether a lighter engine is worth adding (do this after Phase 9's bridge exists)
- [ ] Unpack the Audiveris `.dmg` without mounting it (license-agreement step) and confirm the extraction works (during Phase 9)
- [ ] Real-instrument check: microphone capture, pitch accuracy and latency with her clarinet and piano (after microphone capture and the Tuner, Phases 4-5)

## Summary
Add a music-learning area for a young, advanced student (piano and B♭ clarinet, pieces like Für Elise). It lives in its own **Music window**, opened from the main toolbar.

1. **Get a piece on screen:** open a file (MusicXML, MIDI), **search** for available sheet music with the existing web search, or **scan** a printed page or photo.
2. **Play Along:** she plays; each note turns blue (right) or red (wrong, missing or late), with a ghost note where she actually played. Chords score per note.
3. **Learn to Write:** a blank staff that listens and hints, but she places every note by drag and drop and can play it back. It never writes the piece for her.
4. **Transcribe Only:** a settings option for full automatic transcription (instrument, notes, treble/bass, rhythm).
5. **Tuner:** tune before playing, recommended once at first use per session.

Audio analysis is **native Swift** (Accelerate `vDSP` FFT, AVFoundation). It is faster than a Python bridge and runs in real time. Python is not needed for Music.

A supporting change: **Node and Python can each come from the system (Homebrew) or from SakuraAgent's own copy, or from a location the user points to**, chosen once and kept. The scan reader (Audiveris) brings its own Java, so no Java setup is needed.

## Objective
- Advanced piano and clarinet repertoire is the target, not just beginner pieces.
- A piece gets on screen three ways (file, search, scan), then she practices it, learns to write music, or transcribes a recording.
- Learning first: the app teaches note reading and never hides the thinking.
- Everything runs locally. Network use is limited to the user-initiated sheet music search/download and the runtime/reader downloads, all through the existing safety layers.
- Nothing from the reader stack (Audiveris and its bundled Java) is in the repository or the app download.

## Decisions made
| Topic | Decision |
| --- | --- |
| Entry point | Own Music window opened from the toolbar; not a chat mode |
| Audio analysis | Swift (Accelerate), not Python |
| Instruments | Selector with **Auto** default; tuned for **piano** and **B♭ clarinet** |
| Late notes | Red (early notes outside the window also red, with an "early" marker; easy to relax) |
| Chords | Supported in Play Along; **partial credit** per note |
| Tuning | Tuner mode; recommended at first use per app session (not persisted) |
| Songs | Classical/public domain downloads; **pop and paywalled are link-only** |
| Scanning | Advanced reader: **Audiveris**, with Swift pre/post-processing and a small Swift fallback |
| Java | Not needed: Audiveris ships its own bundled Java 25 (confirmed in Phase 0) |
| Runtimes | Node and Python: system/Homebrew, own copy, or chosen location; chosen at first download, kept after |
| License warning | Shown only for non-permissive licenses (not MIT/Apache/BSD/ISC), with an accept checkbox |
| Update checks | Only for runtimes/readers actually installed, in the way the user chose |
| Repo license | Apache 2.0 (existing); Audiveris (AGPL-3.0) stays separate, downloaded at runtime |

## Design principles
- **Learning first.** Learn to Write shows evidence (a heard pitch, a note-name hint) and asks her to confirm. Only the Transcribe Only setting auto-writes; it is clearly labeled and off by default.
- **Deterministic before LLM.** Pitch, onset, tempo, clef and rhythm come from DSP and rules. The LLM only explains results or breaks near-ties, always with a deterministic fallback.
- **Local only.** Audio never leaves the Mac. No cloud connectors for music analysis.
- **Honest about uncertainty.** Detected notes carry a confidence; low-confidence notes are shown as uncertain.
- **Never switch silently.** A chosen runtime source is kept; if it breaks, the app says so and offers repair, switch, or locate.

## Architecture
```
Microphone ──AVAudioEngine tap──▶ ring buffer ──▶ AudioAnalyzer (vDSP FFT, off main actor)
                                                        │ AsyncStream<DetectedNoteEvent>
 Score (MusicXML/MIDI/scan) ──▶ MusicScore ──▶ Renderer ◀── Coordinators (Play Along / Learn to Write / Transcribe / Tuner)
```

New code lives in `Contents/Features/Music/` (and `Contents/Features/Runtimes/` for Phase 8):

| Area | Types (proposed) |
| --- | --- |
| Model | `MusicScore`, `MusicPart`, `Staff`, `Clef`, `MusicNote`, `KeySignature`, `TimeSignature`, `PlaybackOrder` |
| Import | `MusicXMLParser` (XMLParser delegate, like `Kanjidic2ParserDelegate`), `MIDIImporter` (AudioToolbox), `ScoreImportCoordinator` |
| Search | `SheetMusicSearchToolSource` (a `SessionToolSource`, like `CategorizedWebSearchToolSource`), `SheetMusicQueryBuilder`, `SheetMusicSourceCatalog`, `SheetMusicResultRanker`, `SheetMusicDownloader`, `SheetMusicSearchView` |
| Rendering | `StaffView`, `ScoreLayoutEngine`, Bravura SMuFL font (SIL OFL) |
| Audio | `MicrophoneCapture`, `AudioFileReader`, `SpectrumAnalyzer`, `PitchTracker`, `OnsetDetector`, `TempoEstimator`, `ChromaExtractor`, `SpectralFeatures`, `InstrumentProfile`, `InstrumentDetector` |
| Tuner | `TunerCoordinator`, `TunerView`, `ReferenceToneGenerator`, `TuningCalibrationStore` (session only), `TunePromptPolicy`, `TeachTheNoteCoordinator` |
| Pitch Meter | `PitchMeterModel` (cents from expected or nearest note, smoothing, states), `PitchMeterView` (EQ-style bar), `PitchMeterPanel` (small window) |
| Scoring/Learning | `PlayAlongScorer`, `NoteJudgement`, `LearnToWriteCoordinator`, `NoteHintPolicy`, `NotePalette`, `ScorePlayer` (`AVAudioEngine` + `AVAudioUnitSampler`) |
| Scanning | `ScoreScanCoordinator`, `ScorePagePreprocessor`, `PDFScorePageRenderer`, `ScoreScanTextReader`, `AudiverisBridge`, `MusicReaderInstallState`, `ScoreRecognitionValidator`, `StaffLineDetector`/`NoteheadRecognizer` (small fallback), `ScanCorrectionView` |
| Runtimes | `RuntimeSource`, `RuntimeSourceChoiceStore`, `RuntimeLocator`, `RuntimeSourcePickerView`, `LicenseWarningPolicy`, `MusicReaderDownloadWarningView`, `MusicReaderLicenseAcceptanceStore`, `RuntimesSettingsView` |
| Transcribe | `TranscriptionPipeline`, `ClefSplitter`, `QuantizedScoreBuilder`, `KeyEstimator`, `MusicXMLWriter` |
| Settings | `MusicSettingsStore` (like `EnsembleSettingsStore`), Music and Runtimes sections |

Conventions: `@Observable` coordinators, `nonisolated` pure logic with protocols for test fakes, async/await (no Combine), Testing framework, `appString("…")` for all UI text with Japanese in `Localizable.xcstrings`, descriptive names, inline documentation, deprecated APIs never used, and a new `Window("Music", id: "music")` scene beside `equation-pad` and `homework-scan`. DSP types are pure functions over `[Float]` so they unit test with generated tones.

## Phases

### Phase 0: Spike
Small throwaway checks before building:
- Microphone and `AVAudioEngine` tap work in the sandbox (existing speech input already uses `AVAudioEngine`); FFT pitch tracking reaches the latency target on real piano and clarinet.
- Audiveris (done 2026-12-19): official `.dmg` includes its own Java 25 runtime; batch CLI confirmed. Accuracy on a real piano page is checked later (see "Later" in the checklist); the license of its bundled dependencies is confirmed when Phase 9 is built.
- Python standalone build source for the own-copy option; sandbox allows running a downloaded interpreter (Embedded-Ollama is the precedent).
- Outgoing-network entitlement is already granted for the existing web features.

### Phase 1: Music model and import
- One Swift model (`MusicScore`) is read by rendering, scoring, playback and export.
- **Advanced notation in the model** (needed for Für Elise): multiple voices per staff, grand staff, chords, ties and slurs, tuplets, grace notes and ornaments (trill, mordent), accidentals, key and time-signature changes (3/8, 6/8), repeats and first/second endings, D.C./D.S./coda, 8va/8vb, dynamics, pedal, tempo markings. `PlaybackOrder` unfolds repeats and jumps and is shared by Play Along and `ScorePlayer`.
- **MusicXML** (`.musicxml`, `.xml`, `.mxl`) is the primary format; **MIDI** (`.mid`) via AudioToolbox with staves assigned by `ClefSplitter`. Scans and search results end in the same model.
- Bundle public-domain samples as MusicXML: **Für Elise** (also the renderer/importer acceptance test) and a simpler piece such as "Ode to Joy". Record each file's source for `THIRD_PARTY_LICENSES.md`.

### Phase 2: Sheet music rendering
- SwiftUI `Canvas` with Bravura glyphs: staff lines, clefs, signatures, noteheads, stems, beams, flags, rests, ledger lines, accidentals, bar lines.
- **Advanced notation:** grand staff with brace and aligned measures, multiple voices with correct stems and rest placement, cross-beat beams, ties and slurs, offset noteheads in seconds, ornaments, repeats and endings, 8va brackets, dynamics, pedal, mid-piece key/meter changes. Layout is cached per measure and only visible measures are drawn.
- Interactive: per-note color (Play Along) and drag and drop (Learn to Write), so a custom renderer is used; hit-testing uses the layout rectangles. A cursor follows the current beat.
- Accessibility: VoiceOver label per note ("C4, quarter note, measure 3"); color is never the only cue (red adds ✕, blue adds ✓). Verovio for display-only is the fallback if custom rendering proves too costly.

### Phase 3: Find sheet music (search tool)
This is the **main route to a score** for classical pieces such as Für Elise: public-domain sources already provide clean, hand-corrected MusicXML, so there are no recognition errors and no Java or Python needed. Scanning (Phase 9) is only for her own printed copies.
- **Direct source browsing first:** `SheetMusicSourceCatalog` lists OpenScore (CC0 MusicXML), Mutopia Project (public domain; MIDI and LilyPond, PDF) and IMSLP (some MusicXML, mostly PDF). Each source's real download URL pattern and license is confirmed when built; a source that can't be reached falls back to web search below.
Reuses the web search stack (`WebSearchCoordinator`, `RawWebSearchClient`, SearXNG, `WebSearchQueryPolicy`).
- **Entry points:** a "Find sheet music" box in the Music window, and a chat tool/trigger ("find sheet music for Für Elise for piano") following the `DeterministicToolSource` / `CategorizedWebSearchToolSource` pattern and `ChatTrigger`.
- **Queries:** `SheetMusicQueryBuilder` adds instrument, a difficulty selector (Beginner / Intermediate / **Advanced default**), a format hint (`musicxml`, `mxl`, `midi`, `pdf`), and prefers `site:` searches over a bundled, editable `SheetMusicSourceCatalog` (for example IMSLP, Mutopia Project, OpenScore, Choral Public Domain Library, Wikimedia Commons). `SheetMusicResultRanker` favors public-domain classical results.
- **Results list:** title, composer, source, instrument, format and a badge. Each result is one of:
  - **Open** (host on the open allowlist and a direct `.musicxml`/`.mxl`/`.mid`/`.pdf`/image link) → "Download and open" after a confirmation showing host and size; MusicXML/MIDI go to import, PDF/image go to scanning.
  - **Link only** (**pop/copyrighted, paywalled or login-required sites, any host not on the open list**) → "Open page" in the browser with "This looks copyrighted or paywalled, so it opens in your browser." Never downloaded or scraped; she can save her own legal copy and import or scan it. Unknown hosts default to Link only; a deny list keeps known commercial stores from ever showing as free.
- **Safety:** results are untrusted text (`SearchResultSanitizer`); every page open goes through `AllowedWebPageOpener.openIfSafe` (https, allowlist, Safe Browsing); downloads are https only, allowlisted, size-capped (about 25 MB), type checked by content, saved to the app's Music folder, never executed; the existing age range / `BrowsingLevel` applies.
- **Offline:** if SearXNG isn't running, show the existing "web search unavailable" state and offer file open and scan. The UI notes that "free to use" is the source's claim and is not verified.

### Phase 4: Swift audio analysis engine
- **Capture:** `AVAudioEngine` input tap to mono `Float` (44.1 or 22.05 kHz) into a ring buffer; analysis runs on a dedicated actor, off the main actor.
- **FFT:** `vDSP` real FFT, Hann window, 4096-sample frames, small hop (about 512; about 256 for fast passages), parabolic peak interpolation.
- **Monophonic pitch:** YIN/autocorrelation (`vDSP_conv`) confirmed by the FFT peak and a harmonic-product-spectrum check against octave errors → MIDI note, cents, confidence.
- **Polyphonic pitch (piano chords):** Play Along passes the *expected* pitches and checks each one's harmonic energy directly (far more reliable than blind detection) while still reporting unexpected extra notes for ghost notes. Blind detection (Transcribe) uses peak picking with harmonic suppression plus a chromagram.
- **Onsets and tempo:** spectral-flux onsets with adaptive threshold; re-attack detection for repeated same-pitch notes; minimum inter-onset gap about 40–50 ms; tempo from onset-envelope autocorrelation. Trills and ornaments are scored as a group (pitches occurred in order) rather than note by note.
- **Latency target:** under about 100 ms from sound to colored note.
- **Instrument profiles (`InstrumentProfile`):** tuning is data, not scattered conditionals; Generic covers other instruments.

  | | Piano | B♭ clarinet |
  | --- | --- | --- |
  | Texture | Polyphonic, two hands | Monophonic |
  | Range | A0–C8 | Written E3–C7; sounds D3–B♭6 |
  | Transposition | None | **Sounds a major 2nd below written:** detected pitch is shifted up 2 semitones to compare with the written score and back for playback |
  | Spectrum | Full harmonic series, slight low-string inharmonicity | Strong odd, weak even harmonics (esp. low register) |
  | Envelope | Sharp attack, decay, pedal tails | Soft attack, sustain, breath noise, vibrato |
  | Pitch method | Polyphonic with harmonic suppression; ignore pedal ring-out for note-off | YIN + FFT; 12th/octave checks (overblown 12th must not read as fundamental) |
  | Tolerances | Tighter timing | Wider pitch, looser timing |
  | Onsets | Spectral flux | Energy plus pitch-change (legato has no transient) |

### Phase 5: Instrument selector and Tuner
**Instrument selector and auto-detect**
- Picker in the Music window toolbar and a default in Settings > Music: **Auto (default)**, Piano, Clarinet (B♭), Other. A manual choice always overrides.
- `InstrumentDetector` listens for about 2 seconds, then re-checks with hysteresis. It scores: polyphony (piano) vs a single sustained line (clarinet), odd/even harmonic ratio, attack/decay envelope, and range (notes outside clarinet range rule it out). Below a confidence threshold it uses Generic and says so.
- The toolbar shows "Auto: Piano/Clarinet" with a confidence cue and one click to switch to manual; the detected instrument is shown before the first graded run, since grading with the wrong profile is the main risk. Tuned on real recordings of both instruments.

**Pitch Meter (shared by Play Along, Tuner and Teach the note training)**
- A small window (a compact panel docked to the right side of the Music window, detachable and resizable, remembers its place) that shows the note being heard and a vertical **EQ-style bar** with **0 at the center, dead on the note**. Segments light upward (sharp, +) and downward (flat, -) from the center, the way an equalizer fills, with a gradient from green (near 0) through yellow and orange to red as she drifts away. The same `PitchTracker` feeds it, in the lower-latency setting; it updates about 30 times a second.
- **With sheet music (Play Along):** the bar is measured from the **expected note**, not the nearest one. The scale runs to one semitone (100 cents) each way, labelled -1 and +1, so a note that is a quarter tone flat shows half way down. The bar keeps filling past about 50 cents until she is nearer the neighbouring note, then the display switches to "playing C♯ instead of C" (the heard note's name, with the expected note still shown), so a wrong note is told apart from an out-of-tune one. The note name shown follows the instrument: written pitch for B♭ clarinet (sounding pitch in smaller text), concert pitch for piano.
- **Without sheet music (free play, Tuner, or no score open):** the bar is measured from the **nearest note** with a scale of 50 cents each way (±0.5 semitone, the point where the next note becomes nearer), labelled with the note name, so she can see what she is getting while playing a clarinet by ear.
- States: no sound ("Play a note"), too quiet, unsteady (low confidence, bar dims rather than jumping), in tune (green zone about ±5 cents with a check and the word "In tune"). A short hold (about 150 ms) and median smoothing stop the bar flickering at note changes.
- Accessibility: color is never the only cue. The bar also shows arrows and a number of cents ("12 cents sharp"); VoiceOver reads the note and "sharp/flat/in tune" as it settles (not every frame); Reduce Motion replaces the sliding with step changes; colors pass the contrast check in light and dark mode.
- It does not grade. Play Along's blue and red come from `PlayAlongScorer`; the meter is a live aid only, and can be turned off in Settings > Music.

**Tuner mode**
- Note name, cents needle and a green "in tune" zone (about ±5 cents) with ✓ and text; same `PitchTracker` in a high-precision setting (about 8192 samples, median of recent frames).
- A4 = 440 Hz by default, adjustable (about 438–445). A Play button sounds the reference tone (`ReferenceToneGenerator`).
- **Clarinet:** shows sounding and written note; she picks the target (concert B♭ for band or concert A for orchestra); advice such as "sharp: pull the barrel out a little / flat: push it in" and a reminder that pitch rises as the instrument warms.
- **Piano:** can't be tuned, so the tuner measures how far it is from A440 and offers "Use this piano's tuning for grading", storing a cents offset (`TuningCalibrationStore`) so a slightly flat piano doesn't make correct notes look wrong. The same offset works for a clarinet that is consistently a few cents off.
- **Training button (inside the Tuner; the Tuner itself stays a plain tuner):** the Tuner opens as a regular tuner (note name, needle, in-tune zone, reference tone, A4 setting). A **Training** button on it switches to **Teach the note**, and a **Back to tuner** button returns. Teach the note: she picks a note (or takes the next note of the open piece, or a scale or long-tone exercise: chromatic, a major scale, or her piece's key). The app shows it on a staff with its name and fingering (clarinet: written note, the register, and the standard fingering for the chosen key as a text description; piano: the key on a small keyboard), plays the **reference tone** (`ReferenceToneGenerator`), then she plays it while the Pitch Meter (nearest-note scale, or target-note scale) shows how to move. A hold of about one second inside the green zone earns a check and moves to the next note; "Hear it again" and "Skip" are always available, and nothing is graded or saved. Clarinet advice: breathing, voicing and embouchure hints for sharp or flat, "check the register key" when a 12th appears, and a note on warming up. Piano: finds the key by ear (which octave she played); the meter only checks the chosen key, since a piano cannot be tuned by the player. Coordinator: `TeachTheNoteCoordinator` (steps, hold timer, reference tone) with `PitchMeterModel` for the display.
- **Tune prompt:** the first time the microphone starts in the Music window in an app session, a non-blocking banner asks "Tune your instrument first?" (**Tune now** / **Skip**). `TunePromptPolicy` is in-memory only, so it returns each launch, shows once per session, and can be turned off in Settings > Music. Transcribing from an audio file skips it.

### Phase 6: Play Along
1. She opens a score, picks a part or hand, and presses **Listen** (optional count-in click). A cursor moves with the tempo, or a **"wait for me"** mode waits for the next correct note.
2. `PlayAlongScorer` matches detected events inside a timing window:
   - Right pitch, on time → **blue** notehead.
   - Wrong pitch, or nothing in the window → **red** notehead, with a semi-transparent **ghost note** at the pitch she played.
   - **Late → red**, with a "late" marker and a ghost note at the time and pitch she played. Early outside the window is red with an "early" marker. Only blue and red are used.
   - **Chords:** each note is judged on its own (blue or red); extra or wrong notes get red ghost notes. **Partial credit:** 2 of 3 right scores 2 of 3 and the chord shows "2 of 3"; it is a full hit only when all notes are blue and on time. A right-hand / left-hand / both selector supports practicing one staff first. Clarinet stays one note at a time.
3. **Practice tools:** tempo scaling (about 50–100%), hands separate, loop over a measure range, "wait for me", repeats and endings followed through `PlaybackOrder`.
3a. **Pitch Meter window:** the small panel from Phase 5 sits on the right side while she plays, pointing at the **expected note** at the cursor (and the nearest note when the cursor is on a rest or she is not following a score). It never changes the blue/red result.
4. End summary: per-note accuracy, measures to retry, "practice just this measure". Optional LLM coaching message from per-measure stats using `ResponseToneStyle`; the judgement is never LLM-made.
5. A scanned score is not graded until its correction step is confirmed (Phase 9).

### Phase 7: Learn to Write
- Blank single or grand staff; she chooses the clef (a nudge appears if the heard range suggests the other).
- A **live hint strip** shows evidence ("I heard something near E4, a bit flat"), never notes on the staff.
- **Placement is manual:** drag from a palette (whole, half, quarter, eighth, rests, accidentals); it snaps to a line or space and shows the note name while dragging.
- **Check** (on by default): compares what she wrote with the last take ("you played E but wrote F"); never auto-corrects.
- **Hint levels** fade help as she improves: show the heard pitch name → show only the line/space region → no hint, check only. A parent sets the default.
- **Play** uses `ScorePlayer` so she hears her own piece; save/load and MusicXML export. There is no "fill the staff from the recording" action here; that lives only in Transcribe Only.
- The same editor is the correction UI for scans (Phase 9).

### Phase 8: Runtime source choice (Node, Python)
Java is no longer part of this phase: the Audiveris download carries its own (Phase 9).
Each runtime can come from the system or from SakuraAgent's own copy. She (or the user) picks **once, at the first download or setup of that runtime, and the choice is kept**.

- **Choices (`RuntimeSource`):**
  1. **System / Homebrew:** the copy already on the Mac, or installed with Homebrew (`brew install node`, Python). Updates use the existing Homebrew path.
  2. **SakuraAgent's own copy:** an official build downloaded into `Application Support/SakuraAgent/Runtimes/<node|python>/`, used only by the app; it does not touch Homebrew or the system. The app checks and applies its updates.
  3. **Point to a location:** an existing install or download the user picks; validated (runs, meets the minimum version) and used as is; reported but never updated.
- **Picker (`RuntimeSourcePickerView`):** shown the first time a runtime is needed (Node and Python for the existing math tools and SearXNG), with each option's effect, the detected system copy (path and version), the download size, and a note that it can be changed later in Settings.
- **Kept, never silent:** `RuntimeSourceChoiceStore` (UserDefaults) saves the choice per runtime. If the chosen copy goes missing, the app says so and offers repair, switch, or locate; it never falls back to another copy on its own. Changing the choice is only done in **Settings > Runtimes** (rows: source, path, version, status; buttons Change source, Reinstall/Update, Remove for own copy, Show in Finder). Changing Python asks first because the SymPy and SearXNG virtual environments are rebuilt from the new interpreter.
- **Existing installs are undisturbed:** if Node, Python or the SymPy/SearXNG setup already works, it is recorded as the System choice without a prompt.
- **One resolver:** `RuntimeLocator.locate(.node | .python)` reads the saved choice. `NodeCommandRunner.defaultLocateNode` and the Python interpreter lookup (`PythonMathPaths` / `SearxngPaths`) call it. The `AllowlistedCommandRunner` rules (absolute paths, no shell) stay; own-copy and chosen paths are added to what it may run.
- **Own-copy sources** (official, pinned per release, https only, SHA-256 verified, safe unzip):

  | Runtime | Source | License | Warning sheet |
  | --- | --- | --- | --- |
  | Node.js | nodejs.org tarballs with published `SHASUMS256.txt` | MIT | No |
  | Python | a standalone build (python-build-standalone is the usual choice; confirm in Phase 0) | PSF | No |
- **Updates by choice:** System/Homebrew uses `RuntimeDependencyUpdater` (Node and Python, already handled); own copy checks the official feed (nodejs.org index, Python build releases), offering newer patch/minor of the installed line but never a new major; chosen location has none. **Only runtimes actually installed the chosen way are ever checked; anything else makes no network request.**
- **License warning (`LicenseWarningPolicy`):** a sheet appears before a download only when a component's license is **not MIT or another permissive license (MIT, Apache-2.0, BSD, ISC, PSF)**; an unrecognized license counts as needing it. It lists only those components: name, version, license, a "View license" link (through `openIfSafe`), the source link, plus size, storage location and "runs as a separate program, removable in Settings". A checkbox "I have read and accept these licenses" starts unchecked and **Download** stays disabled until checked; **Cancel** downloads nothing. `MusicReaderLicenseAcceptanceStore` records component, version and date, and the sheet reappears if a license changes or a component is added. The list comes from the same data as `THIRD_PARTY_LICENSES.md`.
- **This edits shipping code** (Node/Python lookup). It ships behind the resolver with the current behavior as the default, and the existing Node/Python tests must keep passing.

### Phase 9: Scan sheet music (the advanced reader, optional)
**Order and scope:** build after Phase 3. Everything else in Music works without it. Java is not a prerequisite: Audiveris carries its own.

**Engines** (behind one `ScoreRecognitionEngine` protocol so more can be added):
| Engine | Needs | Accuracy | Role |
|---|---|---|---|
| Audiveris (AGPL-3.0) | Its own download (includes its Java); no separate Java | Best open-source option; grand staves, chords, voices | Default for hard pieces |
| oemer or homr (Python, deep learning) | Python via Phase 8, pip install, model download | Lower on dense piano; labeled "quick scan, check carefully" | Optional lighter engine; license and quality checked before adoption (oemer is believed MIT, homr AGPL, unverified) |
| Swift fallback | nothing | Clean single-staff pages only | Always available |

Apple's frameworks have no optical music recognition (Vision reads text, not notes), so scanning is staged, honest about accuracy, and always ends in correction. It is for her own printed copies; for public-domain classics, search (Phase 3) usually gives exact MusicXML.

- **Capture** (reuse `Features/HomeworkScan/`): open or drag an image or PDF, Continuity Camera "Import from iPhone", or live camera; PDF pages render with PDFKit.
- **Preprocess (Swift):** `DetectDocumentSegmentationRequest` to crop and straighten; Core Image deskew, grayscale and adaptive threshold; resolution check (300 dpi or more recommended). Vision OCR (`RecognizeTextRequest`) keeps title, composer, tempo marks, lyrics and chord symbols as metadata.
- **Recognition:** **Audiveris** reads grand staves, voices, chords, ties, ornaments, repeats and 8va into MusicXML, which `AudiverisBridge` hands to `MusicXMLParser`. It runs as a **separate child process** (batch mode, using its own bundled Java) with a timeout and memory cap, files in and out; its code is never loaded into the app. A small Swift fallback (`StaffLineDetector`, `NoteheadRecognizer`) handles clean, simple, single-staff pages only when the reader isn't installed. An installed vision model may optionally help with ambiguous symbols and OCR cleanup but is never trusted to produce the whole score.
- **Validation:** `ScoreRecognitionValidator` flags measures whose durations don't match the time signature, notes outside the instrument's range, and a missing clef.
- **Correction is mandatory:** `ScanCorrectionView` shows the photo beside the recognized score with flagged notes highlighted and "3 measures need a look" navigation; she fixes notes with the Learn to Write editor and presses Play to hear mistakes. The result is a normal `MusicScore` saved with the original image. Handwritten music and badly shadowed or curled photos are not promised, and the UI says so when confidence is low.

**The reader download (no separate Java)**
- **Audiveris ships its own Java.** Verified in Phase 0 (2026-12-19): the official macOS `.dmg` contains `Audiveris.app` (162 MB installed, 85 MB download) with a bundled OpenJDK 25.0.3 LTS (Azul Zulu) under `Contents/runtime` and Tesseract OCR. Scanning therefore needs **no Java setup**: no macOS Java dialog, no Homebrew `openjdk`, no Temurin `.pkg`.
- **Download, at first use only:** from the official Audiveris GitHub release for this Mac's architecture (arm64 or x86_64), pinned version, SHA-256 checked, https only, into `Application Support/SakuraAgent/MusicReader/`. The `.dmg` shows a license agreement when mounted by hand, so the app extracts the app bundle without mounting it for the user (for example `hdiutil` with its agreement handling, or reading the image directly), and only after the app's own license warning (AGPL-3.0) has been accepted. Nothing downloads at launch. Settings shows "Music reader installed (Audiveris x.y) / not installed" with progress, cancel, retry and Remove (removes Audiveris files only).
- **Run:** `Audiveris -batch -export -output <folder> <image-or-pdf>` as a child process with a timeout; the resulting MusicXML goes to `MusicXMLParser`. `-sheets` selects pages, `-force` reprocesses.
- **Update checks only when installed:** `MusicReaderInstallState` reads the install record locally (no network) and confirms the files exist. Not installed, declined, removed or half-downloaded → no request to GitHub and no update row. When installed, the existing launch update check gains an **Audiveris** entry (newest official release via the GitHub releases API, like `GitHubSearxngLatestCommitFetcher`), applied only after the user confirms, with the license sheet shown again if the license changed. The updater gains a download-based upgrade case beside the existing Homebrew and pip/npm cases without touching them.
- **If Audiveris isn't installed or is declined:** everything else in Music works; scanning uses the small Swift fallback and Find sheet music.

### Phase 10: Transcribe Only (settings option)
- Settings > Music: "Allow automatic transcription" (off by default). When on, a **Transcribe** entry lets her pick an audio file or record; the result opens in the normal viewer for playback and correction.
- `TranscriptionPipeline` (all Swift): polyphonic pitch and onsets run offline with larger windows; **instrument** from `InstrumentDetector` (piano and clarinet tuned; coarse families beyond that from `SpectralFeatures` rules, with Apple's `SoundAnalysis` evaluated if weak, always with a confidence and a manual override); **clef split** by `ClefSplitter` (treble, bass, or a grand staff with a split near middle C and hysteresis so hands don't cross); **rhythm** from tempo, grid quantization (16th and triplet aware), durations from note-offs, rests from gaps, time-signature guess (4/4 when unclear) and key from Krumhansl–Schmuckler profiles (`KeyEstimator`); then `QuantizedScoreBuilder` and `MusicXMLWriter`.
- The LLM is used only to explain the result, break near ties between time-signature/key candidates, or name an instrument when confidence is low (structured output via `OllamaOneShotChatClient`), each with a deterministic fallback.

### Phase 11: Settings, Music window, permissions, localization, docs
- **Entry:** a **Music** button in the main toolbar opens the separate Music window (`Window("Music", id: "music")`), holding Play Along, Learn to Write, Transcribe (when enabled), Tune, the instrument selector, and search and scan. Closing it stops the microphone.
- **Settings:** a Music section (transcription option, tempo, hint level, "wait for me", count-in, tune-prompt switch, instrument default) and the Runtimes section from Phase 8.
- **Permissions:** `INFOPLIST_KEY_NSMicrophoneUsageDescription` in both build configurations and the audio-input entitlement (`com.apple.security.device.audio-input`), checking what speech input already grants; update `Docs/Decisions/Sandbox-And-Entitlements.md`.
- **Localization:** every new string through `appString("…")` and added to `Localizable.xcstrings` with a Japanese translation.
- **Docs:** a Music section in `Docs/User-Guide.md` and `Docs/Manual-QA-Script.md`; a Decisions note for anything the spike changes.

### Phase 12: Compose (final use case)
The last feature: she writes her own piece by dragging from a gallery into the score, with no recording needed. It builds on Learn to Write (Phase 7), so the drag/snap code, `MusicScore` editing, playback and the renderer are shared.
- **Gallery (palette) per instrument**, shown beside the score and switched when she picks Piano or Clarinet (B♭):
  - Both: whole to 32nd notes and matching rests, dots, ties, slurs, accidentals (sharp, flat, natural), clefs, key and time signatures, repeats and endings, dynamics (pp to ff, crescendo/diminuendo), articulations (staccato, accent, tenuto, marcato), fermata, trill, mordent, turn, tempo and expression words.
  - Piano only: grand staff, pedal marks, arpeggio, finger numbers, tremolo, 8va brackets, two voices per staff.
  - Clarinet only: single staff, breath mark and caesura, glissando, grace notes, flutter-tongue tremolo; the written range (E3–C7) is shown and out-of-range notes are flagged, never silently moved.
- **Drag and drop:** drag a gallery item onto the staff; it snaps to the nearest line/space and beat, with the note name shown while dragging. Dropping a notation (articulation, dynamic, ornament) on a note attaches it. A measure that would overflow shows why and refuses the drop. Move, copy, delete and undo/redo use the same drag model; keyboard and VoiceOver alternatives exist for every drop (color/drag is never the only way).
- **Options by right-click:** any gallery item with choices asks through a context menu (right-click, or Control-click / long-press, plus a keyboard and VoiceOver route), never a hidden default. Drop it, then right-click to choose:
  - Time signature: 2/4, 3/4, 4/4, 6/8, 12/8, cut time, and custom (for example 3/4 or 7/8).
  - Tuplets: ratio such as 3:2 (triplet), 2:2, 5:4, 6:4, 7:4, with bracket shown or hidden.
  - Key signature (major/minor with sharps or flats), clef, and clef change.
  - Dynamics (pp, p, mp, mf, f, ff, sfz), ornaments (trill, mordent, turn), articulations, ties/slurs direction, octave bracket (8va, 8vb, 15ma), pedal (down, change, up), repeat/ending numbers, barline style (single, double, final), fermata, arpeggio direction, tremolo slash count (1 to 3), and finger number.
  - The same menu on an already placed note edits or removes its marks (Change to, Remove).
  Each option set is data (`NotationOptionSet`) so the gallery and menus come from one list per instrument, and the menu only offers choices valid for the selected note or measure (for example no tuplet that would overflow the measure).
- **Resizable (spanning) marks:** anything that lasts over time is dropped at its start, then stretched or shrunk to length by dragging its end handle, snapping to beats and measure lines and continuing across line breaks:
  - Piano: pedal (down to up, with change marks inside), hairpins, 8va/8vb brackets, slurs and ties, trill extension lines, glissando.
  - Clarinet: slurs, ties, hairpins, trill and flutter-tongue extension, glissando.
  - Both: fermata/hold lengthening a note (also dragged on the note's end, it extends the note's duration), tuplet brackets (drag to include more notes), and repeat/ending brackets.
  - Handles are keyboard and VoiceOver reachable too (adjustable "length in beats"); the span's end is stored as a measure and beat, so resizing, undo and MusicXML export use one rule. The renderer already draws hairpins, 8va and slurs across line breaks, so resizing only changes the end position; pedal lines (Ped. ___ *) get drawn as part of this.
- **Hear and keep it:** Play uses `ScorePlayer`; save to her Music folder and export MusicXML/MIDI (needs a `MusicXMLWriter`, the inverse of the parser, round-trip tested).
- **Never writes for her:** nothing in this mode generates notes; the live hint strip from Phase 7 stays optional.
- **Tests:** drop snapping math, measure-capacity checks, option menus offer only valid choices (tuplet ratios, time signatures), span resize snapping and clamping (can't end before it starts or past the score, survives line breaks), attach/detach notations, undo/redo, instrument-specific gallery contents and range flags, MusicXML round trip (write then parse gives the same score).

### Phase 13: Tests, build, QA, and release
- **Build and issues:** build after each phase, then check the Issue Navigator at warning level and fix every warning and error in project code (standard 8). Tests for all touched code at 90% coverage (standard 5), using fakes so no test needs a microphone, network, Homebrew or Java.
- **Unit tests (Testing framework):**
  - DSP on generated audio: tones at known pitches (±20 cents), octave and 12th errors, click tracks at known tempo (±3 BPM), noise rejection, fast-passage fixtures (trills, repeated notes, 16th/32nd runs).
  - MusicXML parser (clefs, accidentals, ties, tuplets, multi-part), MIDI import, and the Für Elise fixture through parser → model → `PlaybackOrder` (repeats, endings) → layout; voices, grace notes, 6/8, key/meter changes.
  - `PlayAlongScorer`: hit, wrong, late (red), early, extra, missed, octave error; chords with per-note partial credit (all right, one missing, one wrong, extra note, staggered notes, one hand only); ornament-group scoring; tempo scaling; hands separate.
  - Instruments: clarinet-like and piano-like synthesized fixtures for `InstrumentDetector`; B♭ transposition both ways; hysteresis; manual overrides Auto. Real recordings used for tuning, kept out of git if large.
  - Pitch Meter: cents from the expected note vs the nearest note, +1/-1 semitone scale, switch to "playing another note" past the halfway point, B♭ written vs sounding name, smoothing and hold, states (silent, quiet, unsteady, in tune), VoiceOver text. Teach the note: hold timer, advance on success, skip, replay.
  - Tuner: cents accuracy (±2), A4 changes, B♭ sounding/written display, calibration offset applied to grading, `TunePromptPolicy` (once per session, not after Skip or tune, respects the setting).
  - Learn to Write: `NoteHintPolicy`, drag-snap math, Check never auto-corrects, no auto-fill path exists.
  - Search: open vs link-only classification, `SheetMusicQueryBuilder`, ranking, allowlist and downloader limits (size, type, host) with a fake transport; prompt-injection text in a result stays inert.
  - Runtime choice: choice persisted and picker not shown again; existing working Node/Python recorded as System with no prompt; `RuntimeLocator` per source and never a silent fallback; missing chosen copy → repair/switch/locate; location validated; own-copy downloads reject bad checksums and unsafe archives; update checks only for the chosen, installed source (fake client asserts zero requests otherwise); Python change asks before rebuilding venvs; existing Node/Python tests unchanged and passing.
  - Reader: license warning only for non-permissive licenses (MIT/Apache/BSD/ISC/PSF skip it, unknown shows it), Download blocked until checked, warning reappears on license change, nothing downloads before first use, update checks only when installed (fake client asserts zero requests otherwise); the Audiveris `.dmg` extraction (checksum mismatch rejects, unsafe paths rejected, license-agreement step handled without mounting); `AudiverisBridge` with a stub process (MusicXML output, failure, timeout, bundled-runtime path used); `ScoreRecognitionValidator`; the Swift fallback on generated fixtures at several sizes, skews and noise; correction flow.
- **Manual QA:** real piano and clarinet; quiet and noisy rooms; latency feel; microphone prompt appears once; tune prompt once per session; Learn to Write cannot auto-fill; Node/Python with Homebrew, own copy and a chosen location; scan a real Für Elise page with Audiveris and correct it; pop and paywalled search results open in the browser only.
- **Release (version 2.0):** change `MARKETING_VERSION` from `1.0` to `2.0` (both configurations); the build number stays the git commit count, so builds read `2.0.<build>`. Write `Docs/Release-Notes/v2.0.<build>.md`. Package with `Scripts/release.sh` (never `--publish` unless explicitly asked), after confirming `THIRD_PARTY_LICENSES.md` matches the warning sheet data.

## Optional Python
Not part of the default build. Only if the Swift analysis falls short in Phase 0, an offline helper for Transcribe Only (never the real-time path), for example Spotify's Basic Pitch. It would use Python through the Phase 8 resolver and stay off unless enabled.

## Licensing
Not legal advice; check the licenses at the time you ship.
- The repo is **Apache License 2.0** (`LICENSE`, `NOTICE`, `THIRD_PARTY_LICENSES.md`); none of those need changes beyond the notices already added.
- **Keep Audiveris (AGPL-3.0) separate.** No Audiveris code or jars in the repo or the app download, nothing linked into the Swift app. Audiveris is downloaded by the user's action after the license warning. It ships with its own Java runtime (Azul Zulu OpenJDK 25, GPL-2.0 with Classpath Exception) inside its app folder, so no separate Java is installed. It runs as a separate program exchanging files, so the AGPL duties stay with Audiveris, obtained from its official source.
- **Done:** `THIRD_PARTY_LICENSES.md` lists the runtime-downloaded components, the Node/Python runtimes, Audiveris's bundled Java, the Bravura font (SIL OFL) and public-domain scores.
- **To do:** add exact versions and license links after Phase 0; include the Bravura license file when the font is bundled; record each sample score's source; keep the warning sheet data in step with that file.
- **What would change things:** bundling Audiveris (which contains its own Java runtime) in the app download would make you the distributor (include their licenses and offer their source); modifying and sharing Audiveris means publishing that source under the AGPL. Avoid both.

## Risks
| Risk | Mitigation |
| --- | --- |
| Polyphonic pitch detection is hard; octave errors | Play Along checks the *expected* notes directly; hands-separate practice; confidence thresholds; optional Basic Pitch |
| Latency in Play Along | In-process DSP, small hop, off the main actor, "wait for me" |
| Fast notes (trills, 32nds) | Smaller hop, re-attack detection, ornament-group scoring, tempo scaling |
| Weak instrument recognition | Show confidence, manual override, built-in `SoundAnalysis`, tuning on real recordings |
| Out-of-tune instrument makes correct notes look wrong | Tuner, once-per-session prompt, calibration offset |
| Rendering advanced piano notation is large | Build in stages with Für Elise as acceptance; list unsupported items; Verovio display-only fallback |
| Scan accuracy on advanced pages | Audiveris, validator, mandatory correction and playback check; search for exact MusicXML first |
| Audiveris is AGPL (app is Apache 2.0) | Never bundle or link; runtime download; separate process; notices; app works without it. Its bundled Java (GPL-2.0 + Classpath Exception) stays inside its own app folder |
| Changing where Node/Python come from could break shipping features | Current behavior is the default; one `RuntimeLocator`; choice kept and never switched silently; Python change asks first; existing tests must pass |
| Large, slow or tampered downloads | Warning sheet shows size and licenses first; cancel/retry; pinned versions; SHA-256; https only |
| Copyright and paywalls in search | Classical/public domain focus; open allowlist only; pop/paywalled/unknown are link-only; no scraping |
| Unsafe search results or downloads | Untrusted-text sanitizing, `openIfSafe` + Safe Browsing, https/allowlist/size cap, content check, never executed |
| Microphone or network entitlement missing | Verified in Phase 0 |
| Learn to Write becoming an auto-writer | Manual placement only; transcription is a separate, settings-gated mode |

## Open items
- Record a few samples of her clarinet and the piano for tuning instrument detection.
- Clarinet tuner default target: concert B♭ (band) or concert A (orchestra); currently she picks.
- Early notes: kept red; say if early should be forgiven.
- Phase 0 answers: Audiveris accuracy on a real piano page; Python standalone source; sandbox behavior; custom renderer vs Verovio.
