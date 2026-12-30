import Foundation

/// Opens Card Kingdom's builder with a card list filled in, as a link or a form POST.
enum CardKingdomBuilderRequest {
    static let address = "https://www.cardkingdom.com/builder"
    static let listField = "c"
    /// Many web servers reject a request line over 8 KB. Card Kingdom's own limit isn't documented.
    static let maximumLinkLength = 8_000

    /// A link for the default browser, or nil when the list is too long for one.
    static func link(list: String) -> URL? {
        guard let form = formEncoded(list) else { return nil }
        let link = "\(address)?\(form)"
        return link.utf8.count <= maximumLinkLength ? URL(string: link) : nil
    }

    /// A form POST for the in-app page. iOS can't hand a POST to another browser.
    static func post(list: String) -> URLRequest? {
        guard let url = URL(string: address), let form = formEncoded(list) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(form.utf8)
        return request
    }

    /// Browsers send text area line breaks as CRLF, which the builder expects between cards.
    private static func formEncoded(_ list: String) -> String? {
        let unreserved = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._*"
        )
        return list.replacingOccurrences(of: "\n", with: "\r\n")
            .addingPercentEncoding(withAllowedCharacters: unreserved)
            .map { "\(listField)=\($0)" }
    }
}
