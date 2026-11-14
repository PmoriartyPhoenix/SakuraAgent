# Homework Page Scan (OCR)

**Status:** Implemented and unit-tested (737 of 738 tests pass, 1 pre-existing skip); not yet run end to end with a real page, camera, or iPhone — see the unchecked items. Independent of `Cloud-Connectors.md`; works with local models only.

## Checklist
- [x] Capture: Import from iPhone (Continuity Camera photo / Scan Documents)
- [x] Capture: live camera (AVCapture, Continuity Camera + Desk View) and image-file open/drop
- [x] Camera permission string in build settings
- [x] Vision OCR (`HomeworkPageTextRecognizer`)
- [x] Vision-model equation reader (`OllamaHomeworkPageEquationReader`)
- [x] Candidate merger (`HomeworkScanCandidateMerger`)
- [x] Scan window + correction UI + coordinator
- [x] Hand-off to Homework Helper
- [x] Unit tests and build (merger, formatter, reader decoding, coordinator)
- [ ] Manual run-through: iPhone import, live camera, printed and handwritten pages, camera permission prompt
- [ ] Page cropping/straightening with `DetectDocumentSegmentationRequest` (planned, not built)
- [ ] Test for `VisionPageTextRecognizer` against a real sample image (it wraps Vision directly and has no unit test)

## Summary
Scan a math homework page with the Mac camera or a nearby iPhone, read the equations, let the user fix them, and hand them to Homework Helper's teaching mode.

## Objective
- Get printed or handwritten problems into the chat accurately; a misread equation must never be taught silently.
- Work with local models only; no new Swift packages.

## Phases
1. **Capture** (`Features/HomeworkScan/`)
   - *Import from iPhone* via Continuity Camera: an `NSViewRepresentable` implementing `validRequestor(forSendType:returnType:)` and `readSelection(from:)`, offering Take Photo and Scan Documents. Needs no camera permission; the default path. (VisionKit's scanner screens are iPhone/iPad-only, so on the Mac this menu is the document-scan route.)
   - *Live camera*: `AVCaptureSession` on `AVCaptureDevice.systemPreferredCamera` (covers Continuity Camera and Desk View) + `AVCapturePhotoOutput`, with a device picker.
   - *Open/drag an image file.*
   - Add `INFOPLIST_KEY_NSCameraUsageDescription` to both build configurations (live camera only). `DetectDocumentSegmentationRequest` crops and straightens the page.
2. **OCR** — `HomeworkPageTextRecognizer`: Vision's Swift `RecognizeDocumentsRequest` / `RecognizeTextRequest` (`.accurate`, `usesLanguageCorrection = false`, en + ja), keeping lines with bounding boxes. Vision reads characters, not math layout, so this is a check, not the source of structure.
3. **Equation reading** — `OllamaHomeworkPageEquationReader` (template: `OllamaImageDescriber`): the installed vision model (reuse `EnsemblePanel.visionModelName`) gets the image plus OCR text and returns JSON `{problems:[{number, latex, expression, variable, kind}]}` through `OllamaOneShotChatClient.send(..., responseSchema:, userImages:)`. Prompt: transcribe only, never solve. Behind an `ImageEquationReading` protocol for test stubs. No vision model installed → fall back to OCR lines run through `MathNotationDetector`/`MathNotationConverter`.
4. **Candidates** — `HomeworkScanCandidateMerger` (pure): aligns model problems with OCR lines, sets `needsReview` when they disagree, optionally validates with `MathExpressionExtractor`. `ScannedEquationCandidate { id, sourceRect, ocrText, latex, plainText, needsReview }`.
5. **Correction UI** — `HomeworkScanWindowView` + `@Observable HomeworkScanCoordinator`; new `Window("Scan Homework", id: "homework-scan")` in `SakuraAgentApp.swift` beside `equation-pad`. Photo with highlighted boxes beside an editable list: text field per problem, live `MathLabelView(latex:)` preview, include/exclude toggles, "Edit in Equation Pad"; low-confidence rows flagged.
6. **Hand-off** — coordinator `onInsertText` wired like the Equation Pad's (`MainChatWindowView` ~167): switch to Homework Helper, append numbered plain-text equations via `appendToInputText`, record the inserted text so the notation-conversion banner skips it. Toolbar "Scan Homework" button (Homework Helper only).

## Reuse
`OllamaOneShotChatClient`, `OllamaImageDescriber`, `EnsemblePanel.visionModelName`, `MathExpressionExtractor`, `PythonMathSolver`, `MathNotationDetector`/`MathNotationConverter`, `EquationInputCoordinator.onInsertText`, `MathLabelView`.

## Tests
Merger alignment and review flags; reader JSON decoding with a stub; inserted-text formatting and banner suppression; recognizer wrapper with a fake request provider.

## Verification
Build + full suite. Manual: scan a printed page and a handwritten page by (a) iPhone import and (b) live camera; correct a deliberately misread equation; confirm the numbered insert into Homework Helper and that the banner doesn't re-offer conversion; check the camera permission prompt appears once.

## Risks
Handwriting accuracy depends on the installed vision model; the correction step is the safeguard. Needs a vision model installed (startup coverage already prompts for one).
