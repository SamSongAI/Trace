import Foundation
import XCTest
@testable import Trace

final class MempoolServerTests: XCTestCase {
    private var vaultDir: URL!
    private var dailyDir: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var settings: AppSettings!
    private var server: MempoolServer!

    override func setUpWithError() throws {
        vaultDir = FileManager.default.temporaryDirectory.appendingPathComponent("TraceServerTests-\(UUID().uuidString)")
        dailyDir = vaultDir.appendingPathComponent("Daily", isDirectory: true)
        let assetsDir = dailyDir.appendingPathComponent("assets/2026-11-29", isDirectory: true)
        try FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)

        try "## Note\n\n`2026-11-29 22:00`\n\n内置只读服务器测试 ![img](assets/2026-11-29/sample.png)\n".write(
            to: dailyDir.appendingPathComponent("2026-11-29.md"), atomically: true, encoding: .utf8
        )
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: assetsDir.appendingPathComponent("sample.png"))

        suiteName = "TraceTests.MempoolServer.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(vaultDir.path, forKey: SettingKeys.vaultPath)
        settings = AppSettings(defaults: defaults)

        let repoMempoolDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/Trace/Resources/Mempool", isDirectory: true)
        let resDir: URL? = FileManager.default.fileExists(atPath: repoMempoolDir.path) ? repoMempoolDir : nil
        server = MempoolServer(settings: settings, preferredPort: .any, resourcesDirectory: resDir)
    }

    override func tearDownWithError() throws {
        server.stop()
        defaults.removePersistentDomain(forName: suiteName)
        try FileManager.default.removeItem(at: vaultDir)
    }

    func testServesStaticResourcesSourcesMempoolAssetsAndRejectsWritesAndTraversal() throws {
        let ready = expectation(description: "Server starts on loopback")
        var baseURL: URL?

        server.ensureRunning { result in
            if case .success(let url) = result {
                baseURL = url
            }
            ready.fulfill()
        }
        wait(for: [ready], timeout: 3)

        let rootURL = try XCTUnwrap(baseURL)
        var components = URLComponents(url: rootURL, resolvingAgainstBaseURL: false)!
        components.query = nil
        let hostRoot = components.url!

        let (htmlData, htmlResp) = try fetch(hostRoot)
        XCTAssertEqual(htmlResp.statusCode, 200)
        XCTAssertTrue(String(data: htmlData, encoding: .utf8)?.contains("Trace Mempool") == true)

        let (_, cssResp) = try fetch(hostRoot.appendingPathComponent("vendor/daub.css"))
        XCTAssertEqual(cssResp.statusCode, 200)

        let (sourcesData, sourcesResp) = try fetch(hostRoot.appendingPathComponent("api/sources"))
        XCTAssertEqual(sourcesResp.statusCode, 200)
        XCTAssertTrue(String(data: sourcesData, encoding: .utf8)?.contains("当前 Trace 日记") == true)

        let (mempoolData, mempoolResp) = try fetch(hostRoot.appendingPathComponent("api/mempool"))
        XCTAssertEqual(mempoolResp.statusCode, 200)
        XCTAssertTrue(String(data: mempoolData, encoding: .utf8)?.contains("内置只读服务器测试") == true)

        var assetComps = URLComponents(url: hostRoot.appendingPathComponent("api/asset"), resolvingAgainstBaseURL: false)!
        assetComps.queryItems = [
            URLQueryItem(name: "note", value: "2026-11-29.md"),
            URLQueryItem(name: "src", value: "assets/2026-11-29/sample.png")
        ]
        let (assetData, assetResp) = try fetch(assetComps.url!)
        XCTAssertEqual(assetResp.statusCode, 200)
        XCTAssertEqual(assetData, Data([0x89, 0x50, 0x4E, 0x47]))

        var traversalComps = URLComponents(url: hostRoot.appendingPathComponent("api/asset"), resolvingAgainstBaseURL: false)!
        traversalComps.queryItems = [
            URLQueryItem(name: "note", value: "2026-11-29.md"),
            URLQueryItem(name: "src", value: "../../../etc/passwd")
        ]
        let (_, traversalResp) = try fetch(traversalComps.url!)
        XCTAssertEqual(traversalResp.statusCode, 403)

        var outsideMempoolComps = URLComponents(url: hostRoot.appendingPathComponent("api/mempool"), resolvingAgainstBaseURL: false)!
        outsideMempoolComps.queryItems = [URLQueryItem(name: "dir", value: "/etc")]
        let (_, outsideResp) = try fetch(outsideMempoolComps.url!)
        XCTAssertEqual(outsideResp.statusCode, 403)

        let (_, postResp) = try fetch(hostRoot.appendingPathComponent("api/mempool"), method: "POST")
        XCTAssertEqual(postResp.statusCode, 405)
    }

    private func fetch(_ url: URL, method: String = "GET") throws -> (Data, HTTPURLResponse) {
        let done = expectation(description: "HTTP \(method) \(url.path)")
        var outData = Data()
        var outResp: HTTPURLResponse?
        var outErr: Error?

        var req = URLRequest(url: url)
        req.httpMethod = method
        let session = URLSession(configuration: .ephemeral)
        session.dataTask(with: req) { data, resp, err in
            outData = data ?? Data()
            outResp = resp as? HTTPURLResponse
            outErr = err
            session.finishTasksAndInvalidate()
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 3)

        if let outErr { throw outErr }
        return (outData, try XCTUnwrap(outResp))
    }
}
