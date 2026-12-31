import Foundation

/// Says in plain words why the recognition server didn't identify a scan.
enum RecognitionProblem {
    static func message(for error: Error) -> String {
        switch error {
        case let error as URLError:
            return "Couldn’t reach the recognition server. \(error.localizedDescription)"
        case APIClient.APIError.invalidBaseURL:
            return "The recognition server’s address isn’t valid. Check it in Settings."
        case APIClient.APIError.invalidResponse, is DecodingError:
            return "The recognition server sent an answer the app couldn’t read. Check its address in Settings."
        case let error as NSError where error.domain == APIClient.errorDomain:
            // The body is often a whole web page, so only the code is shown.
            return "The recognition server returned error \(error.code). Check that it’s running."
        default:
            return "Recognition failed. \(error.localizedDescription)"
        }
    }
}
