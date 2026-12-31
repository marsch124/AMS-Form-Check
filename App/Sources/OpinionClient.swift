import Foundation
import ImageIO
import Network
import Security
import UniformTypeIdentifiers
import FormCheckCore

// Behind the opinion: the key in the Keychain, the pictures made small, and the one question to Anthropic.
// 🚨 The key is never logged, never written into the JSON and never shown again.

/// The key in the Keychain; it travels between his devices through iCloud Keychain.
enum OpinionKey {
    struct Trouble: Error {}
    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.schabbauer.AMSFormCheck.opinion",
         kSecAttrAccount as String: "anthropic-key",
         kSecAttrSynchronizable as String: true,
         // On the Mac only this Keychain can travel through iCloud.
         kSecUseDataProtectionKeychain as String: true]
    }
    /// Nil when no key is set; an error when the Keychain cannot be read.
    static func read() throws -> String? {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        switch SecItemCopyMatching(q as CFDictionary, &out) {
        case errSecSuccess: return (out as? Data).flatMap { String(data: $0, encoding: .utf8) }
        case errSecItemNotFound: return nil
        default: throw Trouble()
        }
    }
    static func save(_ key: String) throws {
        let value = [kSecValueData as String: Data(key.utf8)]
        var status = SecItemUpdate(base as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            var q = base.merging(value) { $1 }
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            status = SecItemAdd(q as CFDictionary, nil)
        }
        guard status == errSecSuccess, try read() == key else { throw Trouble() }
    }
    static func remove() throws {
        let status = SecItemDelete(base as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Trouble() }
    }
}

/// Whether a question that ended without a usage figure may still have to be paid: it does once it has left the
/// device whole, unless Anthropic plainly refused it.
final class OpinionSent: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var whole = false, refused = false
    var mayCost: Bool { lock.lock(); defer { lock.unlock() }; return whole && !refused }
    func wasRefused() { lock.lock(); refused = true; lock.unlock() }
    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        if totalBytesSent >= totalBytesExpectedToSend { lock.lock(); whole = true; lock.unlock() }
    }
}

/// Something went wrong, already in plain words for the page.
struct OpinionProblem: Error { var words: String }

enum OpinionClient {
    struct Picture: Sendable { var jpeg: Data; var pose: Pose?; var aspect: Double }
    struct Answer: Sendable { var text: String; var stop: String; var input: Int; var output: Int }

    /// At most eight, spread evenly from first to last.
    static func spread(_ all: [CGImage]) -> [CGImage] {
        let n = OpinionRules.maxPictures
        guard all.count > n else { return all }
        return (0..<n).map { all[$0 * (all.count - 1) / (n - 1)] }
    }

    /// Small JPEGs (nothing but the picture goes along: no place, no date) and the stick figure of each.
    static func prepare(_ images: [CGImage]) async -> [Picture] {
        var out: [Picture] = []
        for image in images {
            if Task.isCancelled { return [] }
            guard image.width > 0, image.height > 0, let jpeg = small(image) else { continue }
            out.append(Picture(jpeg: jpeg, pose: await PoseFinder.find(in: image), aspect: Double(image.width) / Double(image.height)))
        }
        return out
    }

    private static func small(_ image: CGImage) -> Data? {
        let scale = min(1, 768 / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * scale)), h = max(1, Int(Double(image.height) * scale))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        g.interpolationQuality = .high
        g.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let data = NSMutableData()
        guard let drawn = g.makeImage(),
              let to = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, drawn, [kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary)
        return CGImageDestinationFinalize(to) ? data as Data : nil
    }

    static func hasInternet() async -> Bool {
        for await path in NWPathMonitor() { return path.status != .unsatisfied }
        return true
    }

    /// One question, one answer. Nothing is tried twice by itself: each try costs money.
    static func ask(key: String, pictures: [Picture], question: String, sent: OpinionSent) async throws -> Answer {
        var content: [[String: Any]] = []
        for (i, p) in pictures.enumerated() {
            content.append(["type": "text", "text": "Picture \(i + 1) of \(pictures.count)"])
            content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": p.jpeg.base64EncodedString()]])
        }
        content.append(["type": "text", "text": question])
        let body: [String: Any] = [
            "model": OpinionRules.model,
            "max_tokens": OpinionRules.maxTokens,
            "output_config": ["effort": "medium"],
            "system": OpinionRules.instructions,
            "messages": [["role": "user", "content": content]],
        ]
        var r = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.setValue(key, forHTTPHeaderField: "x-api-key")
        r.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)

        // Leaves nothing behind on the device. The answer comes in one piece, so the wait can be a minute or more.
        let setup = URLSessionConfiguration.ephemeral
        setup.timeoutIntervalForRequest = 120
        setup.timeoutIntervalForResource = 180
        let session = URLSession(configuration: setup)
        defer { session.finishTasksAndInvalidate() }

        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: r, delegate: sent) } catch let e as URLError {
            switch e.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw OpinionProblem(words: "Claude took too long to answer. Try again.")
            case .notConnectedToInternet, .dataNotAllowed: throw OpinionProblem(words: "There is no internet. Try again when you are online.")
            default: throw OpinionProblem(words: "The connection to Anthropic broke off. Try again.")
            }
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            // A refusal costs nothing. After 500 and 504 Claude may have worked already.
            if status != 500, status != 504 { sent.wasRefused() }
            let code = (try? JSONDecoder().decode(Refused.self, from: data))?.error.details?.error_code
            throw OpinionProblem(words: OpinionRules.problemWords(status: status, code: code))
        }
        guard let a = try? JSONDecoder().decode(Reply.self, from: data) else {
            throw OpinionProblem(words: "The answer from Claude could not be read. Try again.")
        }
        return Answer(text: OpinionRules.tidy(a.content.filter { $0.type == "text" }.compactMap(\.text).joined(separator: "\n")),
                      stop: a.stop_reason ?? "", input: a.usage.input_tokens, output: a.usage.output_tokens)
    }

    private struct Reply: Decodable {
        struct Block: Decodable { var type: String; var text: String? }
        struct Usage: Decodable { var input_tokens: Int; var output_tokens: Int }
        var content: [Block]; var stop_reason: String?; var usage: Usage
    }
    private struct Refused: Decodable {
        struct Details: Decodable { var error_code: String? }
        struct Inner: Decodable { var details: Details? }
        var error: Inner
    }
}
