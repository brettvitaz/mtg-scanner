# ADR 0007: Automatic fixed close-up lens and continuous focus for Auto Scan

The capture UI now calls Auto Scan **Station** and Normal Scan **Table**. The
lens, focus, processing preset, and still-photo quality decisions below remain authoritative.

## Status

Accepted. Since 2026-12-31, Table uses the main lens and only Station uses the close-up lens; see
[the last section](#one-lens-per-mode-2026-12-31). That replaces every statement below that both modes share a lens. User testing confirmed that Close-up produces sharper growing-stack images;
throughput and full stack-height acceptance still require physical stand verification.

## Context

A mounted phone scans cards fed into a cavity. As the stack rises, the card plane moves
closer to the camera. Supplied iPhone 17 Pro image pairs show a sharper lower card and a
softer upper card using the main lens. Subsequent user testing confirmed that Close-up
improves sharpness. A camera setting adds work to this flow, and waiting for another
one-shot focus/exposure pass at the shutter slows scanning without overcoming lens limits.

## Decision

- Auto Scan selects the autofocus-capable physical ultra-wide camera when it supports
  the existing 1080p video/photo pipeline; otherwise it uses the physical wide camera.
  Keep that lens fixed for the shared Table/Station session. Both modes use this policy (replaced in 2026-12). No camera
  setting or model-specific branch is exposed, and the former camera preference is ignored.
- Target detected cards in native top-left YOLO coordinates. Ignore target jitter within
  0.02 normalized units to avoid restarting focus unnecessarily.
- Keep focus and exposure continuous. Observe focus adjustments and track idle periods on
  camera frames while the existing card-settling delay runs. Do not restart one-shot focus
  or exposure when the shutter is requested.
- Reuse prepared focus immediately when ready (100 ms since target change, 50 ms idle).
  If focus adjustment is ongoing, wait at most 0.5 seconds after the capture request, then
  capture with continuous autofocus active. Exposure adjustment does not block capture.
  Adjustment flags do not prove optical sharpness.
- Share one root-owned camera session across capture modes. Ownership-tag frame delivery,
  navigation stops and shutdown so an outgoing controller cannot stop the incoming one.
  Restore each mode’s saved actual zoom and reset calibration on activation; preserve
  accepted photos and queued recognition.
  Reapply exposure and supported torch controls at session start, skipping unchanged updates.

## Consequences

Auto Scan handles the stand without asking users to select a lens, and focus work overlaps
the existing settling delay. Resolution, photo quality prioritization, recognition contracts,
and cropping stay unchanged. Selected lens and minimum focus distance are logged for
hardware diagnosis. Phones without a close-up lens may need a lower stack limit.

Validate low, middle, and maximum stacks and continuous feeding on the physical stand.
Check crop completeness, ultra-wide framing, illumination, and elapsed scan time.

## Follow-up: continuous adjustment must not block scanning

Physical testing repeatedly reached the focus timeout. The original gate included exposure
adjustment and cancelled capture when either adjustment persisted. Exposure is independent
of focus, and this strict gate prevented scanning. The bounded wait is now advisory: it
captures at its deadline rather than requiring manual retry. Autofocus remains continuous,
and deadline fallback is logged. This trades guaranteed idle status for forward progress;
physical image sharpness still needs validation.

## Physical acceptance check

Capture success alone cannot verify focus settling: the deadline path intentionally
returns a normal photo. Persistent `CameraFocus` logs distinguish `Focus settled`
from `Focus deadline fallback` for each capture, including extra wait, age of the
configured target, target point, physical lens, lens position, focus mode, and separate
focus/exposure adjustment flags. Configuration lock errors are logged and surfaced as
capture failures. Missing prepared state is a failure, never a deadline fallback;
failed initial configuration can be retried at the same point.

1. Connect the physical iPhone to macOS Console, select the device, start streaming,
   and filter by subsystem `com.mtgscanner` and category `CameraFocus`.
2. With the usual stand and lighting, scan ten cards each at low, middle, and maximum
   usable stack heights. Repeat with continuous feeding and manual stationary captures.
   In a Debug build, enable Settings → Save Raw Captures to Photos to preserve full
   camera images. Keep card order and save the logs with the resulting images to
   compare each batch.
3. Count settled captures, deadline fallbacks, and configuration failures separately.
   Report fallback rate and wait durations per height. A batch dominated by fallbacks
   does not demonstrate reliable settling, even if recognition succeeds.
4. Inspect the full photo and crop at native resolution: readable title, collector
   number and small print, complete card edges, motion blur, glare, and crop completeness.
   Record recognition accuracy and elapsed scan time alongside image usability.
5. Check that exposure-only adjustment does not extend the focus wait, and that a
   stopped/restarted session and centered targets continue to capture successfully.

Simulator tests cover settling decisions, configuration failure/retry, and failure
propagation to Auto Scan without uploading an image. They cannot establish lens focus
or physical sharpness. A settled log reports an idle autofocus window before requesting
the photo, not measured optical sharpness at exposure time. Judge usable scans by the
saved images; perfect images are not an acceptance requirement. If fallbacks remain
frequent, use their focus/exposure flags and stack heights to diagnose the remaining
problem rather than treating improved recognition as proof of settling.

Apple documents separate [focus adjustment](https://developer.apple.com/documentation/avfoundation/avcapturedevice/isadjustingfocus)
and [exposure adjustment](https://developer.apple.com/documentation/avfoundation/avcapturedevice/isadjustingexposure)
flags. Neither is an image sharpness measurement.

## Capture correction: common physical policy (2026-10-18)

The user explicitly required the same lens in both modes. Both now use the established
close-focus automatic policy above, including the same wide fallback; a single
RootTabView-owned CameraSessionManager keeps its configured physical input across tabs.
The earlier separate Table/Station selection and hardware-based implementation deferral
are superseded. Physical image quality remains an acceptance check, not a reason to
leave different policies implemented.

Presets use AVCaptureDevice's native zoom ramp. Its rate is logarithmic (powers of two
per second), so equal outward/return ratios use equal rates. Direct pinch interrupts at
the instantaneous actual factor. Configuration stays on the session queue; generation
and owner checks discard obsolete work. Assignment of the instantaneous zoom stops a
ramp immediately before direct pinch or manual capture. These choices follow Apple's
[zoom factor](https://developer.apple.com/documentation/avfoundation/avcapturedevice/videozoomfactor)
and [ramp API](https://developer.apple.com/documentation/avfoundation/avcapturedevice/ramp(tovideozoomfactor:withrate:)) documentation.

Production-wiring tests cover shared session identity, both capability profiles, mode
return synchronization, old-owner shutdown rejection, native progress/interruption and
logarithmic rate symmetry. Device checks above still establish framing, sharpness and
motion quality separately.

## Preview lifecycle repair and transient zoom suspension

A shared session alone did not share preview ownership: each tab created its own
AVCaptureVideoPreviewLayer and requested navigation stop/start. The lifecycle repair
uses one manager-owned layer, attached only by the appearing controller; offscreen
layout cannot resize it. Root capture/scene visibility keeps the session running across
capture tabs and requests a safe stop elsewhere. The lens policy stays common.

The latest user instruction supersedes 1× navigation resets and explicit Start after
zoom. Each capture mode restores its saved magnification. Zoom suspends Station events
and settling while leaving activity started; the old tracking generation is invalidated
and a fresh baseline is established automatically when movement ends. Accepted photos
still prevent zoom from starting. Navigation and explicit Stop retain their semantics.

Preview-only Station reframing is a separate design question for the user’s iPhone 17 Pro.
Do not shift sensor-space detection/crop coordinates or alter full captured photos to
compensate for a mount-specific low card position.

## Scene interruption coordination (PR #139 review correction)

Root scene visibility suspends the capture model before stopping the camera.
An inactive/background Station retains started activity as Paused, cancels
unaccepted settlement and invalidates its tracking generation. Accepted photo/crop
work and recognition survive. Foreground activation resets the reference and
requires existing warmup samples before Ready; explicit Stop/navigation still stop.
This closes the reviewed path where a live settle timer requested a stopped camera
and left a persistent unavailable-photo failure. Hosted production-wiring tests
cover the deadline, stale readiness, accepted work and Stop/navigation; native
workflow evidence and physical acceptance remain separate. See L5 in the
[canonical capture contract](../plans/capture-rework.md).

## One lens per mode (2026-12-31)

Table now takes photos with the main (wide) lens. Station keeps the close-up policy above. This replaces the
requirement of 2026-10-18 that both modes use the same lens.

**Why.** Table photographs whole binder pages. To avoid shadows, users held the phone farther away and zoomed
to 2×, which only enlarges the middle of the ultra-wide picture. On an iPhone Duo, with the same page of nine
foil cards:

| Lens | Photos | Card names read |
|---|---|---|
| Main, 27 mm | 3 | 27 of 27 |
| Ultra-wide, zoomed to 27 mm | 1 | 0 of 9 |

This is a small test on one phone. The one ultra-wide photo may have been worse than usual. The main lens still
gave the right printing for only 3 of the 27 cards.

**How.**

- `AutoScanCamera(for:)` is the only place that decides which lens a mode uses.
- `CameraSessionManager.configure(camera:)` replaces the lens in the shared session when the other mode appears.
  It waits for a photo that is being taken, and capture waits until the new lens runs with its zoom.
  While an earlier photo is still being processed, the new lens shows its real zoom. Capture waits until the
  saved one is back.
- A lens that replaces another starts at its widest view. The mode then restores its own saved zoom.
- Zoom counts from each lens's widest view, so 1× in Table shows about the same as 2× in Station.
  Without a close-up lens, both modes use the main one and switching changes nothing.
- Photos from the main lens are limited to about 13 MP, because finding the cards in a 48 MP photo takes over
  1 GB of memory. This follows the lens, so Station gets the smaller photos too on phones without a
  close-up lens.
- If a lens can't be opened, the app doesn't keep the other mode's lens. Capture stays off, and the app tries
  again when it returns to the foreground or a capture screen opens.
- The main lens can't focus as close: 150 mm on the iPhone Duo, against 20 mm for the ultra-wide.

**Station without a close-up lens.** These phones use the main lens in Station. At the reference distances of
125–175 mm, its 16:9 picture is about 94–131 mm wide on the short side, so a 63 × 88 mm card fits. Focus sets the
limit: a phone that focuses from 150 mm needs the top card about 25 mm farther away than the closest reference
distance, and one that focuses from 200 mm about 75 mm. These figures are calculated, not measured on such a phone.
One gap remains: `StationCardSearch` sets its smallest card size for the close-up lens. At 1× on the main lens the
station's floor hole looks about twice as wide, so it can pass for a card.

**Open for a single scan view.** The two modes may later become one view. These questions are not decided:

- Which lens does the view start on, and what makes it switch: the user, the distance, or the task?
- What happens to the zoom on a switch? The same number shows another framing on the other lens.
- Between 20 mm and 150 mm only the ultra-wide can focus. Should the view switch by itself when a card comes
  that close?
- A switch interrupts the live picture for a moment. Are the live outlines cleared or kept until the new lens
  delivers frames, and does Station's learned background have to start over?
