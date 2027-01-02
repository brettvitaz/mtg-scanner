# App decisions

What has been decided about the scanner app and why, grouped by topic. Small fixes and details you can see in the app
are left out.

- **Who decided** is at the end of each entry. "Brett" means Brett asked for it or agreed to it. "Claude" means Claude
  chose it and told Brett, who can still change it.
- **Brett's wishes for later** are under [Future work and stretch goals](#future-work-and-stretch-goals).
- **Ideas nobody has agreed to** are only under [Proposed or still open](#proposed-or-still-open).
- A decision can be ahead of the code. Merged pull requests show what is built.

**Topics:** [Goals](#goals-and-priorities) · [Recognition](#recognition) · [Foils](#foils) ·
[Station](#station) · [Table](#table) · [Camera](#camera) · [Results and Verify](#results-and-verify) ·
[Interface](#interface) · [Card Kingdom](#card-kingdom-and-prices) ·
[Collections and decks](#collections-and-decks) · [Server](#server) · [Working on the app](#working-on-the-app) ·
[Future](#future-work-and-stretch-goals) · [Open](#proposed-or-still-open) · [Replaced](#replaced-decisions) ·
[For agents](#keeping-this-page-up-to-date)

## Goals and priorities

- **Reliable recognition on the phone comes first.** It should identify the exact printing of all but the most
  challenging cards. Ideas that don't serve this may be shelved. (Brett, 2026-12-29)
- **Recognition must keep up with the scanning.** In Station, it should be a little faster than cards can be tossed
  into the tray. Three cards per second is a guess until the tossing has been timed. (Brett, 2027-01-01)
- **Speed work comes after the recognition steps are settled**, so tuning isn't wasted. (Brett, 2027-01-01)
- **Respect the user's energy.** Steps done one by one are tedious for 40 to 60 cards or more. (Brett, 2026-12-30)

## Recognition

- **Recognition runs on the phone, not on a server.** It is at least as good and much faster. (Brett, 2026-12-31)
- **An unsure printing is marked uncertain, never shown as sure.** Nobody looks again at a wrong card that is marked
  sure. (Claude, 2026-12-29)
- **The confidence shown must be real or a fair estimate**, not a fixed number. (Brett, 2026-12-30)
- **A card that isn't in the card data keeps its name and says so.** It doesn't get the nearest match, a printing or a
  price. (Claude, 2026-12-30)
- **Foreign cards come last for now.** (Brett, 2026-12-29) Getting the right title is only the first step toward the
  [stretch goal](#stretch-goals). (Brett, 2027-01-01)

## Foils

- **Older foils must be recognized without anyone's help**, including those without a printed foil mark.
  (Brett, 2026-12-29)
- **Foils without a mark get a new model made for this app**, because an older one was made for other conditions.
  (Brett, 2026-12-29) It is trained on our own station scans. (Claude, 2026-12-29)
- **Foil detection must work with and without a lit station.** Not every station has a light, and the phone's torch
  makes a hot spot. (Brett, 2026-12-30)
- **The printing limits the finish.** A printing that only comes in foil is always marked foil, and a finish that
  doesn't exist can't be chosen. (Brett, 2026-12-30 and 2026-12-31)
- **Special foils, such as surge and etched, have their own symbol** beside the normal foil mark.
  (Claude suggested, Brett agreed, 2027-01-01)

## Station

Station is the hands-free mode: cards are tossed into a tray under the phone.

- **Never ask for a rescan.** A bad picture usually means a stuck card that gets nudged and captured again, so the
  bad picture is dropped silently. (Brett, 2026-12-29)
- **Capture only when a card is lying in the tray.** An empty tray, a bump, a waving hand or an aborted toss must
  not add cards. A held card counts only when the button is pressed. (Brett, 2026-12-30)
- **A nearly identical picture is the same card scanned twice.** A real second copy lands slightly differently and
  must be kept. (Brett, 2026-12-30) When it's unclear, both are kept. (Claude, 2026-12-30)
- **A card pushed into place is fixed automatically:** the flat picture replaces the tilted one.
  (Claude suggested, Brett agreed, 2026-12-30)
- **Watching for new cards must not add noticeable time per card.** (Brett, 2026-10;
  [ADR 0008](adr-0008-station-motion-reference.md))

## Table

Table is the mode for photos taken by hand, of one card or many.

- **Several cards in one photo is a feature**, and it must handle binder pages reliably. (Brett, 2026-12-30)
- **Only what's on the screen counts.** Cards outside the preview are ignored. (Claude, 2026-12-30, after Brett
  reported cards from outside the picture)
- **When in doubt, keep the card.** A card that goes missing without a sign is worse than an extra crop.
  (Claude, 2026-12-30)

## Camera

- **Table uses the main camera.** (Brett, 2026-12-31) Station uses the ultra-wide, which focuses up close.
  (Claude, 2026-12-31; [ADR 0007](adr-0007-auto-scan-focus-and-close-up-camera.md#one-lens-per-mode-2026-12-31))
- **The app picks the camera; there is no setting for it.** (2026-10; the record doesn't say who decided) This can
  be revisited if a setting makes sense and doesn't confuse people. (Brett, 2027-01-01)

## Results and Verify

Results is the list of new scans. Verify checks them one at a time against the real cards.

- **Scan first, check later.** Toss the whole stack, then go through it with a large picture and Accept or Reject.
  Reject means the card was recognized wrong and needs follow-up. (Brett, 2026-12-30)
- **Results is for checking first, collections are for details first.** So tapping a card in Results opens Verify, and
  tapping one in a collection opens its details. Brett wants to try this. (Brett, 2027-01-01)
- **Results is where cards get checked.** Once a card is moved or copied to a library it counts as certain, even if
  nobody accepted it. (Brett, 2026-12-30)
- **When copies merge, confirmed wins.** Confirmed copies must not become uncertain. (Brett, 2026-12-30)
- **Every failed scan says why.** (Claude, 2026-12-30) This began when the app still sent pictures to a server, so
  watch whether it is still useful. (Brett, 2027-01-01)

## Interface

- **Interface changes are made deliberately, with a proper design review** using Impeccable or a similar skill. The
  current design isn't a hard rule and will be revisited. (Brett, 2027-01-01)
- **Follow Apple's guidelines and use what iOS has built in**, so that buttons land in the right place, such as the
  side bar on the iPhone Duo. (Brett, 2027-01-01) Apple's own apps differ, so the guidelines leave room for what suits
  this app. (Brett, 2027-01-01)
- **Feature pages have a back button, not Cancel**, and hide the tab bar. (Brett, 2026-12-30) Sheets close with an X.
  (Claude suggested, Brett agreed, 2027-01-01)
- **Card lists have one header row that scrolls away, as in Mail.** It holds the title, Select and the other buttons.
  (Claude suggested, Brett agreed, 2027-01-01)

## Card Kingdom and prices

- **Selected cards go to Card Kingdom's deck builder**, in the default browser. The feature is called "Send to Card
  Kingdom", not "Sell", because the same list works for buying or building a deck. (Brett, 2026-12-30)
- **Names and quantities are sent by default.** Sending each card's exact printing and finish is a setting, off by
  default. (Brett, 2026-12-30) Uncertain printings always go by name only, so a guess isn't sent as fact.
  (Claude, 2026-12-30)
- **Prices are downloaded straight to the phone**, without our server. (Claude suggested, Brett agreed, 2026-12-30)
  The app checks once a day. (Claude, 2026-12-30)
- **Prices also download over mobile data**, because the list is only about 50 MB, at most once a day. A switch in
  Settings limits it to Wi-Fi. (Brett, 2027-01-02) The switch is off by default, and Low Data Mode always holds
  downloads back. (Claude, 2027-01-02)
- **The price download may run while the camera is in use.** (Brett, 2027-01-01) Brett wanted it unless a test showed a
  dramatic slowdown, and it didn't: a download and its import took about 2 seconds, the live outline kept its speed, and
  only the one or two cards recognized during the import took longer, by 6 to 29%.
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

## Server

- **The server comes out of the app.** (Brett, 2026-12-31) Don't maintain, fix or test the app's remaining server code.
  (Brett, 2027-01-01)
- **Card data for new sets comes with each app version, for now.** (Claude, 2026-12-31) A better way is needed
  [sooner rather than later](#future-work). (Brett, 2027-01-01)
- **A separate server may follow later:** the app's recognition and cropping, fast, for anyone with the address and a
  login. It isn't urgent. (Brett, 2026-12-31) The Python code stays in the repository for it. (Claude, 2027-01-01)
- **The new server won't use LLMs to recognize cards.** (Brett, 2027-01-01)

## Working on the app

- **Agents may open pull requests without asking. Merging is Brett's decision.** (Brett, 2026-12-30)
- **One topic per pull request.** Don't combine them just to have fewer reviews. (Brett, 2026-12-31)
- **What holds a merge:** lost cards, wrong cards marked sure, crashes, lost data and failing tests. Smaller points
  go on a list and are still fixed afterwards. (Claude suggested, Brett agreed, 2026-12-31)
- **Every review comment gets a reply** saying what changed or why not. The reviewer resolves it, not the author.
  (Brett, 2026-12-31)
- **Make tests faster, but never by cutting them.** (Brett, 2026-12-31)
- **Run only the tests a change needs while working.** (Brett, 2026-12-30) The complete set runs before a merge.
  (Claude, 2026-12-31)
- **Reuse a small shared set of simulators** instead of creating one per task. (Claude suggested, Brett agreed,
  2026-12-30)

## Future work and stretch goals

Brett wants these, but not yet. Ask before starting one. All are from Brett, 2027-01-01, unless noted.

### Future work

- **A process for updating card data**, needed sooner rather than later. Brett's idea: a job in the Python app builds a
  bundle and puts it on S3, and the app downloads it. The first set ships inside the app.
- **A refresh button for prices**, because they can change during the day. Limit it to about once an hour.
- **Binders with 2×2 pages.** The app doesn't assume a 3×3 page, but 2×2 pages haven't been tested.
- **Localization.** The app should follow internationalization standards and show localized data. This is a
  long-term goal.

### Stretch goals

- **Foreign cards as a rules lookup.** A player with a foreign card could scan it and read its rules in their own
  language. Ideally the app can be used internationally.
- **Correct cards while scanning.** Tapping the phone can shake it and trigger a capture in Station, so this needs a
  careful design.
- **Show the recognized card over the Station picture**, see-through, to check the result while scanning.
- **Unofficial cards, mostly tokens.** Recognize and count them, for example how many Squirrel tokens someone owns. The
  value is niche. (Brett, 2026-12-30 and 2027-01-01)
- **Official misprints by Wizards of the Coast.** Example: a Corpse Knight (M20 206) that differs only in its 2/3 power
  and toughness. (Brett, 2026-12-30 and 2027-01-01)
- **Other card games**, such as Pokémon and One Piece.

## Proposed or still open

Nothing here is decided. Don't build it without asking Brett.

- **One scan screen instead of Table and Station.** Brett raised the idea and expects it to happen, but the design is
  open. Claude suggested an Auto capture switch that also picks the camera, and that pressing the button always
  keeps the photo.
- **iPhones with one camera.** Table should work. Station would need the phone about 2.5 cm higher, or more on some
  models. That is calculated, not measured.
- **Time limits for tests.** Claude suggested 3 minutes for all unit tests, and 5 minutes for the complete set on both
  iOS versions, with a hard limit of 10. A change that goes over the hard limit waits until the tests are faster or
  Brett allows an exception.
- **Do decks belong in this app at all?** Brett is skeptical, but thinks they could be a killer feature. Claude
  suggested one app, starting small.
- **What collections and decks still need.** On Brett's list, without an agreed design: card condition, a master list of
  all collections, a wish list that doesn't count towards it, sideboard and commander, format rules and ban lists, mana
  curves, easy import, and sharing.
- **Where the separate server runs.** Brett thinks Linux is probably right. Claude suggested a Linux container.

## Replaced decisions

Kept so that nobody brings them back by accident.

- **Recognition on a server** (the original design). Replaced on 2026-12-31: it runs on the phone.
- **Both modes use the same camera** (Brett, 2026-10-18). Replaced on 2026-12-31: Table uses the main camera.
- **Ask for a rescan after a bad landing** (Claude, 2026-12-29). Replaced the same day: drop the picture silently.

## Technical records

Longer reasoning behind some decisions. Where a record and this page disagree, this page wins. The records from before
December 2026 were all compared with the code on 2027-01-01.

- [ADR 0001: Monorepo](adr-0001-monorepo-scaffold.md). In use, but the app is leaving the server behind.
- [ADR 0002: Card detection](adr-0002-card-detection-approach.md). Mostly obsolete: binder mode and its 3×3 grid are
  gone, and Table finds cards differently now.
- [ADR 0003: Checking answers against MTGJSON](adr-0003-mtgjson-validation-design.md). Only for the current Python
  server. Obsolete once the new server, without LLMs, replaces it.
- [ADR 0004: Quick Scan](adr-0004-quick-scan-mode.md), now Station. Partly obsolete: the basic idea is in use, but not
  its motion check or its server queue.
- [ADR 0005: Checking Station crops](adr-0005-auto-scan-crop-validation.md). In use.
- [ADR 0006: Checking Table crops](adr-0006-table-scan-crop-quality-validation.md). Obsolete, except as a fallback when
  the card model can't be loaded.
- [ADR 0007: Camera and focus](adr-0007-auto-scan-focus-and-close-up-camera.md). In use; its last section replaces the
  shared lens.
- [ADR 0008: Station motion](adr-0008-station-motion-reference.md). In use.

## Keeping this page up to date

For anyone changing the app, agents included:

1. Read the topics you are about to touch before you start. If a task goes against a decision here, ask Brett first.
2. When a decision is made or changed, edit this page in the same pull request as the change.
3. Add an entry only if someone could get it wrong without this page. Leave out bug fixes, and names, icons and other
   details the app already shows.
4. Write one entry per decision: what, why in a few words, who and the date. It must make sense to someone who wasn't
   in the conversation. Use plain language and no tables, so it reads well on a phone.
5. Write "Brett" only when Brett said it or agreed to it. For a choice an agent made and told Brett about, write the
   agent's name, such as "Claude". Brett's wishes for later go under "Future work and stretch goals". Anything else
   goes under "Proposed or still open". In general rules, say "agents", not a company or model.
6. When a decision is replaced, change the entry. Add a line under "Replaced decisions" only if someone might bring the
   old one back.
7. Put long technical reasoning in an ADR, link it here, and mark the ADR when it is replaced.
8. This repository is public. Leave out personal details, device names and photos.
