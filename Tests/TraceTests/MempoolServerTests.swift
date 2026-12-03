import Foundation
import Network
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

        let sourcePackageMempoolDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Trace/Resources/Mempool", isDirectory: true)
        let cwdMempoolDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/Trace/Resources/Mempool", isDirectory: true)
        let resDir: URL? = [sourcePackageMempoolDir, cwdMempoolDir].first {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("index.html").path)
        }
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
        let mempoolJSON = String(data: mempoolData, encoding: .utf8) ?? ""
        XCTAssertTrue(mempoolJSON.contains("内置只读服务器测试"))
        XCTAssertTrue(mempoolJSON.contains("\"theme\":\"paper\""))
        XCTAssertTrue(mempoolJSON.contains("\"language\":\"zh-Hans\""))

        settings.appLanguage = .en
        let (enSourcesData, _) = try fetch(hostRoot.appendingPathComponent("api/sources"))
        XCTAssertTrue(String(data: enSourcesData, encoding: .utf8)?.contains("Trace Daily Notes") == true)
        let (enMempoolData, _) = try fetch(hostRoot.appendingPathComponent("api/mempool"))
        XCTAssertTrue(String(data: enMempoolData, encoding: .utf8)?.contains("\"language\":\"en\"") == true)
        settings.appLanguage = .zhHans

        var assetComps = URLComponents(url: hostRoot.appendingPathComponent("api/asset"), resolvingAgainstBaseURL: false)!
        assetComps.queryItems = [
            URLQueryItem(name: "note", value: "2026-11-29.md"),
            URLQueryItem(name: "src", value: "assets/2026-11-29/sample.png")
        ]
        let (assetData, assetResp) = try fetch(assetComps.url!)
        XCTAssertEqual(assetResp.statusCode, 200)
        XCTAssertEqual(assetData, Data([0x89, 0x50, 0x4E, 0x47]))
        XCTAssertEqual(assetResp.value(forHTTPHeaderField: "X-Content-Type-Options"), "nosniff")
        XCTAssertEqual(assetResp.value(forHTTPHeaderField: "Content-Security-Policy"), "sandbox")

        var disallowedAssetComps = URLComponents(url: hostRoot.appendingPathComponent("api/asset"), resolvingAgainstBaseURL: false)!
        disallowedAssetComps.queryItems = [
            URLQueryItem(name: "note", value: "2026-11-29.md"),
            URLQueryItem(name: "src", value: "2026-11-29.md")
        ]
        let (_, disallowedAssetResp) = try fetch(disallowedAssetComps.url!)
        XCTAssertEqual(disallowedAssetResp.statusCode, 403)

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

        let portValue = UInt16(try XCTUnwrap(hostRoot.port))
        let foreignHostResponse = try sendRawHTTP(
            port: portValue,
            rawRequest: "GET /api/mempool HTTP/1.1\r\nHost: evil.example\r\nConnection: close\r\n\r\n"
        )
        XCTAssertTrue(foreignHostResponse.hasPrefix("HTTP/1.1 403 Forbidden"))

        XCTAssertTrue(MempoolServer.isAllowedLoopbackHost("127.0.0.1:3737"))
        XCTAssertTrue(MempoolServer.isAllowedLoopbackHost("localhost"))
        XCTAssertTrue(MempoolServer.isAllowedLoopbackHost("[::1]:3737"))
        XCTAssertFalse(MempoolServer.isAllowedLoopbackHost("127.0.0.1.evil.com"))
        XCTAssertFalse(MempoolServer.isAllowedLoopbackHost("evil.example:3737"))
    }

    private func sendRawHTTP(port: UInt16, rawRequest: String) throws -> String {
        let done = expectation(description: "Raw TCP HTTP exchange")
        let queue = DispatchQueue(label: "TraceTests.MempoolServer.RawHTTP")
        let connection = NWConnection(
            host: .ipv4(.loopback),
            port: NWEndpoint.Port(rawValue: port)!,
            using: .tcp
        )
        var received = Data()
        var connectionError: Error?

        func finish() {
            connection.cancel()
            done.fulfill()
        }

        func receiveChunk() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8_192) { data, _, isComplete, error in
                if let data, !data.isEmpty {
                    received.append(data)
                }
                if let error {
                    connectionError = error
                    finish()
                    return
                }
                if isComplete {
                    finish()
                    return
                }
                receiveChunk()
            }
        }

        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                connection.send(content: Data(rawRequest.utf8), completion: .contentProcessed { sendErr in
                    if let sendErr {
                        connectionError = sendErr
                        finish()
                    } else {
                        receiveChunk()
                    }
                })
            case .failed(let error):
                connectionError = error
                finish()
            default:
                break
            }
        }
        connection.start(queue: queue)
        wait(for: [done], timeout: 3)
        if let connectionError, received.isEmpty { throw connectionError }
        return String(data: received, encoding: .utf8) ?? ""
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
