SHELL := /bin/bash
XCODE_BUILD_SERVER ?= $(shell command -v xcode-build-server 2>/dev/null)
IOS_SOURCEKIT_PACKAGE_DIR := apps/ios/MTGScannerKit
IOS_SOURCEKIT_RESULT_BUNDLE := tmp/ios-build-result.xcresult
IOS_TEST_SIMULATOR_ID ?= $(shell xcrun simctl list devices available | awk -F '[()]' '/iPhone/ && $$2 ~ /^[0-9A-F-]+$$/ { print $$2; exit }')
IOS_UI_TEST_DESTINATION ?= platform=iOS Simulator,name=iPhone 16,OS=18.6
IOS_UI_TEST_FILTER ?= MTGScannerUITests
IOS_UI_TEST_RESULT_BUNDLE ?= tmp/ios-ui-tests-$(shell date +%Y%m%d-%H%M%S)-$(shell uuidgen).xcresult
IOS_TEST_SCHEME ?= MTGScannerKitTests
IOS_TEST_DESTINATION ?= id=$(IOS_TEST_SIMULATOR_ID)
# Optional: tests to run, separated by spaces, such as MTGScannerKitTests/SplitCardCropTests, and a build folder.
IOS_TEST_FILTER ?=
IOS_TEST_DERIVED_DATA ?=
ios_test_options = $(patsubst %,-only-testing:'%',$(IOS_TEST_FILTER)) \
	$(if $(IOS_TEST_DERIVED_DATA),-derivedDataPath '$(IOS_TEST_DERIVED_DATA)') $(photo_test_options)
# The photo tests are left out unless card detection or cropping changed since main. Set to 1 to always run them.
IOS_PHOTO_TESTS ?=
find_photo_test_options = $(eval photo_test_options := $(if $(IOS_PHOTO_TESTS)$(IOS_TEST_FILTER)$(filter-out \
	MTGScannerKitTests,$(IOS_TEST_SCHEME)),,$(shell python3 scripts/ios_photo_tests.py)))
note_photo_tests = $(if $(photo_test_options),@echo 'Photo tests SKIPPED: card detection and cropping are the same \
	as on main. To run them too: make $@ IOS_PHOTO_TESTS=1')
# xcodebuild reports success when a filter matches nothing.
check_ios_test_filter = @python3 scripts/check_ios_test_filter.py $(patsubst %,'%',$(1))
IOS_TEST_CURRENT_DEVICE ?= iPhone 17
IOS_TEST_CURRENT_DESTINATION ?= platform=iOS Simulator,OS=26.5,name=$(IOS_TEST_CURRENT_DEVICE)
IOS_TEST_TABLET_DEVICE ?= iPad Air 11-inch (M4)
IOS_TEST_TABLET_DESTINATION ?= platform=iOS Simulator,OS=26.5,name=$(IOS_TEST_TABLET_DEVICE)

.PHONY: bootstrap api-bootstrap api-setup api-clean api-run api-tmux api-test api-lint api-security api-update-mtgjson api-import-ck-prices api-update-pricing api-eval ios-build ios-test ios-ui-test ios-test-all ios-test-current ios-test-tablet ios-test-matrix ios-lint ios-snapshot ios-snapshot-all lint security tree

bootstrap: api-bootstrap

api-bootstrap:
	./scripts/bootstrap-api.sh

api-run:
	./scripts/run-api.sh

api-tmux:
	./scripts/tmux-api-run.sh

api-setup: api-bootstrap api-import-ck-prices api-update-mtgjson api-update-pricing

api-clean:
	rm -f services/api/data/ck_prices/ck_prices.sqlite
	rm -f services/api/data/mtgjson/mtgjson.sqlite
	rm -f services/api/data/pricing/model_prices.json
	rm -f services/api/data/mtgjson/manifest.json

api-test:
	./scripts/test-api.sh

api-lint:
	./scripts/lint-api.sh

api-eval:
	./scripts/run-evals.sh $(EVAL_ARGS)

ios-build:
	@if [ -n "$(XCODE_BUILD_SERVER)" ]; then \
	  (cd $(IOS_SOURCEKIT_PACKAGE_DIR) && "$(XCODE_BUILD_SERVER)" config -workspace ../MTGScanner.xcworkspace -scheme MTGScanner); \
	fi
	rm -rf $(IOS_SOURCEKIT_RESULT_BUNDLE)
	xcodebuild -workspace apps/ios/MTGScanner.xcworkspace -scheme MTGScanner \
	  -sdk iphonesimulator -configuration Debug \
	  -resultBundlePath $(IOS_SOURCEKIT_RESULT_BUNDLE) build

ios-test:
	$(find_photo_test_options)
	$(call check_ios_test_filter,$(IOS_TEST_FILTER))
	$(note_photo_tests)
	./scripts/with-card-model.sh xcodebuild test \
	  -workspace apps/ios/MTGScanner.xcworkspace -scheme $(IOS_TEST_SCHEME) \
	  -destination '$(IOS_TEST_DESTINATION)' $(ios_test_options) \
	  ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO
	$(note_photo_tests)

ios-ui-test:
	$(call check_ios_test_filter,$(IOS_UI_TEST_FILTER))
	xcodebuild test \
	  -workspace apps/ios/MTGScanner.xcworkspace -scheme MTGScannerUITests \
	  -destination '$(IOS_UI_TEST_DESTINATION)' \
	  $(patsubst %,-only-testing:'%',$(IOS_UI_TEST_FILTER)) \
	  -resultBundlePath '$(IOS_UI_TEST_RESULT_BUNDLE)' \
	  -parallel-testing-enabled NO \
	  ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO

ios-test-all:
	./scripts/with-card-model.sh ./scripts/test-ios-all.sh

ios-test-current:
	$(find_photo_test_options)
	$(call check_ios_test_filter,$(IOS_TEST_FILTER))
	$(note_photo_tests)
	./scripts/with-card-model.sh xcodebuild test \
	  -workspace apps/ios/MTGScanner.xcworkspace -scheme $(IOS_TEST_SCHEME) \
	  -destination '$(IOS_TEST_CURRENT_DESTINATION)' $(ios_test_options) \
	  ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO
	$(note_photo_tests)

ios-test-tablet:
	$(find_photo_test_options)
	$(call check_ios_test_filter,$(IOS_TEST_FILTER))
	$(note_photo_tests)
	./scripts/with-card-model.sh xcodebuild test \
	  -workspace apps/ios/MTGScanner.xcworkspace -scheme $(IOS_TEST_SCHEME) \
	  -destination '$(IOS_TEST_TABLET_DESTINATION)' $(ios_test_options) \
	  ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO
	$(note_photo_tests)

ios-test-matrix: ios-test ios-test-current ios-test-tablet

ios-lint:
	./scripts/lint-ios.sh

IOS_SNAPSHOT_ROUTES ?= settings scan results csv-import collection-empty deck-empty card-detail card-edit \
	pricing-results pricing-collection pricing-deck pricing-large pricing-filter copy-move card-row-preview card-row-list \
	copy-cards move-cards transfer-destinations transfer-destinations-empty transfer-quantities transfer-error \
	pricing-filter-editing pricing-filter-invalid send-card-kingdom confidence-filter confidence-results verify verify-results verify-printings verify-summary foil-marks \
	selection-results selection-collection selection-deck \
	undo-results undo-collection undo-deck undo-empty undo-bulk undo-navigation \
	list-operation list-subtract list-add-delete list-operation-complete csv-subtract \
	list-deleted-collection list-deleted-deck \
	csv-import-undo csv-import-ready csv-import-skipped csv-import-loading csv-import-error \
	csv-import-empty csv-import-large csv-import-detail \
	scan-count-zero scan-count-new scan-count-overflow scan-count-navigation \
	result-scan-artwork result-scan-image result-scan-zoom result-scan-edit result-scan-missing \
	collection-scan-excluded deck-scan-excluded \
	capture-table-binder capture-station-ready capture-station-preparing capture-station-settling \
	capture-station-capturing capture-station-stopped capture-station-error \
	capture-station-paused capture-recognition-foil capture-recognition-disabled \
	capture-recognition-stack capture-recognition-processing capture-recognition-problem \
	capture-zoom-menu capture-brightness capture-brightness-adjusted \
	capture-zoom-open capture-zoom-pinch-low capture-zoom-pinch-high capture-zoom-pinch-edge \
	capture-zoom-pinch-upper capture-zoom-transition capture-station-zoom-transition \
	capture-station-brightness

ios-snapshot: ios-build
	ROUTE=$${ROUTE:-settings} ./scripts/ios-screenshot.sh "$${ROUTE:-settings}"

ios-snapshot-all: ios-build
	set -e; for route in $(IOS_SNAPSHOT_ROUTES); do ROUTE=$$route ./scripts/ios-screenshot.sh "$$route"; done

api-update-mtgjson:
	PYTHONPATH=services/api .venv/bin/python scripts/update_mtgjson.py

api-import-ck-prices:
	PYTHONPATH=services/api .venv/bin/python scripts/import_ck_prices.py

api-update-pricing:
	PYTHONPATH=services/api .venv/bin/python scripts/update_llm_pricing.py

api-security:
	./scripts/security-api.sh

lint: api-lint ios-lint

security: api-security

tree:
	@find . -maxdepth 3 -type f | sort
