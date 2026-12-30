import XCTest
@testable import Wuzzler

final class PuzzleContentValidationTests: XCTestCase {
    override func tearDown() {
        StubURLProtocol.handler = nil
        super.tearDown()
    }

    func testValidManifestHasNoValidationFailures() {
        let failures = PuzzleContentService.shared.validationFailures(for: validManifest())

        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    func testRhymeAGramsValidationRejectsLetterInventoryMismatch() {
        var manifest = validManifest()
        manifest = PuzzleContentManifest(
            schemaVersion: manifest.schemaVersion,
            diagone: manifest.diagone,
            rhymeagrams: [
                "06/01/2027": .init(
                    letters: ["G", "AFN", "SAAEE", "EEAMMMZ"],
                    solutions: ["GAME", "FAME", "NAME", "SAME"]
                )
            ],
            tumblepuns: manifest.tumblepuns
        )

        let failures = PuzzleContentService.shared.validationFailures(for: manifest)

        XCTAssertTrue(failures.contains { $0.contains("displayed letters do not match") })
    }

    func testTumblePunsValidationRejectsBadShadedLetters() {
        var manifest = validManifest()
        manifest = PuzzleContentManifest(
            schemaVersion: manifest.schemaVersion,
            diagone: manifest.diagone,
            rhymeagrams: manifest.rhymeagrams,
            tumblepuns: [
                "06/01/2027": .init(
                    words: [
                        .init(scrambled: "ONEST", solution: "STONE", shadedIndices: [1]),
                        .init(scrambled: "NOMEL", solution: "LEMON", shadedIndices: [2]),
                        .init(scrambled: "HCNIP", solution: "PINCH", shadedIndices: [2]),
                        .init(scrambled: "LNIAS", solution: "SNAIL", shadedIndices: [1, 2])
                    ],
                    definition: "A match with love on the court",
                    answerPattern: "______",
                    answer: "TENNIS"
                )
            ]
        )

        let failures = PuzzleContentService.shared.validationFailures(for: manifest)

        XCTAssertTrue(failures.contains { $0.contains("shaded letters do not match") })
    }

    func testServiceUsesBundledManifestWhenRemoteCacheIsEmpty() throws {
        let service = PuzzleContentService(cacheURL: temporaryCacheURL())
        let launchDate = try XCTUnwrap(PuzzleDay.date(fromStorageKey: "2027-01-01"))

        for game in GameType.allCases {
            XCTAssertTrue(service.hasPuzzle(for: game, on: launchDate), "\(game.displayName) is missing bundled launch-date content")
        }
    }

    func testPreviousScheduleAndConflictingCacheCannotReplaceLaunchBoard() throws {
        let url = temporaryCacheURL()
        let launch = "01/01/2027"
        let expected = try XCTUnwrap(PuzzleContentService(cacheURL: url).manifest()?.diagone[launch])
        try cachedManifest(diagoneKey: "12/31/2026").write(to: url)
        let previous = PuzzleContentService(cacheURL: url)
        XCTAssertNil(previous.manifest()?.diagone["12/31/2026"])
        XCTAssertNotNil(previous.lastValidationFailure())
        try cachedManifest(diagoneKey: launch).write(to: url)
        XCTAssertEqual(PuzzleContentService(cacheURL: url).manifest()?.diagone[launch], expected)
    }

    func testSameContentFixturesAsPublisher() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "ContentFixtures", withExtension: "json"))
        let cases = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
        for fixture in cases {
            let date = fixture["date"] as? String ?? "01/01/2027"
            var puzzle: [String: Any] = [
                "words": [
                    ["solution": "STONE", "shadedIndices": [2, 4]],
                    ["solution": "LEMON", "shadedIndices": [2]],
                    ["solution": "PINCH", "shadedIndices": [2]],
                    ["solution": "SNAIL", "shadedIndices": [1, 2]]
                ],
                "answer": fixture["answer"] ?? "TENNIS"
            ]
            puzzle["definition"] = fixture["definition"]
            if let length = fixture["length"] as? Int {
                puzzle["definition"] = String(repeating: "A", count: length)
            }
            var json: [String: Any] = ["schemaVersion": 1, "diagone": [:], "rhymeagrams": [:], "tumblepuns": [:]]
            if let rhyme = fixture["rhyme"] {
                json["rhymeagrams"] = [date: rhyme]
            } else {
                json["tumblepuns"] = [date: puzzle]
            }
            let data = try JSONSerialization.data(withJSONObject: json)
            let manifest = try? JSONDecoder().decode(PuzzleContentManifest.self, from: data)
            let valid = manifest.map { PuzzleContentService.shared.validationFailures(for: $0).isEmpty } ?? false
            XCTAssertEqual(valid, try XCTUnwrap(fixture["valid"] as? Bool), fixture["name"] as? String ?? "")
        }
    }

    func testPartialCachedManifestExtendsBundledContent() throws {
        let cacheURL = temporaryCacheURL()
        let remoteOnlyKey = "12/31/2028"
        let cachedManifest = """
        {
          "schemaVersion": 1,
          "diagone": {
            "\(remoteOnlyKey)": ["MARKET", "ENERGY", "NATIVE", "FALCON", "ORANGE", "RETELL"]
          },
          "rhymeagrams": {},
          "tumblepuns": {}
        }
        """
        try cachedManifest.data(using: .utf8)?.write(to: cacheURL, options: .atomic)

        let service = PuzzleContentService(cacheURL: cacheURL)
        let manifest = try XCTUnwrap(service.manifest())

        XCTAssertNotNil(manifest.diagone[remoteOnlyKey])
        XCTAssertNotNil(manifest.diagone["01/01/2027"])
        XCTAssertNotNil(manifest.rhymeagrams["01/01/2027"])
        XCTAssertNotNil(manifest.tumblepuns["01/01/2027"])
    }

    func testValidRemoteManifestIsCachedAndMerged() async throws {
        let cacheURL = temporaryCacheURL()
        let remoteOnlyKey = "12/31/2028"
        let payload = """
        {
          "schemaVersion": 1,
          "diagone": {
            "\(remoteOnlyKey)": ["MARKET", "ENERGY", "NATIVE", "FALCON", "ORANGE", "RETELL"]
          },
          "rhymeagrams": {},
          "tumblepuns": {}
        }
        """.data(using: .utf8)!
        StubURLProtocol.handler = { request in
            let response = try XCTUnwrap(HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            return (response, payload)
        }

        let service = PuzzleContentService(session: stubSession(), cacheURL: cacheURL)
        await service.refresh()

        XCTAssertNotNil(service.manifest()?.diagone[remoteOnlyKey])
        XCTAssertNotNil(PuzzleContentService(cacheURL: cacheURL).manifest()?.diagone[remoteOnlyKey])
    }

    func testRejectedRemoteResponsesPreserveLastValidCache() async throws {
        enum Scenario: CaseIterable {
            case invalidMIME, invalidSchema, oversized, offline
        }

        for scenario in Scenario.allCases {
            let cacheURL = temporaryCacheURL()
            let cachedKey = "12/30/2028"
            try cachedManifest(diagoneKey: cachedKey).write(to: cacheURL, options: .atomic)

            StubURLProtocol.handler = { request in
                if scenario == .offline {
                    throw URLError(.notConnectedToInternet)
                }
                let contentType = scenario == .invalidMIME ? "text/plain" : "application/json"
                let response = try XCTUnwrap(HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["Content-Type": contentType]
                ))
                switch scenario {
                case .invalidMIME:
                    return (response, Data("{}".utf8))
                case .invalidSchema:
                    return (response, Data("{\"schemaVersion\":2,\"diagone\":{},\"rhymeagrams\":{},\"tumblepuns\":{}}".utf8))
                case .oversized:
                    return (response, Data(repeating: 0x20, count: SecurityPolicy.maximumPuzzleManifestBytes + 1))
                case .offline:
                    throw URLError(.notConnectedToInternet)
                }
            }

            let service = PuzzleContentService(session: stubSession(), cacheURL: cacheURL)
            await service.refresh()

            XCTAssertNotNil(service.manifest()?.diagone[cachedKey], "Lost cache for \(scenario)")
            XCTAssertNotNil(PuzzleContentService(cacheURL: cacheURL).manifest()?.diagone[cachedKey], "Overwrote cache for \(scenario)")
            XCTAssertNotNil(service.lastValidationFailure(), "Did not record failure for \(scenario)")
        }
    }

    private func temporaryCacheURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("json")
    }

    private func stubSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private func cachedManifest(diagoneKey: String) -> Data {
        Data("""
        {
          "schemaVersion": 1,
          "diagone": {
            "\(diagoneKey)": ["MARKET", "ENERGY", "NATIVE", "FALCON", "ORANGE", "RETELL"]
          },
          "rhymeagrams": {},
          "tumblepuns": {}
        }
        """.utf8)
    }

    private func validManifest() -> PuzzleContentManifest {
        PuzzleContentManifest(
            schemaVersion: 1,
            diagone: [
                "06/01/2027": ["PLANET", "GARDEN", "SILVER", "BRIDGE", "CANDLE", "POCKET"]
            ],
            rhymeagrams: [
                "06/01/2027": .init(
                    letters: ["G", "AFN", "SAAEE", "EEAMMMM"],
                    solutions: ["GAME", "FAME", "NAME", "SAME"]
                )
            ],
            tumblepuns: [
                "06/01/2027": .init(
                    words: [
                        .init(scrambled: "ONEST", solution: "STONE", shadedIndices: [2, 4]),
                        .init(scrambled: "NOMEL", solution: "LEMON", shadedIndices: [2]),
                        .init(scrambled: "HCNIP", solution: "PINCH", shadedIndices: [2]),
                        .init(scrambled: "LNIAS", solution: "SNAIL", shadedIndices: [1, 2])
                    ],
                    definition: "A match with love on the court",
                    answerPattern: "______",
                    answer: "TENNIS"
                )
            ]
        )
    }
}

private final class StubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
