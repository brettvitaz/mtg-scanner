# On-phone card recognition

> Since January 1, 2027, this is the app's only recognizer, in Debug and Release. There is no switch, and no
> request goes to the recognition API. A Release build fails without the staged files; a Debug build only warns.
> Notes below about the Diagnostics toggle or about keeping it out of Release describe earlier states.

## Current design (December 29, 2026)

Brett asked on December 29, 2026 for local recognition on the phone that identifies
the exact printing of all but the hardest cards. This section supersedes the earlier
spike's "never new catalog data" limit and its name and footer rules. Brett approved
installing the debug build on their iPhone for this test on December 29, 2026.

1. CLIP image search over 105,526 English paper printings (106,985 reference images).
   The earlier index lacked about 9,000 reference images.
2. Vision reads the whole card, an enlarged title and an enlarged footer.
3. `OfflineChooser` picks the name from fuzzy title matches and image similarity, then
   scores every printing of that name on image similarity, set code, collector number,
   copyright year and artist. Partial or misread text still counts.
4. When the chosen printing has a List twin, `OfflineListMark` looks for the planeswalker
   mark in the lower left corner. If the crop cuts that corner off, the result is unsure.
5. A result is certain only when the evidence clearly separates one printing. Otherwise the
   card is saved with `isPrintingUncertain`, which shows as uncertain until someone accepts or edits it.

Comparing set symbols with aligned reference images was tried and left out. It decided
1 of 600 cards and would have needed reference images on the phone.

### Measured on a Mac, with saved Station scans

Claude judged every disagreement with the saved API answers by eye, with the pick visible,
so not blind. The rules were tuned on 1,200 other scans.

| 600 scans not used for tuning | Exact printing right | Confident | Confident but wrong |
| --- | --- | --- | --- |
| Earlier rules and index | 504 | not reported | not reported |
| Current app code | 587 | 553 | 0 |

- Four scans were badly framed, one was a Pokémon card and one was an empty tray.
- The List check was simplified after its first version had been scored on these 600 scans.
  Its threshold came only from the 1,200, but this is no longer a fully unseen result.
- The Swift code and the Python reference picked the same printing on all 1,800 scans.
- Median time per card on the Mac was about 0.5 seconds, nearly all of it reading text.

### Phone test

Build Debug with `SWIFT_OPTIMIZATION_LEVEL=-O`, because unoptimized Swift would make the
timing meaningless. With the toggle on, each Station scan is written to
`Documents/OfflineRecognitionRuns` in the app's container as a JPEG and a JSON file with the
pick, the evidence, the text and the seconds spent in each stage. Nothing is uploaded.

Results of Brett's test on an iPhone Duo, December 29, 2026: 104 scans, each compared by eye
with the reference image of its pick (pick visible, so not blind).

| Group | Scans | Exact printing right |
| --- | --- | --- |
| English Magic cards, landed properly | 96 | 93 |
| of those, 3rd, 4th and 5th Edition | 20 | 19 |
| Cards in other languages (not in the index) | 4 | 0; the name was right on 3 |
| Card lying over another one | 3 | 1 |
| Novelty token that is not in the catalog | 1 | 0 |

- 83 scans were confident and one of those was wrong: a Spanish Inferno with a black border,
  shown as the English white-bordered 4th Edition card. The 3 English misses were all unsure.
- Median time was 0.29 seconds per card, the slowest 0.37, and the first card 2.0.
- The thermal state was "fair" from the first scan to the last, over 22 minutes. Battery use
  was not measured.

### Changes after the phone test

- **Card lying over another one:** `OfflineLanding` drops the picture without a message,
  because the station takes another one when the card is nudged. The run log still keeps it. A scan is skipped when a second card title shows below the first, or when
  the title starts unusually far right on an unsure, poorly matching scan. On 1,904 saved scans
  it skipped 8 of the 9 known cases and no properly landed card. It missed one card lying
  sideways. The limits were set on these same scans.
- **Finish:** from M15 on, a star beside the set code marks a foil. Vision read it as a star on
  112 older scans and all 7 star cards from the phone test. By eye, 2 blurred stars passed for
  dots, and one false star was body text, which the set code check drops. A confident printing
  sold in only one finish also settles it. Otherwise the card is saved as non-foil: mostly
  older cards. Most old-frame foils from 1999 to 2003 show a shooting star instead; see "Old promo foils"
  below. Foils from 2003 to M15 carry no printed mark, so they are still saved wrongly.

- **False captures:** live frames reach the card model a quarter turn from upright, which hid many
  borderless and white-bordered cards and let the empty station pass. `StationCardSearch` now looks
  at the upright picture first, then the sideways one, and ignores boxes that are too small: under
  about 2.7% of the picture at 1x, rising to 6% at 1.5x and staying there. A fixed 6% missed most
  drops at 1x, where a card covers about 5.5%. Sideways is tried whenever no upright box also has a
  card's shape and position: a flat card's upright box can come out just too wide, which hid a card
  in 56 of 151 sampled frames of one station recording and now hides none. Shrinking 77 saved scans to their 1x size changed
  no recognized card or printing.
  An automatic photo without a card is dropped. The shutter button keeps every photo. On 300
  composites per frame style the card was found on 283 borderless (112 before), 298 white-bordered
  (224) and 300 black-bordered; none of 15 empty-station photos triggered.
- **Same card twice:** `OfflineSameScan` lines an automatic scan up with the last kept scan of the
  same name and compares fine detail on the card (at least 0.95) and in the band around its edge
  (at least 0.99). That band holds the outline and the cards underneath, so another copy differs.
  The limits come from 2,410 saved back-to-back pairs. A few pairs that look like neatly stacked
  copies reached 0.98, so the limit stays above them and some repeats are kept. On the 104
  phone scans it dropped one of two known repeats and no real copy (11 pairs, at most 0.71).
  A card nudged between two good pictures counts as a new card, unless the first one was tilted.
- **Lost uncertain marks:** opening the store with a build that lacks `isPrintingUncertain` erases every
  mark. Launching once with `--restore-uncertain-marks` sets them again from the run log.
- **Card pushed into place:** `OfflineFrame` compares an automatic scan with the last kept one of the
  same name. If the earlier picture is at least 15% larger, the card was tilted toward the camera, and
  a second copy can't lie flat over it. If a skin-colored area of at least 2% is gone, a finger was in
  the way. The queue then replaces the saved card without announcing it again, unless more than 10
  seconds passed, another card landed in between, the zoom changed or scanning was restarted, or the
  card was edited, filed or deleted. Zooming out makes a second copy look like the first one lying flatter. A sure
  printing outlives an unsure replacement. On 2,414 saved back-to-back pairs this picked 13 tilted
  cards and 2 with fingers, all confirmed by eye. Finger examples are few, so that limit needs more
  station use. Vision's hand pose request missed real fingers and found hands in the art.
  A tilted card that was read under another name still leaves an extra card.
- **Not in the card data:** an unsure result with image similarity under 0.75 claims no printing.
  With a readable title it is saved under that name for review. Without one, an automatic capture
  is dropped. Known cases: a novelty token at 0.67, empty stations at 0.66 and below, and a real
  French card at 0.79, which must stay above the limit.
- **Camera angle:** the preview and Table photos follow the camera's own rotation coordinator,
  because an unfolded phone's screen is not aligned with its camera. Station photos stay fixed to
  the phone body. Simulators have no folding phone, so this still needs a check on the device.
- **Table photos show what the preview shows:** the preview fills the screen and hides the edges of
  the camera picture. Unfolded, the picture's long side lies across the screen's short side, so about
  60% of a photo was never on screen, and cards were "found" there. `captureTablePhoto` now cuts the
  photo to the preview's shape first. This affects ordinary phones too: a current iPhone held upright
  loses about 18% of the photo's width, calculated from its screen shape and a 16:9 photo. A card keeps the same number of pixels. The debug raw capture
  still saves the whole photo, and Station and imported photos are not cut. On two of Brett's photos,
  each with three cards, the card model found 0 cards and 3 false ones in landscape before the cut,
  and all 3 cards and 1 false one after it. In portrait it found 1 card and 1 false one before, and
  both fully visible cards and nothing else after.

- **Name from the rules text:** when no title can be read clearly, `OfflineRulesIndex` compares every
  word read on the card with the rules text, types and name of each card, and adds that to the image
  evidence. Rare words count more and one wrong letter is tolerated. It never makes a printing sure on
  its own. Each run of up to 7 neighboring lines also counts alone, because flavor text hid good matches.
  On 40 dim foils cut from binder photos, names went from 24 to 31 right with the phone's own text (29
  without the runs of lines), and from 24 to 30 with text read again on a Mac. The 40 were also used to
  pick the weights, so expect less on other cards. On 1,800 older
  scans it gained 2 names and lost none, and no sure printing changed. Eight of the 40 had no legible
  text, and only one of those was named. The index takes about 0.9 seconds to build on a Mac, once per
  launch, when it is first needed. Contrast changes, enlarging and reading single color channels were
  tried and added little.
- **Confidence of an uncertain printing:** `OfflineChoice.printingConfidence` says how often saved scans
  with similar evidence had the right printing. It replaces a fixed 70% on screen. The steps come from how
  far the printing leads the next one (under 0.25, under 0.5, more): 20%, 60% and 90% when the title or
  printed code was read, and 15%, 50% and 75% when it wasn't. An unread name that leads by less than 0.5
  gets 5%, shown as "under 10%". On 163 uncertain scans with a known printing (1,200 older scans, 600
  others and 40 binder foils) the steps predict 78 right and 79 were. The steps were chosen with all of
  them in view, so they are not proven on unseen scans. They are too high for old promo foils: 8 predicted
  and 1 right of 40. The value never changes what counts as uncertain.
- **Cards named only by their rules text:** a picture that matches no printing well (under 0.75) is dropped by
  Station, and saved without a name from Table and imported photos, when no title can be read. In those photos a
  rules text score of 0.8 now gives it its name, with a note to check it. Station still needs a title: one saved picture of a hand holding a
  card scored 0.87. All 40 binder foils matched a printing at 0.81 or better, so none of the 31 names was
  lost before. The two saved empty-station pictures score 0. Of 60 random cuts from the binder photos, one
  more would be kept, a cut that shows part of a card. Line breaks in rules text separate words because
  `unicode.json` maps them to spaces; the staging script checks that file's checksum.
- **Old promo foils:** most old-frame foils from 1999 to 2003 carry a shooting star at the lower left of the
  text box, and often only that tells a promo from an ordinary card. `OfflineFoilStar` compares the corner
  with a small picture averaged from 13 station scans.
  - *Which printings have it:* the staging script writes `foil_star` for old-frame printings sold in foil,
    except five whose published picture shows none, such as the Silent Specter prerelease. On published
    pictures the detector found 468 of 472 stars and none on 8,044 pictures without one, including all 413
    new-frame foils checked. The 4 it missed were pale or partly hidden. It doesn't cover the star's 1998 position.
    Old-frame foils from other years, such as Time Spiral Timeshifted and Dominaria Remastered, get
    `may_have_foil_star`: 237 of the 1,359 published pictures show the star. 104 of them share their name and
    picture with a 1999 to 2003 card.
  - *Tilted, loose, long or short crops:* the star then lies outside the searched corner, so a missing star only
    counts when the title and the type line are where a straight, tight crop has them, and the star's height
    worked out from both lines is well inside that corner (`OfflineFraming`). With 6% extra at the bottom, 18 of
    20 promo pictures lost their star and still counted as tight before. Of 960 pictures cropped 48 ways, none
    does now. Of 78 tilted 2 degrees to the left, 4 still do, because Vision reports their lines as level. In 515
    saved scans, 8 that were sure without this check now ask for one.
  - *What it decides:* only between printings that look alike, and not when both the set code and the number
    were read. A star picks one that carries it or may carry it, and the year and number decide between those.
    A clear corner rules out foils that would show it. An unclear corner leaves the card uncertain, and so does a
    star that no lookalike can have, or one shared by a promo and an ordinary foil.
  - *Printed codes:* newer Friday Night Magic cards print a short number and a set code, such as "8/12 F11",
    which `OfflineFooter` now reads anywhere on the card.
  - *35 promo foils scanned on the station:* exact and sure went from 18 to 32, and wrong but sure from 7 to 0.
    The star picture came from 11 of these cards.
  - *Published pictures, shrunk and dimmed:* on 127 old promo foils, wrong but sure went from 26 to 0, and
    right and sure from 49 to 70. None of 60 8th Edition foils was sure; they look like the ordinary card.
    The same pictures are the references, so real scans will do worse.
  - *Older scans:* on 1,800 with a known printing and 342 more from a phone, no right printing was lost, 12
    more are sure and 1 is no longer.
- **Friday Night Magic stamp:** promos from late 2003 to early 2011 are foils of ordinary cards with a
  boxed "FNM" behind the rules text. `OfflinePromoStamp` looks for it when a printing of the card has
  one. It is not read when the set code or number of an ordinary best printing was read, or a copyright
  year after the promos. A missing stamp means nothing, because blur and glare hide it.
  On published pictures it found all 90 promos and none of 1,067 other printings of the same cards. The
  first limit, 0.38, was too low: of 12,804 altered pictures of the others, 40 passed and most of those
  became a sure, wrong promo. With 0.45, none passed in that set or in a second one that was altered
  more. Of 1,080 altered promos, 915 are now sure and right (560 without the stamp). In three photos of
  one binder page, exact printings went from 3 to 22 of 27.
  A match from 0.45 to 0.5 picks the promo but leaves it unsure, since the others reached 0.444. In the
  second set that turned 56 of 858 sure promos unsure. Loose crops are a limit: with 4% extra border on
  each side no promo is found, and the usual matching applies.
- **Foil-only printings** are saved as foil even when the printing is unsure.
  The card remembers when no mark on it showed the foil (`isFoilAssumed`). Correcting such a card to another
  printing starts with non-foil, in Verify and in the editor.
- **Foil treatments:** `treatments.json` lists the printings of each special foil, such as surge or etched, from the
  tags in the card data. `FoilTreatments` looks a saved card up when it is shown, so nothing extra is saved. The tag
  belongs to the printing, so only foil copies show it. A printing sold both in foil and etched (222) shows ordinary
  foil until etched is chosen in Verify or the card editor, which is saved on the card (`isEtched`). Secret Lair foils without a tag (2,271) also show as ordinary foil.
  Staging stops when it finds a new tag that ends in "foil", which has to be added to the script and to
  `FoilTreatment`. A new treatment with another kind of name, such as "gilded", is staged as ordinary foil without
  a message, so look through the tags when the card data is renewed.
- **Gold borders:** World Championship decks and the Pro Tour Collector Set (1,320 printings of 624 names)
  copy ordinary cards down to the number. `OfflineGoldBorder` looks for a gold band at the edge of the crop, only
  for cards with such a copy. The closest picture has to agree, because a light wooden table has the same color
  and warm light can turn a white border gold: the copy is sure only if its own picture is clearly closest.
  It is also unsure when a number was read that isn't the copy's own. When the set code and number of an ordinary
  printing were read, the border doesn't count, because no copy has a printed set code.
  A band with a black or white border inside it changes nothing when the original's picture is clearly closest, and
  otherwise leaves the printing unsure. So does a band farther in, which may be the frame of a gold card. Cards
  copied in several decks (211 names) stay unsure, because only a signature tells those apart.
  *Altered pictures:* of 800 of gold-bordered cards, half tight and half loose on wood, dark and white tables, 490
  were sure and wrong before and 12 are now; 92 are right and sure (none before). Of 1,600 of the same cards with
  other borders, 20 of 773 right and sure results became unsure, and none became wrong. A reviewer altered 4,616
  more with warm light, glare and sleeves: one became wrong and sure. In tight crops without any padding, about a
  quarter of gold-framed cards become unsure. None of 530 saved scans changed. Cards that only exist with a gold
  border, such as bios and decklists, are unsure when it isn't seen. So is every card with such a copy when the
  border can't be read. No real gold-bordered card was scanned yet.
- **Revised (3rd Edition):** it prints no year, and its pictures and small print are those of Unlimited and older
  sets, so these cards were never sure. The frame differs: the picture is wider than in Unlimited, and the text
  stands lower. `OfflineOldFrame` lays the average picture of each edition over the card and compares how well their
  lines fit. Where they fit also shows where the border is, so its color can be measured on a tilted card. It runs
  only when a © stands before the artist's name, no year, set code or collector number was read, the card has a
  Revised printing that isn't clearly behind, its picture is close to the card, and the printing isn't clear yet.
  The card is Revised when the lines fit well, all four borders are light and Revised fits clearly better than
  Unlimited. A card that was never in Unlimited only needs the fit and the light borders. Otherwise nothing changes,
  so a card that fits Unlimited stays unsure: no real scan of one exists to check it.
  *Published pictures, tilted, dimmed and blurred:* of 150 Revised cards, 133 were found. None of 794 cards from
  Alpha, Beta, Unlimited and the first expansions passed, and none of 150 from 4th Edition. 1 of 150 from 5th
  Edition did, but it prints a year and no ©. *Saved scans:* of 221 scans of a card with a Revised printing, 7 went
  from unsure to sure and right; 3 of them had Unlimited as the best guess before. No other answer changed. The
  rules text confirms Revised on the 4 that are also in Unlimited, because its wording differs between the two.
  *Limits:* about half of the real Revised scans don't fit clearly enough and stay unsure. Foreign Revised cards
  can't be told from the English ones. A Summer Magic card whose year can't be read comes out as Revised.
  *The averages* can be made again from Scryfall's large pictures of the 257 cards in both editions: gray, 244 by 340
  pixels, 60 times the logarithm of the brightness plus 20, averaged, turned back into brightness and saved as JPEG.
  *Time on a Mac:* about 0.06 seconds.
- **Split cards:** they print sideways in an upright crop. `OfflineSplitCard` recognizes that from the
  direction of the text, turns both halves upright and reads the small print and the FNM stamp on each,
  plus the List mark under the left one. Since 2015 split cards carry their small print and List mark
  where other cards do, so those places are still read too. The old foil star is not looked for.
  On 613 published pictures of 94 sideways cards, some altered, 464 are right and sure (350 before), and
  none that was right and sure before was lost. The print under a half doesn't prove that the List mark is
  missing, because a slightly tight crop cuts off part of the mark first. Nor does sideways print in the usual
  corner. Without a clear mark, the printing is then unsure.
  Station turns sideways cards clockwise, so a split card that lies readably arrives with its text running down.
  Such a card is turned over, searched and read again, but only if its picture then matches better, because the
  lower half of an aftermath card also runs down. Of 540 pictures that are sure the usual way up, 513 are
  sure of the same card upside down (129 without turning). On 210 cut or tilted pictures of ten split cards
  from The List, lying the other way, none are wrong and sure (59 before).
- **Cut-off List marks:** a missing mark only means the original printing if the crop shows its corner. The mark
  stands left of all text and lower than old small print, so the corner counts as cut off when any text starts
  within 7% of the left edge (5% for the small print), or when the small print stands within 1.2% of the lower edge (2.3% for print
  from before 2015). The printing is then unsure. On 440 pictures of 40 List cards, cut by up to 4 mm, the
  original printing was sure on 131 before and on none now. An original with a List copy is also unsure in
  such a tight crop, and often from a 0.5 mm cut, a 1° tilt without a margin or a 3° tilt with one. None of 515 saved phone scans changed, because those crops have a margin.
- **Loose crops and List marks:** the mark is searched for in the lower left corner of the crop. With a margin of
  about 10 mm or more it lay outside that corner or was too small, so List cards were saved as the original and sure.
  Now the margin is left out first: below by the height of the small print, on the left by where the text starts.
  Crops are stretched to a card's shape, so uneven margins also squeeze the mark. The width of the text tells how
  much, and the search undoes it. Of 1,560 pictures of 40 List cards with margins of 0 to 20 mm, 794 were wrong and
  sure before and 6 are now. In a loose crop, a mark that scores below 0.90 leaves the card unsure, because busy
  artwork can score that high. That made 19 of 1,473 right and sure List pictures unsure. In as many pictures of
  originals, no false mark is sure. None of 515 saved phone scans changed. It reads no extra text. On a Mac, the search takes 0.027 seconds in
  a loose crop instead of 0.021.
- **Saved like other cards:** `details.sqlite` in the bundle holds what the API would add (set name,
  rarity, type, rules text, color identity, Card Kingdom links) for 108,367 printings; 6,304 of them
  have no rules text. At launch, `OfflineCardDetails.completeSavedCards` fills in cards that earlier
  builds saved as "Unknown", without touching quantity, finish, prices or edits. It marks the
  uncertain ones from the run log. On a copy of a real library it completed all 104 such cards and
  changed no other card.
- **Pictures and prices without the API:** pictures come from Scryfall by card ID. Card Kingdom's
  price list is checked daily, also while the camera is on, and kept for offline use, with its
  age shown. A card missing from the list loses its saved price, so an old price never sits under a
  newer date.

Open: printings in other languages, and border color as evidence.

### Speed goal, and timing work for later

Recognition must always keep up with scanning. In Station that means being a little faster than cards can be tossed
into the tray. The target is 3 cards per second, so about 0.33 seconds per card on the phone.

The timing work waits until the recognition steps are settled. Until then, each new check notes the time it adds.

- **Today, on an iPhone Duo:** a Station card took 0.34 seconds (median of 154, before the List, foil star, stamp and
  border checks were complete). Reading text took about 0.26 of that. Each picture waits in line without a limit, and
  one is recognized at a time. In 198 Station scans none had to wait.
- **The camera is slower than recognition.** The fastest stretches were about 1.7 seconds per card. That includes the
  capture delay (0.5 seconds at least), focusing, the photo and the crop. Station ignores new cards until the photo is
  cropped, so a card that is covered before then is never photographed.
- **To do then:** time each step from one card to the next, then shorten the slowest. Reading the title, the small
  print and the whole card at the same time didn't help on a Mac. Reading fewer or smaller parts might.

### Verification

With main merged (including the Station inactivity fix), on December 29, 2026:

- 748 unit tests ran on iOS 18.6 and on 26.5: no failures, 3 skipped.
- The app-hosted tests passed on both, including the engine with the staged index on a
  synthetic image. The Settings toggle UI test passed on 26.5. Lint passed.
- The signed device build succeeded. The Release app, checked before the merge, contains no
  offline assets, engine symbols or toggle label.
- An upgrade kept every saved card, first on a copy in a simulator and then on the phone.

After the changes that followed the phone test: 759 unit tests ran on both versions with no
failures and 3 skipped, the app-hosted tests passed on both, lint passed, and Debug device and
Release builds succeeded. The Release app contains no offline assets, engine symbols or toggle
label. Picks and confidence were unchanged on all 1,904 scans. This build was installed on the phone on December 29, 2026.

After the capture, double-scan and camera changes: 785 unit tests ran on both versions with no
failures and 3 skipped. The app-hosted tests passed on both; one price-field test timed out on
18.6 while the Mac was under heavy load and passed when rerun. Lint, the Debug device build and
the Release build succeeded, and Release still contains nothing offline. Picks, confidence and
finish were unchanged on 4,877 saved scans; two more saved batches stopped on a Vision error.

After the normal-card, picture and price changes: 801 unit tests ran on both versions with no
failures and 3 skipped. The app-hosted tests passed on both, and lint, the Debug device build and
the Release build succeeded. That build was not installed by itself.

Combined with the Card Kingdom send list, 813 unit tests ran on both versions with no failures and
3 skipped, and the app-hosted tests and the send page UI test passed. A card with an uncertain
printing is sent by name only. This build was installed on the phone on December 30, 2026: every
saved card was kept, and 105 earlier local results were completed.

With the replacement of pushed cards, the low-confidence filter, the 1x fix and the final send page:
847 unit tests ran on both versions with no failures and 3 skipped. The app-hosted tests, the send
page and filter UI tests, lint, the Debug device build and the Release build passed, and Release still
contains nothing offline. A build with everything except the last send page fixes was installed on the
phone on December 30, 2026, and every saved card was unchanged.

After the review fixes: 855 unit tests ran on both versions with no failures and 3 skipped, and the
same app, interface, lint and build checks passed. On the station recordings a card replacing another
was signalled 7 of 7 times (5 of 7 before), and no empty-station photo was newly kept.

## Original spike record

Brett approved a separate linked worktree and the proposed debug-only integration. This worktree starts at cached origin/main 0ad1b14 (fetch could not resolve GitHub). Do not copy dirty changes, alter capture/crop, install on a phone, or ship this behavior.

- Default-off Diagnostics toggle: **On-Device Recognition**, called Offline Station Recognition in the original spike. Since December 30, 2026 it also covers Table and imported photos, which the spike left on the server. Capture-time mode is retained by the recognition job, including during retries.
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

The staging command refuses to overwrite an existing stage, so delete
`tmp/offline-recognition/OfflineRecognition` first to stage again. It never downloads
anything. The stage contains about 563 MB of model, vectors and metadata, a 38 MB
card details database, plus the ignored arm64 device/simulator decoder XCFramework. No scan photos or
derived query fixtures are packaged. Start a fresh Xcode build after staging,
using Debug and an arm64 simulator or device build destination. A clean checkout
can still make a Debug build without staging; recognition there produces an unresolved result. No signing or device provisioning is
configured by this spike.

In a Table or imported photo,
every card the card model finds is cropped and recognized by itself; if it finds none, no
card was found. When a scan fails, the capture screen says why in a small message for 4
seconds, or until a later photo succeeds; another card in the same photo doesn't clear it.
CoreML, vectors and
metadata load lazily on first local recognition and stay cached for the queue's
lifetime. Results retain the cropped JPEG, or the source frame when cropping
produced nothing. A local failure becomes an Unknown result, not an upload. The captured image
remains visible in Results editing. Offline results cannot enqueue correction-feedback uploads.
Results look like any other card.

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
