# mtg-scanner

Monorepo for an iPhone-first Magic: The Gathering card scanning system.

## Goals
- Capture one or more MTG cards from iPhone
- Upload photos to a backend recognition service
- Return structured card metadata with confidence
- Support human review/correction for uncertain recognitions
- Build an evaluation loop that improves recognition quality over time

What has been decided about the app, and why: [App decisions](docs/decisions/README.md).

## Repository layout
- `apps/ios/` — SwiftUI app and runnable Xcode project
- `services/api/` — FastAPI backend scaffold
- `packages/schemas/` — versioned JSON schemas and example payloads
- `docs/` — architecture, plan, workflow, and decision records
- `prompts/` — AI extraction prompts and variants
- `samples/` — sample images and fixtures
- `evals/` — evaluation cases and results
- `scripts/` — explicit local bootstrap/run/test helpers

## Quick start
### API
The API requires Python 3.14 or newer. Bootstrap selects the standard Python 3.14
interpreter and recreates the local virtual environment. After upgrading, rerun:

```bash
make api-bootstrap
make api-import-ck-prices
make api-update-mtgjson
make api-run
```

### iOS
```bash
open apps/ios/MTGScanner.xcworkspace
```
Recognition and card search need the card data, which is not in the repository:
`scripts/stage-offline-recognition.py` copies it from a local folder. A Debug build without it
still runs, but recognizes nothing. A Release build fails if it is missing or damaged.

Run the `MTGScanner` scheme in Xcode. The app flow is:
1. Capture an image with the camera (live detection overlays) or pick from the photo library
2. On-device card detection and perspective-corrected cropping
3. Each card is recognized on the phone, without the backend
4. View results list with card thumbnails; tap a card to verify it, and from there open its details with metadata, edition picker, and purchase links

The five native tabs are **Table**, **Station**, **Results**, **Library**, and **Settings**.
Table opens first and captures one or more cards on a table, binder page, or in hand;
it also imports photos. Station watches a fixed scanning station for card drops.
All five tabs use the same blue selected state. Tap either capture tab to open it directly. Re-selecting a tab does not change modes.
Successful recognition adds to the unseen Results count; opening Results clears it.

Both capture tabs place zoom above the centered shutter, the last capture at left,
and photo import (Table) or Start/Stop (Station) at right. Three inline zoom anchors
show 1×, 2×, and 3×. Tap an inactive anchor to ease to its base; tap the active base
again to select its half-step (1.5×, 2.5×, or 3.5×), then tap to return. After arbitrary
pinch zoom, tapping the active anchor first returns to its family base. No increment
setting or focal-length label is needed. The centered active circle reports the actual
device-clamped factor, rounded only for display, and recenters at the unrounded 2×/3×
boundaries. Pinch stays continuous and interrupts preset motion; another tap replaces
the destination. Reduce Motion removes the sliding recentering effect.

While zoom moves, a started Station temporarily suspends detection events and cancels
settling. It stays started, retains its thumbnail and recognition queue, and automatically
waits 0.75 seconds after the last zoom movement, then rebuilds the motion baseline before resuming. Stop remains available; manual capture is available once movement ends. New capture
is unavailable during movement; an accepted photo/preparation blocks every zoom path.
Stop and navigation cancel motion. Configuration failure provides Retry. Accessibility
text reflows zoom choices without moving the Start/Stop control.

Tap the torch to toggle its remembered brightness, or hold it to open brightness.
VoiceOver also offers Adjust brightness. The horizontal bar shows one percentage:
release a tap to select the nearest marked preset (1%, 10%, 25%, 50%, 75%, 100%),
or drag from anywhere to adjust relative to the starting level in 1% steps.
Only preset selection emits a haptic; touch-down and drag release do not snap.

Station uses compact Preparing, Ready, Settling, Capturing, Stopped, and Paused feedback.
Preparing learns scene variation within the existing motion warmup. Ready follows
tracker rearming and release of the accepted capture; recognition can
continue independently. Up to three compact completion notices verify recent cards/printings,
with a brief foil shimmer that respects Reduce Motion. Settings → Show recognition notifications
is on by default. Turning it off hides toast visuals/speech while preserving Results,
counts, queue errors, and Station readiness.

Temporary app inactivity pauses started Station activity and cancels unaccepted
settlement before stopping the camera. Foreground return learns a fresh reference
before Ready. Accepted photos/crops and queued recognition remain preserved;
explicit Stop and navigation still stop automatic scanning.

Station low-pass resamples each camera frame before measuring motion, preventing
fine image detail from aliasing into the coarse motion grid. It measures motion
outside the scene variation learned during warmup, then
uses burst settlement and card-model validation to identify arrivals. Frame stability
participates in settlement rather than discarding an already accepted candidate.
Sampling continues during photo/crop preparation to rearm without an added per-card
learning wait. Identical copies remain eligible when a new arrival produces motion.
Recorded-scene replay covers Start/tap false triggers and real drops; physical stand
acceptance is required to establish reliability under actual camera conditions.

In Station, **Start** watches for card arrivals and **Stop** resets detection and calibration.
After restarting, move or place the next card to trigger automatic capture. Use the shutter
button to capture a stationary card immediately; it also works while Station is stopped
without starting automatic scanning. During the settling delay, the shutter captures immediately.
Capture is disabled while a photo is being captured or prepared for recognition. If on-device
cropping finds no card, the original photo is saved in Results as Unknown, with "No card found".

Table and Station share one camera session, but not one lens. Table uses the main (wide)
camera, which keeps the text on whole binder pages readable. Station uses an autofocus-capable
physical ultra-wide camera when it supports the existing 1080p video/photo pipeline, and the
main camera otherwise. Zoom counts from each lens's widest view, so 1× in Table shows about
the same as 2× in Station on phones that have both. See [ADR 0007](docs/decisions/adr-0007-auto-scan-focus-and-close-up-camera.md#one-lens-per-mode-2026-12-31).
One preview layer moves between the two capture
tabs, and the session stays running during handoff. Leaving both capture tabs or
backgrounding stops the camera safely. Each mode restores its own saved zoom on return;
Station calibration resets and returning to Station requires Start.

Preset taps animate directly to the chosen zoom anchor without counting intermediate
values in the button. Pinch zoom reports the actual applied factor; the 1× family
stays at or below 1.9× until the 2× threshold is crossed. Presets use the camera's
native zoom ramp. The zoom and flashlight share a local material treatment and a
44-point baseline; import and Station Start/Stop share a fixed 48-point circular slot.
Station feedback sits independently above the framing controls.

Binder framing, readable per-card detail, stack sharpness and physical zoom smoothness
still need device verification. Simulator layout and camera-policy tests do not
establish optical quality.

Continuous autofocus targets the detected card during the existing settling delay. Capture
reuses that focus instead of starting another focus/exposure pass at the shutter. If the
lens is still adjusting, an additional wait is limited to 0.5 seconds; the shutter then
fires with continuous autofocus active. Exposure adjustment does not block capture. Photo resolution and quality prioritization are unchanged.

Successful capture does not establish that focus settled or that the image is sharp.
For physical testing, connect the iPhone to macOS Console and filter the app's logs by
subsystem `com.mtgscanner`, category `CameraFocus`. Each shutter request that reaches
capture logs either `Focus settled` or `Focus deadline fallback`, with capture number,
wait duration, target age, lens/position, and separate focus/exposure adjustment flags.
Configuration failures log the underlying error and show a retry message in the app;
retrying an unchanged target attempts configuration again when no prepared state exists.
See [ADR 0007](docs/decisions/adr-0007-auto-scan-focus-and-close-up-camera.md#physical-acceptance-check)
for the physical acceptance check.

For a local Debug-only Station processing profile, launch with
`STATION_SAMPLE_PROFILE=1`. `[StationSample]` logs report sampler milliseconds
and frames dropped while the tracker queue is busy; this does not record camera images.

## Useful commands
```bash
make bootstrap     # prepare local dependencies
make api-run       # run FastAPI dev server
make api-test      # run backend tests
make tree          # print a compact repo tree
make api-import-ck-prices  # fetch and import Card Kingdom prices
make api-update-mtgjson    # fetch and import MTG json card data
```

## Current status
- SwiftUI iOS app with camera capture, on-device card detection, cropping and recognition, results list with card thumbnails, and card detail view with metadata, edition picker, and Card Kingdom links
- FastAPI backend with config-driven recognition providers, MTGJSON validation and metadata enrichment, card printings endpoint, Card Kingdom pricing, and local artifact logging
- Versioned JSON schemas with examples and validation tests
- Workflow docs and ADRs for future contributors

See `docs/feature-workflow.md` for the preferred low-token workflow for feature implementation, and `docs/development-workflow.md` for broader repo conventions.

## API routes

### Recognition
- `POST /api/v1/recognitions` — upload a single image for card recognition
- `POST /api/v1/recognitions/batch` — upload multiple pre-cropped card images
- `POST /api/v1/recognition-feedback` — persist an image-backed identification correction; retries with the same event UUID are acknowledged as duplicates

The two recognition endpoints return a `RecognitionResponse` containing a list of recognized cards. Each card includes identity fields (title, edition, collector number, foil) plus enriched metadata when the card matches the MTGJSON database:

| Field | Description |
|-------|-------------|
| `mana_cost` | Mana cost string (e.g. `{2}{R}`) |
| `set_code` | Three-letter set code (e.g. `M10`) |
| `rarity` | Card rarity (`common`, `uncommon`, `rare`, `mythic`) |
| `type_line` | Full type line (e.g. `Legendary Creature — Human Wizard`) |
| `oracle_text` | Rules text from Oracle |
| `power`, `toughness` | Creature stats |
| `loyalty` | Planeswalker starting loyalty |
| `defense` | Battle defense value |
| `scryfall_id` | Scryfall UUID for the printing |
| `image_url` | Scryfall card image URL (constructed from scryfall_id) |
| `set_symbol_url` | Scryfall set symbol SVG URL |
| `card_kingdom_url` | Card Kingdom purchase link |
| `card_kingdom_foil_url` | Card Kingdom foil purchase link |

Enriched fields are `null` when the card does not match MTGJSON or when the source data lacks the field.

### Card printings
- `GET /api/v1/cards/printings?name=Lightning+Bolt` — returns all printings of a card across all sets

Returns a `CardPrintingsResponse` with a `printings` array. Each printing includes the same enriched metadata fields listed above. Results are sorted by release date (newest first). Returns 404 if no printings are found, 503 if the MTGJSON database is unavailable.

### Card Kingdom pricing
- `GET /api/v1/cards/price?name=Lightning+Bolt&scryfall_id=e3285e6b-...&is_foil=false` — returns Card Kingdom buy/sell prices

Returns a `CardPriceResponse` with `price_retail`, `qty_retail`, `price_buy`, `qty_buying`, and `url`. Requires `MTG_SCANNER_ENABLE_CK_PRICES=true` and a populated price database (run `make api-import-ck-prices`).

### Health
- `GET /health` — liveness check

## iOS app

The app provides a full scanning pipeline:
1. **Table / Station** — capture with camera (live detection overlays) or pick from photo library
2. **Results list** — card thumbnails with title, set, and collector number
3. **Card detail** — tap a card to see its full details:
   - Card image from Scryfall (tap for fullscreen, toggle to on-device crop image)
   - Edition picker with all printings from the card data in the app
   - Mana cost, type line, oracle text, power/toughness or loyalty or defense (with labeled stat badges)
   - Rarity badge, foil toggle, confidence bar
   - Card Kingdom buy/sell prices with stock quantities
   - "Buy on Card Kingdom" button (opens purchase URL)
   - Save correction for manual edits

## Recognition provider config
The backend selects its recognition provider from environment variables.

- Default: `MTG_SCANNER_RECOGNIZER_PROVIDER=mock`
- Real provider: `MTG_SCANNER_RECOGNIZER_PROVIDER=openai`
- Required when using `openai`: `OPENAI_API_KEY`, `MTG_SCANNER_OPENAI_MODEL`
- Optional when using `openai`: `OPENAI_BASE_URL`, `MTG_SCANNER_ARTIFACTS_DIR`, `MTG_SCANNER_OPENAI_RESPONSE_MODE`, `MTG_SCANNER_OPENAI_TIMEOUT_SECONDS`
- General recognition settings: `MTG_SCANNER_ENABLE_MULTI_CARD`, `MTG_SCANNER_MAX_CONCURRENT_RECOGNITIONS`
- Response modes:
  - `json_schema` for OpenAI
  - `json_mode` for OpenAI-compatible JSON mode (for example Ollama)
  - `raw` for prompt-only JSON fallback (for example LM Studio)

## Evaluation harness
- Fixture images go in `samples/fixtures/`
- Expected outputs go in `samples/ground-truth/`
- Run evals with:
  - `PYTHONPATH=services/api python evals/run_eval.py`
- Latest results are written to `evals/results/latest.json`

See [services/api/.env.example](services/api/.env.example) for a concrete backend setup.

### Undoing card deletions

Card deletions in Results, collections, and decks can be restored with the toolbar's
**Undo Delete** button. Shake to Undo shows a confirmation naming the deleted card
or number of entries and their destination, when enabled in iOS Accessibility settings.
Undo applies only to the visible originating list, including when that list is empty.
Restored rows appear with their swipe actions closed.
Each list retains its latest deletion when you navigate away and return during the
same app session; another deletion in that list replaces it. Undo is unavailable on
Scanner, Settings, Library root, card details, and while a sheet or text editor is open.
It does not survive relaunch or restore deleted collections or decks.

### Correcting card identities

Open a card from Results, a collection, or a deck, then tap **Edit**. Use **Change Card** to search by name or **Change Printing** to select another edition. Choose the finish and tap **Save**. **Cancel** or dismissing the sheet discards the draft. Quantity stays unchanged. If the printing and finish already exist in the same collection or deck, confirm **Merge** to combine quantities, or cancel to keep editing. Results allows separate duplicate rows.

Scanned Results retain their own card scan across scans and app restarts. Details open on
**Artwork**; use the **Artwork / Scan** switch in details or the editor to compare the capture.
Tap the scan to pinch zoom and pan around the collector number, then tap **Close**.
Scans are JPEGs with a maximum long edge of 1,000 pixels, quality 85%, preserving the full
crop and aspect ratio without upscaling. Older results, manual additions, and unusable or
missing crops show artwork only and remain editable.
Full-image uploads also retain the detected crop when one detected region maps to
one recognized card; ambiguous results do not receive an assumed scan association.

Scans stay in Results: copies retain evidence on the original only, full moves remove it,
and partial moves keep it with the remaining result. Deletion Undo restores the result's scan.
Collections and decks never show scan controls.

Saving an identification or finish change (including Results foil shortcuts) queues a training
capture in the same local transaction. It includes the original recognition, previous and corrected
identifications, timestamp, event UUID, and scan JPEG. Cancel, unchanged saves, quantity changes,
and failed saves create no capture. Correction saving does not wait for upload. Pending captures
survive restarts and result deletion, retry after correction saves and app activation, and retain
the backend URL configured when each event was created. Acknowledged events leave the local outbox;
failed uploads remain queued until a later retry.

The feedback endpoint accepts JSON matching
[`recognition-feedback-request.schema.json`](packages/schemas/v1/recognition-feedback-request.schema.json)
and returns [`recognition-feedback-response.schema.json`](packages/schemas/v1/recognition-feedback-response.schema.json).
The `scan_jpeg` field contains base64 JPEG data. The backend stores `scan.jpg` and `metadata.json`
(original, previous, and corrected identification plus capture and server timestamps) under
`<artifacts-dir>/recognition-feedback/<event-uuid>/`. Complete events are published atomically;
duplicate submissions never overwrite the first event. Captures are retained independently of
Results with no automatic backend cleanup. Actual model training and a training-data management
interface are outside this feature.

### Importing CSV files

CSV imports automatically match printings using supplied set codes, collector numbers,
and Scryfall IDs. A matching set code takes precedence over the edition label, so
vendor names such as “Masterpiece Series: Mythic Edition” and “Mystery Booster/The List”
do not require manual selection. Without a set code, the edition must match the
database's set name or code. Conflicting identifiers and unsupported finishes still
require review.

Card information comes from the card data in the app. Ambiguous matches require
choosing a printing or skipping the row.

The import screen shows rows needing attention first.
**Included Cards** opens the complete matched list; **Skipped** opens excluded rows.
Tap a row to inspect its CSV values, choose a printing, or skip/include it.
**Skip All Unmatched** skips all problem rows, including invalid rows. **Undo**
in the Skipped row restores the latest skipped batch. Row details use original
CSV row numbers.

**Review Changes** becomes available after every included row has a matching
printing. On this next screen, choose **Add** to increase quantities or **Subtract**
to remove available copies of exact printings and finishes. Review quantity changes
and subtraction shortfalls before applying.
After saving, **Undo** restores the original quantities until you leave the review.
Repeating an operation applies its quantities again. At accessibility text sizes,
the review and apply actions scroll with the content.

### Copying and moving saved cards

In Results, collection detail, and deck detail, enter **Select** mode and tap
anywhere on a card row to select or deselect it. The selection circle and bulk
actions reflect the current selection.

Results, collections, decks, card context menus, VoiceOver actions, and saved-card
details offer separate **Copy…** and **Move…** actions. Choose a destination in the
compact task sheet, optionally open **Review Quantities** to adjust stacks, then
tap the fixed **Copy** or **Move** button to transfer. Quantities start at the full
available stack. The source collection or deck is excluded from destinations.
Newly named destinations remain drafts until the transfer succeeds; cancelling
or dismissing the sheet preserves the source and selection and creates no empty
list. If cards change before confirmation, the sheet shows an error; **Review
Quantities** refreshes availability and clamps the chosen quantities. If no source
cards remain, it closes without completing the transfer.

Copy leaves the source unchanged. Move leaves any remaining quantity in the
source and removes fully transferred rows. Matching printings and foil finishes
merge quantities in the destination. Cancel leaves cards and selection unchanged.
Unsaved card details continue to offer Add To.
