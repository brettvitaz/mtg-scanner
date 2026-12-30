# Debug-only offline Station recognition spike

Brett approved a separate linked worktree and the proposed debug-only integration. This worktree starts at cached origin/main 0ad1b14 (fetch could not resolve GitHub). Do not copy dirty changes, alter capture/crop, install on a phone, or ship this behavior.

- Default-off Diagnostics toggle: **Offline Station Recognition**. Table and imported photos keep the existing route. Capture-time mode is retained by the recognition job, including during retries.
- Station capture keeps its existing JPEG crop; a failed crop in offline mode becomes an unresolved review item with the available image instead of being uploaded. Local errors similarly become unresolved results. Only the existing Results list receives picked identities and evidence. No foil or physical variant claim.
- Use the audited frozen CoreML/reference bundle staged locally, never new catalog data, example captures or derived fixture data. Keep bulky resources ignored and omit them from Release.
- Verification: isolated worktree build, toggle preference/default tests, actual queue dispatch and evidence persistence, engine controls, lint and Release build checks. Device accuracy, performance and battery testing are outside this spike.

## Run locally

In this worktree, the pinned assets have been staged. To reproduce from an
unstaged checkout on the same Mac (requires the local audited research workspace
and Xcode), run:

```sh
python3 scripts/stage-offline-recognition.py ~/Development/mtg-recognition-spike
open apps/ios/MTGScanner.xcworkspace
```

The staging command refuses to overwrite an existing stage. It never downloads
anything. The stage contains about 591 MB of model, vectors and metadata, plus
the ignored arm64 device/simulator decoder XCFramework. No scan photos or
derived query fixtures are packaged. Start a fresh Xcode build after staging,
using Debug and an arm64 simulator or device build destination. A clean checkout
can still build without staging; opting in there produces an unresolved result
rather than contacting the server. No signing or device provisioning is
configured by this spike.

In Debug, use **Settings > Diagnostics > Offline Station Recognition**. This
affects new Station captures only, including the Station shutter; Table and
photo imports still use the normal API. Turning it off restores the normal
path for new captures without changing jobs already queued. CoreML, vectors and
metadata load lazily on first local recognition and stay cached for the queue's
lifetime. Results retain the Station JPEG, or the source frame when cropping
produced nothing. Recognition guesses are review candidates; a local failure
becomes an Unknown result, not an upload. The captured image remains visible in
Results editing. Offline results cannot enqueue correction-feedback uploads;
the existing printings search/price features were not rewritten for offline use.
The Results storage model still uses the legacy Bool, but offline detail labels
mark guesses and finish as review-only. Verify finish and exact printing before
adding to a list.

## Boundaries

Reference assets come from the audited integrated native run, not from the
refreshed catalog. CPU-only FP32 CoreML and per-card retrieval remain
experimental; strict per-card score parity did not pass in Mac research.
Live OCR fallback uses a freshly generated title/footer crop, not cached
fixture ROI PNG files. This path has not been evaluated for population accuracy,
live-camera performance, sustained heat, battery use or device-specific
behavior. No foil, promo, or List classifier is added.

## Verified evidence

- Baseline Debug simulator build and lint passed before app edits. A test build
  against the unmodified implementation failed on the absent test interfaces.
- Debug simulator builds passed both without and with staged assets. The staged
  arm64 simulator bundle has the frozen artifacts; the unsigned arm64 iOS
  device build also passed without deployment.
- A staged Release simulator build passed. Its bundle has no offline resource
  directory, offline toggle label, engine or decoder symbols.
- Final staged focused app tests: 47 passed, including Station capture lifecycle,
  unchanged remote queue routes, no offline image fallback/feedback and engine
  controls. The Settings UI test passed for initial off, opt-in and relaunch
  persistence; both attached screenshots were inspected.
- Staged app-hosted smoke: one synthetic JPEG traversed the actual decoder,
  CoreML, frozen retrieval, Vision and selection. No real card, camera, timing
  or accuracy claim follows from this test.
- SwiftLint: zero violations. Backend regression: 251 tests passed with one
  warning using the existing local development dependency environment.
- Local logs and result bundles are under the ignored `tmp/offline-*` paths.
  Changes remain in this worktree for manual review; no pushes or installs.

### Final review-label verification

On reconnection, the final local-guess/finish-review marker patch passed all 47
focused arm64 simulator tests (zero failures), staged simulator Debug and
Release builds, and the unsigned generic iOS Debug build. Release bundle
inspection confirmed that the offline assets, toggle label and evidence marker
are absent. Final SwiftLint and diff checks passed. Evidence is recorded in
`tmp/offline-review-final-*.log` and `tmp/offline-review-final-tests.xcresult`.
The earlier Settings UI and synthetic end-to-end smoke were not repeated for
this detail-label-only patch. No physical device installation or run.
