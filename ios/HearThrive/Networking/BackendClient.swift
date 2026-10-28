import Foundation

/// Talks to the Cloudflare Worker. The Meta API key lives only in the Worker.
struct BackendClient: Sendable {
    var baseURL: URL
    var appToken: String
    var session: URLSession = .shared

    enum ClientError: Error, Equatable {
        case badStatus(Int)
        /// Too many requests from this phone in the last minute.
        case rateLimited
        /// The Worker's daily Meta budget is used up until midnight UTC.
        case budgetReached
        case missingConfig

        /// Maps a non-200 response. A 429 body says which limit was hit.
        static func from(status: Int, body: Data) -> ClientError {
            guard status == 429 else { return .badStatus(status) }
            let error = (try? JSONDecoder().decode(ErrorBody.self, from: body))?.error
            return error == "daily budget reached" ? .budgetReached : .rateLimited
        }

        private struct ErrorBody: Decodable { let error: String }
    }

    static func fromInfoPlist(_ bundle: Bundle = .main) throws -> BackendClient {
        guard
            let base = bundle.object(forInfoDictionaryKey: "BackendBaseURL") as? String,
            let url = URL(string: base),
            let token = bundle.object(forInfoDictionaryKey: "AppToken") as? String
        else { throw ClientError.missingConfig }
        return BackendClient(baseURL: url, appToken: token)
    }

    func simplify(transcript: String, language: SimplerLanguage) async throws -> SimplifyResponse {
        let request = try simplifyRequest(transcript: transcript, language: language)
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw ClientError.from(status: status, body: data) }
        return try JSONDecoder().decode(SimplifyResponse.self, from: data)
    }

    func simplifyRequest(transcript: String, language: SimplerLanguage) throws -> URLRequest {
        var request = URLRequest(url: baseURL.appending(path: "simplify"))
        request.httpMethod = "POST"
        // A bit longer than the Worker's 20 s upstream timeout, so the Worker's 502 arrives first.
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(appToken, forHTTPHeaderField: "X-App-Token")
        request.httpBody = try JSONEncoder().encode(["transcript": transcript, "language": language.rawValue])
        return request
    }

    /// "Read this for me": sends one JPEG photo. The photo is not stored, here or in the Worker.
    func read(jpeg: Data, language: SimplerLanguage) async throws -> ReadResponse {
        let request = try readRequest(jpeg: jpeg, language: language)
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw ClientError.from(status: status, body: data) }
        return try JSONDecoder().decode(ReadResponse.self, from: data)
    }

    func readRequest(jpeg: Data, language: SimplerLanguage) throws -> URLRequest {
        var request = URLRequest(url: baseURL.appending(path: "read"))
        request.httpMethod = "POST"
        // A photo takes longer to upload than a transcript; the Worker's own upstream timeout is 20 s.
        request.timeoutInterval = 35
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(appToken, forHTTPHeaderField: "X-App-Token")
        request.httpBody = try JSONEncoder().encode(["image": jpeg.base64EncodedString(), "language": language.rawValue])
        return request
    }

    /// The Worker's /stt WebSocket: same host as the base URL, with a ws or wss scheme.
    var sttURL: URL? {
        guard var parts = URLComponents(url: baseURL.appending(path: "stt"), resolvingAgainstBaseURL: false) else {
            return nil
        }
        switch parts.scheme {
        case "https": parts.scheme = "wss"
        case "http": parts.scheme = "ws"
        default: return nil
        }
        return parts.url
    }

    func sttRequest() -> URLRequest? {
        guard let url = sttURL else { return nil }
        var request = URLRequest(url: url)
        request.setValue(appToken, forHTTPHeaderField: "X-App-Token")
        return request
    }

    /// Today's estimated Meta spend, for the debug row in Settings.
    func budget() async throws -> BudgetStatus {
        var request = URLRequest(url: baseURL.appending(path: "budget"))
        request.setValue(appToken, forHTTPHeaderField: "X-App-Token")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw ClientError.from(status: status, body: data) }
        return try JSONDecoder().decode(BudgetStatus.self, from: data)
    }
}

struct BudgetStatus: Decodable, Equatable, Sendable {
    var day: String
    var spentUsd: Double
    var budgetUsd: Double
}
