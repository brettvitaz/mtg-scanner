import Foundation

/// The form POST that opens Card Kingdom's builder with a card list filled in.
enum CardKingdomBuilderRequest {
    static let url = URL(string: "https://www.cardkingdom.com/builder")
    static let listField = "c"

    static func make(list: String) -> URLRequest? {
        guard let url, let value = formEncoded(list) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("\(listField)=\(value)".utf8)
        return request
    }

    /// Browsers send text area line breaks as CRLF, which the builder expects between cards.
    private static func formEncoded(_ list: String) -> String? {
        let unreserved = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._*"
        )
        return list.replacingOccurrences(of: "\n", with: "\r\n")
            .addingPercentEncoding(withAllowedCharacters: unreserved)
    }
}
