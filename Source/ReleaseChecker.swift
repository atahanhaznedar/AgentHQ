import Foundation

/// Read only the public release metadata. No activity records or credentials are needed.
struct ReleaseChecker: Sendable {
    enum Result: Equatable, Sendable {
        case current
        case available(version: String, url: URL)
        case noRelease
        case rateLimited
        case offline
        case unavailable
    }

    private static let repository = "atahanhaznedar/AgentHQ"
    private static let endpoint = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    #if INSTALLER_TEST
    static let releasesURL = URL(string: Bundle.main.object(forInfoDictionaryKey: "TestReleasesURL") as! String)!
    #else
    static let releasesURL = URL(string: "https://github.com/\(repository)/releases")!
    #endif
    static let installedVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"

    private static let anonymousSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    private let currentVersion: String
    private let session: URLSession

    init(currentVersion: String = ReleaseChecker.installedVersion, session: URLSession? = nil) {
        self.currentVersion = currentVersion
        self.session = session ?? Self.anonymousSession
    }

    private struct Release: Decodable {
        let tagName: String
        let draft, prerelease: Bool
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    func check() async -> Result {
        guard let installed = Self.components(currentVersion) else { return .unavailable }
        var request = URLRequest(url: Self.endpoint, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("AgentHQ", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.httpShouldHandleCookies = false
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: NoRedirects())
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse, http.url == Self.endpoint else { return .unavailable }
            switch http.statusCode {
            case 404: return .noRelease
            case 429: return .rateLimited
            case 403 where http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" ||
                           http.value(forHTTPHeaderField: "Retry-After") != nil: return .rateLimited
            case 200: break
            default: return .unavailable
            }

            var data = Data()
            for try await byte in bytes {
                guard data.count < 1_048_576 else { return .unavailable }
                data.append(byte)
            }
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let release = try decoder.decode(Release.self, from: data)
            guard !release.draft, !release.prerelease else { return .noRelease }
            let tag = release.tagName
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            guard let latest = Self.components(version) else { return .unavailable }
            guard installed.lexicographicallyPrecedes(latest) else { return .current }
            // Never open a URL supplied in JSON. Rebuild the link from a validated tag.
            let page = Self.releasesURL.appendingPathComponent("tag").appendingPathComponent(tag)
            return .available(version: version, url: page)
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .timedOut, .networkConnectionLost, .cannotFindHost,
                 .dnsLookupFailed, .cannotConnectToHost, .dataNotAllowed: return .offline
            default: return .unavailable
            }
        } catch {
            return .unavailable
        }
    }

    // Both 1.4 and 1.4.0 denote the same release. Compare 1.10 numerically against 1.9.
    static func components(_ version: String) -> [Int]? {
        guard version.utf8.count <= 32 else { return nil }
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return nil }
        var values = [Int]()
        for part in parts {
            guard !part.isEmpty, part.count == 1 || part.first != "0",
                  part.utf8.allSatisfy({ (48...57).contains($0) }), let value = Int(part) else { return nil }
            values.append(value)
        }
        if values.count == 2 { values.append(0) }
        return values
    }
}
