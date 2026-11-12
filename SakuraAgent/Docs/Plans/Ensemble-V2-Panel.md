# Ensemble v2: panel of agents, private search engine, startup model coverage

**Status:** Implemented and unit-tested (723 tests, 722 passing, 1 pre-existing skip). Not yet exercised end to end in the running app — see the open items below.

## Checklist

### Private search engine
- [x] `SearxngTransport` + Unix-socket HTTP transport; clients switched off `URLSession`/base URL
- [x] Install layer (paths, allowlisted commands, pinned-source download, installation checker)
- [x] Settings writer, bundled `searxng_launcher.py` (peer-PID check, parent watchdog), service controller
- [x] `AppDelegate` quit hook stops the child process
- [x] Startup checklist rows (installed / started) with Retry as the install prompt
- [x] Settings → Startup Status section ("Run checks again")
- [ ] Live `UnixSocketHTTPTransport` round-trip test (parser is covered; real socket only verified by running the app)

### Lookup behavior
- [x] Prompt: lean toward searching; "look this up" always searches first; never ask when skipping
- [x] `LookupIntentDetector` + post-answer web augmentation for non-panel turns
- [x] Muted web/local activity line (`LookupActivityStatusView`)
- [x] Graph button pulses on new results; results never auto-open

### Ensemble panel
- [x] `EnsemblePanel`: router-chosen models, web agent, Python math agent, image (vision) agent
- [x] `EnsembleScheduler`: small models in parallel under a memory budget, large models alone
- [x] `LocalModelRouter.routePanel` (diverse picks) and `RouterModelResolver` (router model chosen from what's installed)
- [x] `EnsembleBriefBuilder` → `{{ensemble_brief}}` system-prompt token; the main model is the collector
- [x] Panel size setting (1–3 models, Settings → Ensemble)
- [x] Vision agent: attached images described by an installed vision model; description drives the web query; missing vision model reported in the notes
- [x] `PanelChatView` (own transcript, composer, Send/Stop, paperclip for images and text/Markdown) replaces `ChatView`
- [x] Thinking strip while the panel runs; streamed answer held back; agent notes in the reply's Thinking block
- [x] Post-answer verification and web augmentation skipped on panel turns

### Startup model coverage
- [x] `vision` strength; code / vision / general / thinking coverage check
- [x] "Some model types are missing" prompt with suggested models, Install, Not now
- [x] Free-form "Other" model install (validated name, remembered category assignment)

### Open items
- [ ] Manual run-through of the panel, thinking display, Send button, attachments, and new windows (`Manual-QA-Script.md`)
- [ ] Persist panel notes across relaunch (currently in memory only)
- [ ] `PanelChatView` parity gaps: message delete/pin, ManifoldKit's model-loading indicators
- [ ] Tell the user when a panel member times out or fails (currently silent)

## Summary
Ensemble used to check an answer after it was shown. It now runs a panel first: several local models, a web search, a math check, and (when an image is attached) a vision model all see the same question, and the main model writes one answer from their notes. Search runs on a private SearXNG instance the app starts itself and only it can reach. Startup also checks that code, vision, general, and thinking models are installed and offers to install any that are missing.

## Objective
- One reply that reflects several agents, with the work shown as "thinking".
- Web results that feed the keyword graph without ever opening it unasked.
- No dependence on a separately-run search server or a hand-picked router model.

## Phases
1. **Private search engine** — transport, install layer, controller, startup rows, settings section.
2. **Lookup behavior** — prompt rules, intent detection, activity line, graph glow.
3. **Panel and own chat screen** — scheduler, router picks, panel, brief, `PanelChatView`, thinking display.
4. **Model coverage** — vision strength, coverage check and prompt, free-form install, resolved router model.
5. **Vision agent and panel size** — image description feeding search and brief; Settings stepper.

## Design constraints (why it looks like this)
- ManifoldKit has no API to insert a reply or intercept its Send button, so the main model is the collector and the chat screen is app-owned.
- Ollama queues requests that don't fit in memory; the scheduler is an optimization, not a safety requirement.
- Search engines accept text only; images must be described first.
