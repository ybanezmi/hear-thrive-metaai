import Foundation

/// Talks to the Cloudflare Worker. The Meta API key lives only in the Worker.
struct BackendClient: Sendable {
    var baseURL: URL
    var appToken: String
    var session: URLSession = .shared

    enum ClientError: Error { case badStatus(Int), missingConfig }

    static func fromInfoPlist(_ bundle: Bundle = .main) throws -> BackendClient {
        guard
            let base = bundle.object(forInfoDictionaryKey: "BackendBaseURL") as? String,
            let url = URL(string: base),
            let token = bundle.object(forInfoDictionaryKey: "AppToken") as? String
        else { throw ClientError.missingConfig }
        return BackendClient(baseURL: url, appToken: token)
    }

    func simplify(transcript: String) async throws -> SimplifyResponse {
        var request = URLRequest(url: baseURL.appending(path: "simplify"))
        request.httpMethod = "POST"
        // A bit longer than the Worker's 20 s upstream timeout, so the Worker's 502 arrives first.
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(appToken, forHTTPHeaderField: "X-App-Token")
        request.httpBody = try JSONEncoder().encode(["transcript": transcript])

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw ClientError.badStatus(status) }
        return try JSONDecoder().decode(SimplifyResponse.self, from: data)
    }
}
