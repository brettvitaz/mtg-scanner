# Card list pricing

Results, collection detail, and deck detail show quantity-weighted totals for the
cards currently visible after searching and filtering. Buylist is Card Kingdom’s
listed offer to buy a card; Retail is its selling price. The same terminology is
used in rows, details, sorting, and price filters.

The count of cards and the totals are the first row of the list, so they scroll away with
it, and wrap when screen width or text size requires it. **More options → Show price totals**
hides the totals and leaves the count. This preference is shared across the three screens and
survives relaunch. The totals are hidden while selecting cards. Below the count, **Prices from**
says when Card Kingdom made the price list in use. Card details and Settings show it too.

The **Sort and Filter** button at the top is blue while a filter is on. Its menu sets the order,
opens the filters, and resets them without changing the search or the order.

Missing prices are excluded, and **Some cards have no price** appears below incomplete totals.
VoiceOver includes the number of priced copies. No available prices displays a
dash; no matching cards displays zero. Buying limits do not cap valuation totals.

**Filter → Card Kingdom → Show cards CK is buying** includes only cards with a
confirmed buying quantity greater than zero. Zero and unknown quantities are
excluded. With the filter off, rows identify **CK not buying** or **CK status
unknown** below the Buylist price; positive quantities are announced by VoiceOver
and shown in card details. Reset clears this filter along with the other filters.

**Filter → Match Confidence → Show low-confidence matches** includes only cards whose detail
page says **Card uncertain** or **Printing uncertain**. On-phone recognition says which of
the two it could not settle.
Accepting the card in Verify or saving an edit confirms it, so it leaves the filtered list;
changing only the finish from the list does not.
Manually added and imported cards count as confirmed. So do older cards from
the former server whose confidence was never saved. When copies of a card are combined into one row, the
row is confirmed if any of them was. Undoing a list operation brings the mark back.

Price bounds use normal text fields: cursor edits, selection, and paste leave the
text unchanged while typing. Leaving a field formats valid input to two decimal
places using the current locale, without a currency symbol. An empty field removes
that bound. Invalid entries remain visible with an inline error and keep the last
valid bound; correct or clear them before continuing or closing with Done.
Each nonempty price field has an × button that immediately clears its text, error,
and bound. Focus stays in the cleared field with the keyboard open on iPhone.
On iPadOS 26.4.1, clearing can minimize the software keyboard while retaining
field focus; tap the field to reopen it. This known iPad limitation is deferred.
Other price bounds and filters are preserved. The clear-button space remains reserved in empty
fields so typing and clearing do not move the value or resize the row. Empty fields
show “Any” when unfocused and only the caret while focused.

The keyboard toolbar moves through Min Retail, Max Retail, Min Buylist, and Max
Buylist with Previous/Next arrows. Its checkmark completes the current entry and
hides the keyboard. These controls use an inset above the keyboard on iPhone and
iPad so they remain available at every text size. Hardware Return advances, or
completes the last field. Reset clears draft text, errors, and all filters.
Reopening loads committed bounds.

## Where prices come from

`CardKingdomPriceStore` keeps Card Kingdom’s public price list on the phone, so prices
work without a signal. The app checks for a new list when the last check is
more than a day old, and downloads it (about 48 MB) only if it has changed. This works
on Wi-Fi and mobile data, but not in Low Data Mode. With “Download Only on Wi-Fi” on in
Settings (off by default), it skips mobile data and personal hotspots. A failed update
keeps the last list and is tried again after 30 minutes at the earliest, or right away once
that setting is turned off. If a whole list arrives but can’t be read, the next try is a day
later, also after a restart, so a changed format doesn’t use up mobile data.

Checks happen when the app opens, when it returns to the foreground, and on switching
tabs, also to Table or Station. An update that is already running continues when the user
switches tabs.

Lists refresh prices and buying quantities on entry, after printing or foil identity
changes, and when a new price list arrives while they are open. So does an open card. The
Send to Card Kingdom page keeps the totals it opened with. A refresh looks up all prices
first, then writes only the changed ones in one step. Each separate write redraws the whole
list. Before this, one new scan with 500 cards in Results kept the app busy for over 30 seconds,
measured in the simulator with Table open.

With a list on the phone, only the exact printing counts. A card that isn’t in the list, or
has no Scryfall ID, loses its saved price, so an old price never sits under a newer date.
An etched copy has its own price, and none until the next price list arrives after the update
that added the choice.
Until the first list has been downloaded, new cards show no price, and cards that already
have one keep it. Results for an old identity or a deleted item are discarded.

Availability reflects the date of the list, not a live checkout guarantee. Existing stores
migrate with unknown buying quantities until a successful lookup populates them.

## Checking the screens

Simulator routes `pricing-results`, `pricing-collection`, `pricing-deck`,
`pricing-large`, `pricing-filter`, `pricing-filter-editing`, and
`pricing-filter-invalid` exercise the production screens with fixture
prices and buying quantities. `confidence-filter` and `confidence-results` cover the
low-confidence filter. Run `make ios-snapshot ROUTE=pricing-results` after building.

## Send to Card Kingdom

Select cards in Results, a collection, or a deck, then tap **Send…** to use them in Card
Kingdom’s builder. Selling is the typical use, but the same list works for buying the
cards or making a deck there. The review shows the buylist and retail totals, how many
copies CK is not buying or has no known status for, and the exact list that will be
sent. Unlike the list screens, its buylist total leaves out cards CK is not buying.
Incomplete totals are marked **Partial** here too. **Open Card Kingdom** opens CK’s
builder in the default browser with that list filled in. The user finishes on CK’s site;
the app never submits an order or changes the saved cards. **Copy List** copies the same
text for pasting elsewhere. The tab bar is hidden while the page is open; Back returns
to the list with the same cards selected.

The list goes in the link, `https://www.cardkingdom.com/builder?c=…`, with `||` between
cards. Links over 8,000 characters risk being rejected by the server, so longer lists
open inside the app instead, as a form POST with one card per line in the same field.
iOS can only pass a link to the browser, not a form POST. The review says which will
happen.

The list carries only names and quantities, such as `4 Ancient Den`, unless **Settings →
Send to Card Kingdom → Exact Printings** is on. The setting is off by default and the page
points to it. `AppModel.sendsExactPrintings` stores it, and `CardKingdomSendView` applies
it. While it is on, the page adds **Match by**, which chooses the line format and is
remembered. Turning the setting on starts from exact printing again:

- **Exact printing** (default), such as `4 Plains [M20] 261 *F*`. If a finish is
  unavailable, CK may use another. A card with no known set or an uncertain printing goes
  by name only, and the review counts those. Etched copies are sent
  as `*E*`: those marked as etched, and those of a printing that comes only in etched.
- **Card name**, such as `4 Ancient Den`. CK chooses the printing and finish, so the
  review tells the user to check each one.
