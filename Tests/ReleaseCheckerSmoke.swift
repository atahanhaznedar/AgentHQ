// Build with Source/ReleaseChecker.swift. All requests are intercepted in memory.
import Foundation
import os

private final class Stub: URLProtocol {
    struct Response {
        var status = 200
        var body = ""
        var headers = [String: String]()
        var error: URLError.Code?
    }

    // URLProtocol may service the request on a different queue than the test.
    static let response = OSAllocatedUnfairLock(initialState: Response())

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        precondition(request.httpMethod == "GET" && request.httpBody == nil)
        precondition(request.url?.absoluteString == "https://api.github.com/repos/atahanhaznedar/AgentHQ/releases/latest")
        for field in ["Authorization", "Cookie", "Referer"] {
            precondition(request.value(forHTTPHeaderField: field) == nil)
        }
        let fixture = Self.response.withLock { $0 }
        if let error = fixture.error {
            client?.urlProtocol(self, didFailWithError: URLError(error))
            return
        }
        let http = HTTPURLResponse(url: request.url!, statusCode: fixture.status,
                                   httpVersion: "HTTP/1.1", headerFields: fixture.headers)!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(fixture.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main
struct ReleaseCheckerSmoke {
    static func main() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let checker = ReleaseChecker(currentVersion: "1.9", session: session)
        func check(_ response: Stub.Response, _ expected: ReleaseChecker.Result) async {
            Stub.response.withLock { $0 = response }
            let actual = await checker.check()
            precondition(actual == expected, "Expected \(expected), got \(actual)")
        }
        func release(_ tag: String, draft: Bool = false, prerelease: Bool = false) -> Stub.Response {
            let body = """
            {"tag_name":"\(tag)","draft":\(draft),"prerelease":\(prerelease),
             "html_url":"https://example.invalid/ignore","assets":[{"browser_download_url":"file:///ignore"}]}
            """
            return Stub.Response(body: body)
        }

        let page = "https://github.com/atahanhaznedar/AgentHQ/releases/tag/"
        await check(release("v1.10"), .available(version: "1.10", url: URL(string: page + "v1.10")!))
        await check(release("1.9.1"), .available(version: "1.9.1", url: URL(string: page + "1.9.1")!))
        await check(release("v1.9.0"), .current)
        await check(release("1.9"), .current)
        await check(release("1.8.99"), .current)
        await check(release("v2.0", draft: true), .noRelease)
        await check(release("v2.0", prerelease: true), .noRelease)
        for tag in ["v2.0-beta", "2..0", "v2.0/../main", "02.0", "v2.0?x", "2.0#test",
                    "v+2.0", "2.0.0.0", "v2.0 ", "v２.０", "9999999999999999999999999.0"] {
            await check(release(tag), .unavailable)
        }
        await check(.init(body: "{}"), .unavailable)
        await check(.init(body: release("v2.0").body + String(repeating: " ", count: 1_048_576)), .unavailable)
        await check(.init(status: 404), .noRelease)
        await check(.init(status: 429), .rateLimited)
        await check(.init(status: 403, headers: ["x-ratelimit-remaining": "0"]), .rateLimited)
        await check(.init(status: 403, headers: ["Retry-After": "30"]), .rateLimited)
        await check(.init(status: 403), .unavailable)
        await check(.init(status: 503), .unavailable)
        await check(.init(status: 302, headers: ["Location": "https://example.invalid"]), .unavailable)
        await check(.init(error: .notConnectedToInternet), .offline)
        await check(.init(error: .timedOut), .offline)
        print("PASS. Update versions, fixed release URLs, draft and invalid tags, rate limits and outages.")
    }
}
