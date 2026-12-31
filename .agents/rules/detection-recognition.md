# Detection, Recognition, and Cropping Rules

## Verification requirements
- Test against real sample images in `samples/test/` when possible.
- Inspect artifacts under `services/.artifacts/recognitions/` after changes.
- Check **crop quality**, not just card count.
- Run `make api-test` to confirm detection regression tests still pass.
- Verify both mock and real provider paths if touching provider logic.

## Backend detection (OpenCV)
- `card_detector.py` uses contour-based detection with aspect ratio filtering.
- Binder page detection requires 9 cards on `binder_page_1.jpg` — this is a regression test.
- Existing two-card regression on real samples must also pass.
- Overlap suppression must dedupe true duplicates while preserving adjacent binder cards.

## iOS detection
- **Scan mode**: `LiveRectangleSearch` → `RectangleFilter`, with throttled YOLO validation. Vision misses small cards in a whole frame, so each frame also searches one of four overlapping parts. Check a change on a binder page at 1x and at 2x. The outlines are only a guide: the photo is searched separately.
- **Auto Scan mode** (Station): `YOLOCardDetector` detects cards for the scanning-station flow. Flip its top-left-origin boxes into Vision bottom-left-origin coordinates before tracking.
- Station decides when to capture in `CardPresenceTracker`, through `StationCardSearch`. It searches the frame turned upright first, then as delivered (sideways) whenever no upright box is accepted. The model misses many borderless cards in one direction, so keep both.
- `StationCardSearch.minimumCardArea(zoom:)` is the smallest box that counts as a card: 6% of the picture from 1.5x zoom, less below that. It keeps the hole in the station's floor from passing for a card. Check a change at 1x and at 1.5x or more.
- An automatic Station photo without a card-sized box is dropped. A manual one is always kept.
- `CardTracker` provides EMA smoothing + presence hysteresis — do not remove stabilization.
- Session preset must be `.hd1920x1080`. Do not use `.photo` or `.hd4K`.

## Coordinate transforms (iOS) — critical
- Pass native landscape `CVPixelBuffer` to `VNImageRequestHandler` with **no orientation hint**.
- Use `previewLayer.layerPointConverted(fromCaptureDevicePoint:)` for Vision → screen mapping.
- Apply Y-flip before `layerPointConverted` (Vision origin is bottom-left).
- Do NOT attempt manual coordinate math — the built-in conversion handles aspect fill and device rotation.
- Take the preview and Table photo rotation from the camera's `RotationCoordinator` (`PreviewAngleSource`), not from the interface orientation: an unfolded iPhone Duo's screen is not lined up with its camera. Station photos stay fixed to the phone's body.

## Cropping (iOS)
- `CardCropService` normalizes UIImage orientation upfront before any processing.
- A photo without a hint goes through `modelCrops`: the card model searches overlapping tiles (`MultiCardSearch`) of the photo at several turns (`TurnedPhoto`). Vision only finds exact corners there. A hinted capture uses Vision rectangles. Do not fall back to them for photos: they add false crops.
- Check binder pages upright, tilted, sideways, and upside down, plus a split card, an open binder's facing page, and an empty table. `BinderPageCropTests` and `TablePhotoCropTests` cover the photos in `samples/test/`.
- Package tests have no bundled card model. Inject one with `CardCropService(loadDetector:)`; see `MultiCardCropTestCase`.
- Uses `CIPerspectiveCorrection` for perspective-corrected crops.
- Renders at natural output extent — do not force a specific aspect ratio.

## Uncertain results (iOS)
- `CollectionItem.isPrintingUncertain` marks a saved card whose match confidence was below 85% (`RecognizedCard.isLowConfidence`), or whose printing on-phone recognition could not settle. It shows as 70% and goes to Card Kingdom by name only.
- Saving an edit clears the mark. Combining rows keeps it only when every copy has it (`CollectionItem.addCopies`, `CardItemSnapshot.confirm`). Code that combines rows must do the same.

## On-phone recognition (Debug builds only)
- **Settings → Diagnostics → On-Device Recognition**, off by default, recognizes new Station and Table captures and imported photos without the API. Release must contain none of its code or data.
- Design, accuracy, asset staging and known limits: `docs/plans/offline-recognition-debug.md`.

## MTGJSON validation
- Validation is post-recognition, pre-response. It does not replace the recognizer.
- The set is resolved first, from its code or name. Matching cascade: exact triple → title+set → title+number → normalized candidates → all printings of the title → split-card face name → no-match.
- A match that overrides a wrong set is `corrected_match`. Several candidates give `ambiguous_match`, or `needs_correction` (a second LLM call) when the set was wrong or only the title matched.
- Confidence adjustments: exact boosts slightly, normalized keeps, corrected and needs-correction reduce, ambiguous and no-match reduce the most.
- Graceful degradation: if SQLite DB is missing, skip validation and return raw results.

## Provider strategy
- Mock is default for tests — no network or API keys needed.
- OpenAI for real evaluation. OpenAI-compatible for local models.
- Do not add new provider types unless the OpenAI-compatible path proves insufficient.
- Response modes: `json_schema` (OpenAI), `json_mode` (Ollama), `raw` (LM Studio).
