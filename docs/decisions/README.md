# App decisions

What has been decided about the scanner app, in plain language, grouped by topic.

- **Who decided** is at the end of each entry. "Brett" means Brett asked for it or agreed to it.
  "Claude" means Claude chose it and told Brett, who can still change it.
- **Ideas nobody has agreed to** are only under [Proposed or still open](#proposed-or-still-open).
- A decision can be ahead of the code. Merged pull requests show what is built.
- The page starts with the capture design approved in October 2026. Older technical choices are in the
  [technical records](#technical-records).

**Topics:** [Goals](#goals-and-priorities) · [Recognition](#recognition) · [Foils](#foils) ·
[Station](#station) · [Table](#table-and-photos-of-several-cards) · [Camera](#camera-and-capture-screen) ·
[Results and Verify](#results-and-verify) · [Card Kingdom](#card-kingdom-and-prices) ·
[Collections and decks](#collections-and-decks) · [Server](#server) · [Working on the app](#working-on-the-app) ·
[Open](#proposed-or-still-open) · [Replaced](#replaced-decisions) · [For agents](#keeping-this-page-up-to-date)

## Goals and priorities

- **Reliable recognition on the phone comes first.** It should identify the exact printing of all but the most
  challenging cards. Ideas that don't serve the goal may be shelved. (Brett, 2026-12-29)
- **Recognition must keep up with the scanning.** In Station it should be a little faster than cards can be tossed
  into the tray. This is the hard goal. Three cards per second is only a guess until the tossing has been
  timed. (Brett, 2027-01-01)
- **Speed work comes at the end**, once the recognition steps are settled, so tuning isn't wasted.
  (Brett, 2027-01-01) Until then, note the time each new check adds. (Claude, 2027-01-01)
- **Respect the user's energy.** Steps done one by one are tedious for 40 to 60 cards or more.
  (Brett, 2026-12-30)

## Recognition

- **Recognition runs on the phone, not on a server.** It is at least as good as the server and much faster.
  (Brett, 2026-12-31)
- **An unsure printing is marked uncertain, never shown as sure.** A wrong card marked sure is among the worst
  mistakes, because nobody looks at it again. (Claude, 2026-12-29)
- **Cards recognized on the phone are saved like any other card**, with the real set name, finish and artwork.
  There is no "Local guess" label. (Brett, 2026-12-30)
- **Show a real or approximate confidence**, not a fixed number. (Brett, 2026-12-30) The estimate comes from how
  often similar saved scans were right. Cards without one just say "Printing uncertain". (Claude, 2026-12-30)
- **A card that isn't in the card data** keeps its name and says so, without a printing or price, instead of
  getting the nearest match. (Claude, 2026-12-30)
- **Foreign cards are the last priority.** The right title is enough. (Brett, 2026-12-29)
- **Someday: Card Kingdom promo cards**, such as its Squirrel token, as a novelty. (Brett, 2026-12-30)
- **Someday: the misprinted Corpse Knight** (M20 206), which only its 2/3 power and toughness give away.
  (Brett, 2026-12-30)

## Foils

- **Older foils must be recognized without anyone's help**, including those without a printed foil mark.
  (Brett, 2026-12-29)
- **Foils without a mark get a new model made for this app.** (Brett, 2026-12-29) It is trained on our own station
  scans. (Claude, 2026-12-29)
- **Foil detection must work with and without a lit station.** Not every station has a light, and the phone's
  torch makes a hot spot. (Brett, 2026-12-30)
- **A printing that only comes in foil is always marked foil**, even when the app is unsure of the printing.
  (Brett, 2026-12-31)
- **A finish that doesn't exist for a printing can't be chosen.** (Brett, 2026-12-30)
- **Foil and non-foil look clearly different:** a bright filled mark for foil, an outline for non-foil, and a small
  lock when the printing has only one finish. (Claude, 2026-12-30, after Brett found the old mark unclear)

## Station

Station is the hands-free mode: cards are tossed into a tray under the phone.

- **Never ask for a rescan.** A bad picture usually means a stuck card that gets nudged and captured again, so the
  bad picture is dropped silently. (Brett, 2026-12-29)
- **Capture only when the card model sees a card**, never an empty station. Bumps, a waving hand and an aborted toss
  must not add cards. (Brett, 2026-12-30)
- **Held cards don't count in Station**, but they do when the button is pressed. (Brett, 2026-12-30)
- **A nearly identical picture is the same card scanned twice.** A real second copy lands slightly differently and
  must be kept. (Brett, 2026-12-30) When it's unclear, both are kept. (Claude, 2026-12-30)
- **A card pushed into place is fixed automatically:** the flat picture replaces the tilted one.
  (Claude suggested, Brett agreed, 2026-12-30)
- **"Undo last" can wait.** It is only worth building if doubles still get through. (Brett, 2026-12-30)
- **Station must work at 1×**, because that is the default zoom. (Brett, 2026-12-30)
- **Learn the normal scene before showing Ready, and don't add noticeable time per card.** (Brett, 2026-10;
  [ADR 0008](adr-0008-station-motion-reference.md))
- **Tuned for a folded, upright phone.** An unfolded iPhone Duo doesn't fit the current stand well. A new mount is
  possible someday. (Claude, 2026-12-30, from what Brett said about the stand)

## Table and photos of several cards

Table is the mode for photos taken by hand.

- **Several cards in one photo is a feature**, and it must handle binder pages reliably. (Brett, 2026-12-30)
- **Only what's on the screen counts.** Cards outside the preview are ignored. (Claude, 2026-12-30, after Brett
  reported cards from outside the picture)
- **When in doubt, keep the card.** A card that goes missing without a sign is worse than an extra crop.
  (Claude, 2026-12-30)
- **Card backs and cards cut off by the photo's edge are left out.** (Claude, 2026-12-30)
- **Every failed scan says why.** (Claude, 2026-12-30, after Brett got a failure without a reason)

## Camera and capture screen

- **Table uses the main camera.** (Brett, 2026-12-31) Station stays on the ultra-wide, which focuses up close.
  (Claude, 2026-12-31; [ADR 0007](adr-0007-auto-scan-focus-and-close-up-camera.md#one-lens-per-mode-2026-12-31))
- **Each camera's widest view is called 1×.** So 1× in Table looks about like 2× in Station. (Claude, 2026-12-31)
- **No lens setting.** The app picks the camera. (2026-10; ADR 0007 doesn't say who decided)
- **Scan messages are small and go away by themselves.** (Brett, 2026-12-31) They stay for 4 seconds. "Capture failed"
  and the zoom message stay, because tapping them tries again. (Claude, 2026-12-31)
- **A photo without a card shows only "No card found"**, without an extra "Unknown Card" notice.
  (Brett, 2026-12-31)
- **The look of the capture screens** was approved as a whole: full-screen camera picture, five tabs, zoom steps,
  torch control, and up to three notices. Details are in the [capture contract](../plans/capture-rework.md).
  (Brett, 2026-10-18)

## Results and Verify

Verify checks scanned cards one at a time against the real stack.

- **Scan first, check later.** Toss the whole stack, then go through it with a large picture and Accept or Reject.
  Reject means the card was recognized wrong and needs follow-up. (Brett, 2026-12-30)
- **Verify follows the list's current sort** and can start at any card. (Brett, 2026-12-30)
- **Verify lives in the "..." menu**, so the list stays uncluttered. (Brett, 2026-12-30)
- **The page shows buy and sell prices and a way to delete the card.** (Brett, 2026-12-30) Moving cards to a library is
  left out of it. (Claude, 2026-12-30)
- **Layout:** the picture stays the same size on every card. Accept and Reject are round buttons. Tap the name or
  edition to change it. Show Scan is always easy to reach. (Brett, 2026-12-30)
- **The icon for changing a card is a pencil.** (Brett, 2026-12-30)
- **Marks in the list are subtle.** Earmark and edge highlight are both available in Settings, uncertain cards get an
  orange mark, and all marks can be cleared. (Brett, 2026-12-30) Earmark is the default. (Claude, 2026-12-30)
- **A filter finds low-confidence matches.** (Brett, 2026-12-30)
- **When copies merge, confirmed wins.** Confirmed copies must not become uncertain. (Brett, 2026-12-30)
- **Pages such as Send to Card Kingdom use a back button, not Cancel**, in the side bar on the iPhone Duo. The
  tab bar is hidden while they are open. (Brett, 2026-12-30)

## Card Kingdom and prices

- **Selected cards go to Card Kingdom's deck builder**, as a link that fills in the list. (Brett, 2026-12-30)
- **It opens in the default browser.** (Brett, 2026-12-30) Only lists too long for a link open inside the app.
  (Claude, 2026-12-30)
- **The feature is called "Send to Card Kingdom", not "Sell".** Selling is typical, but the same list works for buying
  or building a deck. (Brett, 2026-12-30)
- **Names and quantities are sent by default.** Exact printings, in the Mana Pool list format, are a setting that is
  off by default. An Unleash flag is premature. (Brett, 2026-12-30)
- **Uncertain printings go by name only**, so a guess isn't sent as fact. (Claude, 2026-12-30)
- **Double-faced card names stay as they are** for now. It's a minor problem. (Brett, 2026-12-30)
- **Prices are downloaded straight to the phone**, without our server. (Claude suggested, Brett agreed, 2026-12-30)
  The app checks once a day, on Wi-Fi only. (Claude, 2026-12-30)
- **The price download doesn't start while the camera is in use.** (Brett, 2026-12-30)
- **A card missing from the newest price list loses its old price**, so an old price never sits under a new date.
  (Brett, 2026-12-30)

## Collections and decks

Decided, but not built yet as of 2027-01-01.

- **"Collections organize cards. Decks organize playable card configurations."** (Brett, 2026-12-30)
- **Collections need every property of a card. Decks need only the title.** Printing and finish are optional in a
  deck, with a sensible default when missing. (Brett, 2026-12-30)
- **A deck doesn't have to be backed by a collection**, for example when exploring a famous deck. Some people will
  only want backed decks, so both must work. (Brett, 2026-12-30)
- **Cards move between collections, but not between a collection and a deck.** (Brett, 2026-12-30)
- **Results is where cards get checked.** Once a card is moved or copied to a library it is certain, even if nobody
  accepted it. (Brett, 2026-12-30)

## Server

- **The server comes out of the app.** (Brett, 2026-12-31) Its code in the app will not be used further, so don't
  maintain, fix or test it until it is gone. (Brett, 2027-01-01)
- **On-phone recognition becomes always on**, release version included. This adds about 600 MB to the app.
  (Claude's plan; Brett started the work, 2027-01-01)
- **Card data for new sets comes with each app version, for now.** A download inside the app can be added later.
  (Claude, 2026-12-31)
- **The Python code stays in the repository** for a separate server later. (Claude, 2027-01-01)
- **The goal for that server:** the app's recognition and cropping, fast, for anyone with the address and a login.
  It isn't urgent. (Brett, 2026-12-31) It starts after the server is out of the app, with a short plan first.
  (Claude, 2026-12-31)

## Working on the app

- **Claude may open pull requests without asking. Merging is Brett's decision.** (Brett, 2026-12-30)
- **One topic per pull request.** Don't combine them just to have fewer reviews. (Brett, 2026-12-31)
- **What holds a merge:** lost cards, wrong cards marked sure, crashes, lost data and failing tests. Smaller points
  go on a list and are still fixed afterwards. (Claude suggested, Brett agreed, 2026-12-31)
- **Every review comment gets a reply** saying what changed or why not. The reviewer resolves it, not the author.
  (Brett, 2026-12-31)
- **Make tests faster, but never by cutting them.** The target for the complete set is ten times faster than the
  30 minutes it took. (Brett, 2026-12-31)
- **Run only the tests a change needs while working.** (Brett, 2026-12-30) The complete set runs before a merge.
  (Claude, 2026-12-31)
- **Reuse a small shared set of simulators** instead of creating one per task. (Claude suggested, Brett agreed,
  2026-12-30)

## Proposed or still open

Nothing here is decided. Don't build it without asking Brett.

**Scanning**

- **One scan screen instead of Table and Station.** Brett raised the idea and expects it to happen, but the design is
  open. Claude suggested an Auto capture switch that also picks the camera, and that pressing the button always
  keeps the photo.
- **Time limits for recognition.** Claude suggested at most 0.03 seconds for a new check, and only on cards that
  need it.
- **iPhones with one camera.** Table should work. Station would need the phone about 2.5 cm higher, or more on some
  models. That is calculated, not measured.

**Collections and decks**

- **Do decks belong in this app at all?** Brett is skeptical, but thinks it could be a killer feature. Claude suggested
  one app, starting small.
- **On Brett's list, without an agreed design:** card condition, a master list of all collections, a wish list that
  doesn't count towards it, sideboard and commander, format rules and ban lists, mana curves, easy import, sharing.
- **Moving uncertain cards to a library:** ask once, with Review or Add anyway? (Claude's suggestion)
- **Copying between collections:** keep it, but name it for adding copies, such as "Add Another Copy to…"?
  (Claude's suggestion)
- **Cards without a printing:** keep them out of collections, except cards that aren't in the card data?
  (Claude's suggestion)
- **From Results to a deck:** "Add to Deck" that leaves the card in Results? (Claude's suggestion)
- **Owned and missing cards:** a deck counts copies across all collections, and a "Built" switch reserves them?
  (Claude's suggestion)

**The separate server**

- **Where it runs:** Brett thinks Linux is probably right. Claude suggested a Linux container from the start.
- **How it works:** Claude suggested Python with ONNX Runtime, and one address with cropping set to automatic, always
  or never.

## Replaced decisions

Kept so that nobody brings them back by accident.

- **Both modes use the same camera lens** (Brett, 2026-10-18). Replaced on 2026-12-31: Table uses the main camera.
- **Recognition on a server** (the original design). Replaced on 2026-12-31: it runs on the phone.
- **Ask for a rescan after a bad landing** (Claude, 2026-12-29). Replaced the same day: drop the picture silently.
- **Open the Card Kingdom builder inside the app** (Claude, 2026-12-30). Replaced the same day: use the default
  browser.
- **Send exact printings by default** (Claude, 2026-12-30). Replaced the same day: a setting, off by default.
- **A fixed 70% for every uncertain card** (Claude, 2026-12-30). Replaced the same day: an estimate, or just words.
- **Bold red and green marks for checked cards** (Claude, 2026-12-30). Replaced the same day: subtle marks.
- **Combine pull requests to save review rounds** (Claude, 2026-12-31). Replaced the same day: one topic each.

## Technical records

Longer reasoning behind some decisions. Where a record and this page disagree, this page wins.

- [ADR 0001: Monorepo](adr-0001-monorepo-scaffold.md). In use, but the app is leaving the server behind.
- [ADR 0002: Card detection](adr-0002-card-detection-approach.md). Partly replaced: binder pages no longer have
  their own mode.
- [ADR 0003: Checking answers against MTGJSON](adr-0003-mtgjson-validation-design.md). Only for the Python server.
- [ADR 0004: Quick Scan](adr-0004-quick-scan-mode.md), now Station. Partly replaced.
- [ADR 0005: Checking Station crops](adr-0005-auto-scan-crop-validation.md). In use.
- [ADR 0006: Checking Table crops](adr-0006-table-scan-crop-quality-validation.md). Replaced by the card model search.
- [ADR 0007: Camera and focus](adr-0007-auto-scan-focus-and-close-up-camera.md). In use; its last section replaces the
  shared lens.
- [ADR 0008: Station motion](adr-0008-station-motion-reference.md). In use.

## Keeping this page up to date

For anyone changing the app, agents included:

1. Read the topics you are about to touch before you start. If a task goes against a decision here, ask Brett first.
2. When a decision is made or changed, edit this page in the same pull request as the change.
3. Write one entry per decision: what, why in a few words, who and the date. Use plain language and no tables, so
   it reads well on a phone.
4. Write "Brett" only when Brett said it or agreed to it. Write "Claude" for a choice an agent made and told Brett
   about. Anything else goes under "Proposed or still open".
5. When a decision is replaced, change the entry and add one line under "Replaced decisions".
6. Put long technical reasoning in an ADR, link it here, and mark the ADR when it is replaced.
7. This repository is public. Leave out personal details, device names and photos.
