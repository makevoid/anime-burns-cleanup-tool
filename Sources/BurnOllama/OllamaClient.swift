import Foundation
import BurnCore

public protocol LocalGrounding: Sendable {
    func status(model: String) async throws -> String
    func ground(originalPNG: Data, residualPNG: Data?, model: String, progress: @escaping @Sendable (String) -> Void) async throws -> Grounding
}

/// Explicit, user-triggered requests to loopback only. Redirects are rejected.
public final class OllamaClient: LocalGrounding, @unchecked Sendable {
    private final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }
    private let base: URL
    private let session: URLSession
    public init(baseURL: URL = URL(string: "http://127.0.0.1:11434")!) throws {
        guard ["127.0.0.1", "localhost", "[::1]", "::1"].contains(baseURL.host?.lowercased() ?? ""),
              ["http", "https"].contains(baseURL.scheme ?? ""), baseURL.user == nil, baseURL.password == nil,
              baseURL.query == nil, baseURL.fragment == nil else { throw BurnError.message("Ollama must use a local loopback URL.") }
        base = baseURL
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 600; config.timeoutIntervalForResource = 900
        session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }
    deinit { session.invalidateAndCancel() }
    private func request(_ path: String, body: [String: Any]? = nil) async throws -> Data {
        var request = URLRequest(url: base.appendingPathComponent("api/\(path)"))
        if let body {
            request.httpMethod = "POST"; request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } else { request.timeoutInterval = 5 }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw BurnError.message("Ollama rejected the request. Check the service and installed model.") }
        return data
    }
    public func status(model: String) async throws -> String {
        struct Version: Decodable { let version: String }
        struct Tags: Decodable { struct Model: Decodable { let name: String }; let models: [Model] }
        async let versionData = request("version")
        async let tagsData = request("tags")
        let version = try JSONDecoder().decode(Version.self, from: await versionData).version
        let tags = try JSONDecoder().decode(Tags.self, from: await tagsData)
        let parts = version.trimmingCharacters(in: CharacterSet(charactersIn: "v")).split(separator: ".").prefix(3).map { Int($0.split(separator: "-")[0]) ?? 0 }
        let padded = parts + Array(repeating: 0, count: max(0, 3 - parts.count))
        guard !padded.lexicographicallyPrecedes([0, 40, 20]) else { throw BurnError.message("The reference's Molmo grounding format requires Ollama 0.40.20 or later; found \(version).") }
        guard tags.models.contains(where: { $0.name == model }) else { throw BurnError.message("Model \(model) is not installed in local Ollama.") }
        return "Ollama \(version) · \(model) ready"
    }
    private func chat(png: Data, model: String, prompt: String) async throws -> (masks: [SegmentationMask], points: [GroundingPoint]) {
        struct Response: Decodable { struct Message: Decodable { let content: String }; let message: Message }
        let data = try await request("chat", body: ["model": model, "stream": false, "format": "json",
            "messages": [["role": "user", "content": prompt, "images": [png.base64EncodedString()]]],
            "options": ["temperature": 0, "num_predict": 512]])
        let response = try JSONDecoder().decode(Response.self, from: data)
        return try GroundingDecoder().decode(Data(response.message.content.utf8))
    }
    public func ground(originalPNG: Data, residualPNG: Data?, model: String, progress: @escaping @Sendable (String) -> Void) async throws -> Grounding {
        _ = try await status(model: model)
        progress("Segmenting clothing and skin…")
        let segmented = try await chat(png: originalPNG, model: model, prompt: "Segment the character's shirt, skirt, clothing, and skin.")
        var boost = [GroundingPoint]()
        if segmented.masks.isEmpty, let residualPNG {
            progress("Finding residual color patches…")
            boost = try await chat(png: residualPNG, model: model, prompt: "Point to the pink and magenta patches.").points
        }
        progress("Locating eyes, mouths, cheek blush, and text…")
        let protect = try await chat(png: originalPNG, model: model, prompt: "Point to all eyes, mouths, cheek blush, and text labels in this image.")
        guard !segmented.masks.isEmpty || !boost.isEmpty else { throw BurnError.message("Ollama returned no usable segmentation or hotspot points.") }
        return Grounding(masks: segmented.masks, protectPoints: protect.points, boostPoints: boost)
    }
}
