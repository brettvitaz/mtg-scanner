# Testing Rules

## Test quality
- Every behavior change needs a test that fails if that behavior breaks. For purely visual behavior, use a snapshot route (see `apps/ios/AGENTS.md`).
- Tests must exercise real code paths — no tests that only verify mocks or hardcoded values.
- A test must fail if the implementation is broken. Ask: "If I deleted the implementation body, would this test fail?"
- Do not write tests that test language features rather than your logic.
- Put logic that a test must reach in a model, view model, or service, not in a SwiftUI view body or view modifier. The view calls it; the test calls the same method.
- When a view must wire dependencies together (for example on appear), make those dependencies injectable through the view's initializer with production defaults, then host the view in a test and assert the wiring. "Needs a UI test" is rarely true.
- Check that the code under test can actually change the result. A test of "stopping does not clear X" proves nothing if the stop code has no access to X.
- When a test waits for async work, poll for the expected condition with a limit, then fail with a message (see `waitForCapture` in `AutoScanCaptureLifecycleTests.swift`). Do not wait a fixed time and hope the work finished.

## What to test
- Given specific inputs, verify specific outputs (value-based assertions).
- Edge cases: empty input, boundary values, nil/optional paths, zero-size inputs.
- Error conditions: invalid inputs should not crash; verify defined behavior.
- For detection/recognition: test with real sample images from `samples/test/` when possible.

## Python (pytest)
- Tests live in `services/api/tests/`. Run them with `make api-test` or `pytest services/api/tests/`.
- Use `FastAPI.TestClient` for endpoint tests.
- Use `monkeypatch` for environment variable overrides.
- Use `tmp_path` for isolated file system operations.
- Tests must not require network access or API credentials — use the mock provider.
- Schema validation: `test_schema_examples.py` validates examples with jsonschema `Draft202012Validator`.
- Fixtures go in `conftest.py` for shared state.

## Swift (XCTest)
- `final class <Feature>Tests: XCTestCase` naming pattern.
- Descriptive test method names: `test<Feature>_<scenario>_<expected>` or plain descriptive names.
- Use `XCTAssertEqual(_:_:accuracy:)` for floating-point comparisons.
- Use `XCTUnwrap` for required optional values; test files must pass SwiftLint.
- MARK sections to organize test groups within a file.

## iOS interactive verification
- Interactive changes require relevant UI workflows (`make ios-ui-test`) alongside logic tests (`make ios-test`) and screenshot inspection. These checks complement each other.
- Use production views and controls, stable accessibility identifiers, and bounded condition waits. Add a workflow when existing coverage cannot exercise the changed interaction; the initial workflow covers only card finish edit/save/relaunch.
- UI tests use a unique run UUID, isolated disk storage and preferences, and explicit fresh/resume modes. Resume must not reseed. Intercept network requests locally; unexpected requests must fail visibly.
- Preserve Xcode result bundles and diagnostic screenshots on failure. Inspect the named successful workflow screenshots too. Report commands, exit status, artifact paths, and anything unverified. See `apps/ios/AGENTS.md` for destination/filter overrides and fixture lifecycle.

## Which iOS tests to run
Run the tests that cover the change, not the full set. The full set runs once before each phone build, on both iOS versions, with `make ios-test-all`. It builds once, runs everything at the same time on up to two existing iPhone simulators for each version, and takes about five minutes on an M5 Mac with two. It never creates or erases simulators. To stop it early, press Ctrl-C or end the `make` process, and it stops its tests and simulators first. Do not run anything else heavy meanwhile: tests time out on an overloaded Mac.
`make ios-test` runs the unit tests, so run it for any Swift change. It leaves out the photo tests, which take longer than all others together, unless something they depend on differs from `origin/main`: card detection, cropping, the card model, the sample photos, or the tests themselves with their helpers. It says so when it skips them. `IOS_PHOTO_TESTS=1` always runs them, and `make ios-test-all` does too. If a new file affects how cards are found or cropped in photos, add it to the list in `scripts/ios_photo_tests.py`. On an M5 Mac, the run takes about 40 seconds, and about three minutes with the photo tests. For some of the tests, add `IOS_TEST_FILTER='MTGScannerKitTests/<class>'` (several with spaces between, and `/<test>` for one test). A name that does not exist stops the run. Plain `xcodebuild` runs nothing for such a name and still reports success. For the interface tests, choose from this table and pass each one as `make ios-ui-test IOS_UI_TEST_FILTER=MTGScannerUITests/<class>`.

| Changed code | Also run |
|---|---|
| `Features/Scan`, `Features/AutoScan`, camera, zoom, tab bar | `CaptureControlsTests` and `CaptureZoomTests` (about a minute each; add `/<test>` for one control), and `MTGScannerTests` (command below) |
| Price filter page or price fields | `PriceFilterNavigationTests`, and `MTGScannerTests` (command below) |
| Confidence filter | `ConfidenceFilterTests` |
| Verify page, card marks in lists | `VerifyModeTests` and `VerifyBackSwipeTests` |
| Card details, card editor, closing an import, Settings, saved storage | `CardFinishTests` and `CardDetailTabsTests` |
| Card Kingdom sending | `CardKingdomSendTests` |
| List selection | `SelectModeTests` and `CardKingdomSendTests` |
| On-phone recognition (`Services/Offline`) | `MTGScannerTests`. `OfflineRecognitionBundleTests` in it is skipped unless the recognizer files are staged (`scripts/stage-offline-recognition.py`) |
| Other services, models, or view models with no screen change | None |
| Tests, docs, or backend only | The changed tests; no interface tests for docs or backend |

`MTGScannerTests` holds the price-field, zoom-action, and offline recognition bundle tests, which need the app. `make ios-test` does not run them. They take seconds after the build:

```bash
make ios-test IOS_TEST_SCHEME=MTGScanner IOS_TEST_FILTER=MTGScannerTests \
  IOS_TEST_DESTINATION='platform=iOS Simulator,name=iPhone 17,OS=26.5'
```

The simulator can't use the Mac's Neural Engine, so the card model is about nine times slower there. The make targets for unit tests therefore run it on the Mac through `scripts/with-card-model.sh`, and `MacCardModelTests` checks that both see the same cards. If you must call `xcodebuild` yourself, put that script in front, and do not add `-parallel-testing-enabled NO` for unit tests. On an M5 Mac, all unit tests took 18 minutes without the script and one at a time (on a branch with about 45 more tests), 6 minutes with the script but still one at a time, and just over 2 minutes with the make target, which uses the script and runs them in parallel. Without the script, for example in Xcode, the same tests run the model in the simulator.

A reviewer who has the author's results for the same commit need not repeat them. Run a test again only to check a doubt.
In interface tests, open a preview route with `showFixture` (`XCTestCase+Fixture.swift`). It switches routes inside one running app, because launching the app takes longer than most checks. A test that launches the app itself must terminate it in a teardown block.
The app is ready sooner than after a launch, so before checking that something is absent, wait for what appears with it, or `settle()`.
In interface tests, wait with `waitUntil` (`XCUIElement+FastWait.swift`). It looks at once, so call `settle()` first when the screen shows the expected value before the work behind it is done, as after a tap on a zoom button. `XCTNSPredicateExpectation` and `waitForExistence` take at least a second for every check.

## Regression tests
- When fixing a bug in detection or cropping, add a regression test with the failing input.
- Sample images for regression live in `samples/test/`.
- Backend regression tests in `services/api/tests/test_multi_card.py` verify card counts on real images.
