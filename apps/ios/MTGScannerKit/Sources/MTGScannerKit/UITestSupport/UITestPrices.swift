#if DEBUG
import Foundation

/// A small Card Kingdom price list, so that interface tests use the real price store without the network.
enum UITestPrices {
    static let lightningBolt = "e3285e6b-3e79-4d7c-bf96-d920f973b122"

    static func store(in directory: URL) -> CardKingdomPriceStore {
        CardKingdomPriceStore(directory: directory) { request in
            let file = FileManager.default.temporaryDirectory.appending(path: "ui-test-prices-\(UUID())")
            try Data(list.utf8).write(to: file)
            guard let response = HTTPURLResponse(
                url: request.url ?? CardKingdomPriceStore.source, statusCode: 200, httpVersion: nil, headerFields: nil
            ) else { throw URLError(.badServerResponse) }
            return (file, response)
        }
    }

    private static let list = """
    {"data":[
    {"id":1,"scryfall_id":"\(lightningBolt)","url":"mtg/magic-2010/lightning-bolt","name":"Lightning Bolt",
     "is_foil":"false","price_retail":"1.50","qty_retail":8,"price_buy":"0.50","qty_buying":4},
    {"id":2,"scryfall_id":"\(lightningBolt)","url":"mtg/magic-2010/lightning-bolt-foil","name":"Lightning Bolt",
     "is_foil":"true","price_retail":"3.00","qty_retail":8,"price_buy":"0.50","qty_buying":4}
    ]}
    """
}
#endif
