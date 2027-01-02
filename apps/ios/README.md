# iOS App

SwiftUI iPhone app of the MTG scanner.

The app captures, crops and recognizes cards on the phone and needs no server.

## Run it
1. Stage the card data as described in the [main README](../../README.md). Without it a Debug
   build still runs, but recognizes nothing.
2. Open the workspace:
   ```bash
   open apps/ios/MTGScanner.xcworkspace
   ```
3. Run the `MTGScanner` scheme in the simulator or on a device.

The simulator has no camera, so use the photo library there.

## CSV import for collections and decks

Open a collection or deck and choose **Import CSV** from its More options menu,
then select a CSV file. Empty collections and decks also have an **Import CSV**
button. Import supports CSV files exported by this app; it finds
card printings and their metadata in the card data inside the app.

Required headers are `title`, `edition`, `quantity`, and `foil`. Quantity must be a
positive whole number and foil must be `true` or `false`. Optional identity columns
are `set_code`, `collector_number`, and `scryfall_id`. Other export columns may be
present; metadata is populated from the chosen database printing. Headers may be
reordered, and additional columns are ignored. Files must use UTF-8 (an optional
BOM is supported). Quoted commas, escaped quotes, and multiline fields are supported.

`collector_number` may be absent or blank when title and edition identify exactly
one printing. The selected printing supplies the collector number. Numbers remain
strings, including suffixes and values such as `CSP-78`. If a supplied number or ID
conflicts with the other identity fields, or several printings match, choose a
printing in review or explicitly skip the row. Invalid quantities or foil values
must be corrected in the source CSV or skipped. Failed database lookups can be retried.

Nothing is added until every row is resolved or skipped and you tap **Import**.
Matching printings and foil states gain quantity, including repeated CSV rows;
foil and nonfoil copies remain separate. Existing card metadata is preserved.
Re-importing the same file adds its quantities again. A failed save restores the
destination's pre-import cards, quantities, and modification timestamp.
