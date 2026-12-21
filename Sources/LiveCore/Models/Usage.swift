import Foundation

package struct Usage: Decodable, Sendable {
    package let totalRequests, totalPromptTokens, totalCompletionTokens, totalCachedTokens: Int
    package let perModel: [String: Model]

    package struct Model: Decodable, Sendable {
        package let requests, promptTokens, completionTokens, cachedTokens: Int
    }

    package var cacheRatio: Double? {
        totalPromptTokens > 0 ? Double(totalCachedTokens) / Double(totalPromptTokens) : nil
    }

    package static func read(from file: URL) throws -> Self {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Self.self, from: Data(contentsOf: file))
    }
}
