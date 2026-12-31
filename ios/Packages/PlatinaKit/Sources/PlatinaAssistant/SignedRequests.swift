import Foundation

#if canImport(Darwin)
/// Short questions to Plati's server that call no model (the players' ratings and comments): a GET as it
/// is, everything else signed over its body, as the builds are.
struct SignedRequests: Sendable {
    let baseURL: URL
    let signer: any AssistantSigner
    let session: URLSession
    /// The caller's own reading of a refusal; nil: `AssistantServerError`.
    var refusal: @Sendable (_ status: Int, _ body: Data) -> (any Error)? = { _, _ in nil }

    func get(_ path: String, query: [String: String]) async throws -> Data {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return try await load(URLRequest(url: components.url!))
    }

    func send(_ method: String, path: String, body: some Encodable) async throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(body)
        do {
            return try await attempt(method, path: path, body: data)
        } catch let error as AssistantServerError where error == .attestation(reason: "unknown_key") {
            // The server forgot the key: a new one, once.
            await signer.reset()
            return try await attempt(method, path: path, body: data)
        }
    }

    private func attempt(_ method: String, path: String, body: Data) async throws -> Data {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        for (name, value) in try await signer.headers(for: body) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return try await load(request)
    }

    private func load(_ request: URLRequest) async throws -> Data {
        var request = request
        request.timeoutInterval = 30
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw refusal(status, data) ?? AssistantServerError.from(status: status, body: data) }
        return data
    }
}
#endif
