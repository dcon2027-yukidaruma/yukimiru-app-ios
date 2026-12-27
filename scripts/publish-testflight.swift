import CryptoKit
import Darwin
import Foundation

struct PublishError: LocalizedError {
    let errorDescription: String?

    init(_ message: String) {
        errorDescription = message
    }
}

struct ResourceID: Codable {
    let type: String
    let id: String
}

struct BetaGroup: Decodable {
    struct Attributes: Decodable {
        let name: String
        let isInternalGroup: Bool
    }

    struct Relationships: Decodable {
        struct App: Decodable {
            let data: ResourceID
        }

        let app: App
    }

    let id: String
    let attributes: Attributes
    let relationships: Relationships
}

struct BetaGroupsResponse: Decodable {
    struct App: Decodable {
        struct Attributes: Decodable {
            let bundleId: String
        }

        let id: String
        let attributes: Attributes
    }

    let data: [BetaGroup]
    let included: [App]?
}

struct Build: Decodable {
    struct Attributes: Decodable {
        let version: String
        let processingState: String
        let expired: Bool?
    }

    let id: String
    let attributes: Attributes
}

struct BuildsResponse: Decodable {
    let data: [Build]
}

struct TestFlightState: Decodable {
    struct Detail: Decodable {
        struct Attributes: Decodable {
            let internalBuildState: String
        }

        let attributes: Attributes
    }

    let data: [Detail]
}

struct AssignedGroups: Decodable {
    let data: [ResourceID]
}

struct AppStoreConnect {
    let key: P256.Signing.PrivateKey
    let keyID: String
    let issuerID: String

    func get<Response: Decodable>(
        _ path: String,
        query: [URLQueryItem],
        as type: Response.Type
    ) async throws -> Response {
        let data = try await request(path, query: query)
        return try JSONDecoder().decode(type, from: data)
    }

    func attach(build: Build, to group: BetaGroup) async throws {
        struct BuildLink: Encodable {
            let data: [ResourceID]
        }

        let body = try JSONEncoder().encode(BuildLink(data: [ResourceID(type: "builds", id: build.id)]))
        _ = try await request(
            "/v1/betaGroups/\(group.id)/relationships/builds",
            query: [],
            body: body
        )
    }

    private func request(
        _ path: String,
        query: [URLQueryItem],
        body: Data? = nil
    ) async throws -> Data {
        var endpoint = URLComponents()
        endpoint.scheme = "https"
        endpoint.host = "api.appstoreconnect.apple.com"
        endpoint.path = path
        if !query.isEmpty {
            endpoint.queryItems = query
        }
        guard let url = endpoint.url else {
            throw PublishError("Invalid App Store Connect endpoint")
        }

        for attempt in 1...4 {
            var request = URLRequest(url: url, timeoutInterval: 30)
            request.httpMethod = body == nil ? "GET" : "POST"
            request.httpBody = body
            request.setValue("Bearer \(try authorizationToken())", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if body != nil {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse else {
                throw PublishError("Missing App Store Connect HTTP response")
            }
            if (200..<300).contains(response.statusCode) {
                return data
            }
            if attempt < 4 && (response.statusCode == 429 || (500..<600).contains(response.statusCode)) {
                let delay = Double(response.value(forHTTPHeaderField: "Retry-After") ?? "") ?? Double(2 * attempt)
                try await Task.sleep(for: .seconds(max(1, min(delay, 30))))
                continue
            }

            throw PublishError("App Store Connect returned HTTP \(response.statusCode) for \(path)")
        }

        throw PublishError("App Store Connect request exceeded retries")
    }

    private func authorizationToken() throws -> String {
        let now = Int(Date().timeIntervalSince1970)
        let header = try JSONSerialization.data(
            withJSONObject: ["alg": "ES256", "kid": keyID, "typ": "JWT"]
        )
        let payload = try JSONSerialization.data(
            withJSONObject: ["iss": issuerID, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"]
        )
        let message = "\(base64URL(header)).\(base64URL(payload))"
        let signature = try key.signature(for: Data(message.utf8)).rawRepresentation
        return "\(message).\(base64URL(signature))"
    }

    private func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

func requiredEnvironment(_ name: String) throws -> String {
    guard let value = ProcessInfo.processInfo.environment[name], !value.isEmpty else {
        throw PublishError("Set \(name) in the testflight environment")
    }
    return value
}

func upload(marketingVersion: String, buildNumber: String) throws {
    let upload = Process()
    upload.executableURL = URL(fileURLWithPath: "/bin/bash")
    upload.arguments = ["scripts/upload-testflight.sh", buildNumber]
    var environment = ProcessInfo.processInfo.environment
    environment["YUKIMIRU_TESTFLIGHT_MARKETING_VERSION"] = marketingVersion
    upload.environment = environment

    try upload.run()
    upload.waitUntilExit()
    guard upload.terminationStatus == 0 else {
        throw PublishError("The Xcode archive or App Store Connect upload failed")
    }
}

func verifyDistribution(api: AppStoreConnect, build: Build, group: BetaGroup) async throws {
    let groupFilters = [
        URLQueryItem(name: "filter[id]", value: group.id),
        URLQueryItem(name: "filter[builds]", value: build.id),
    ]
    let buildFilter = [URLQueryItem(name: "filter[build]", value: build.id)]

    for _ in 0..<12 {
        let status = try await api.get("/v1/buildBetaDetails", query: buildFilter, as: TestFlightState.self)
        switch status.data.first?.attributes.internalBuildState {
        case "IN_BETA_TESTING":
            let assigned = try await api.get("/v1/betaGroups", query: groupFilters, as: AssignedGroups.self)
            if assigned.data.contains(where: { $0.id == group.id }) {
                return
            }
        case "MISSING_EXPORT_COMPLIANCE":
            throw PublishError("The build requires an export compliance answer in App Store Connect")
        case "EXPIRED", "PROCESSING_EXCEPTION":
            throw PublishError("App Store Connect marked the build as unavailable for internal testing")
        default:
            break
        }
        try await Task.sleep(for: .seconds(10))
    }
    throw PublishError("App Store Connect has not confirmed availability in the internal test group")
}

func publish() async throws {
    let arguments = CommandLine.arguments
    let checkGroup = arguments == [arguments[0], "--check-group"]
    guard checkGroup || arguments.count == 3 else {
        throw PublishError("Usage: swift scripts/publish-testflight.swift --check-group | MARKETING_VERSION BUILD_NUMBER")
    }
    let keyPath = try requiredEnvironment("APP_STORE_CONNECT_KEY_PATH")
    let keyID = try requiredEnvironment("APP_STORE_CONNECT_KEY_ID")
    let issuerID = try requiredEnvironment("APP_STORE_CONNECT_ISSUER_ID")
    let groupID = try requiredEnvironment("YUKIMIRU_TESTFLIGHT_GROUP_ID")
    guard UUID(uuidString: groupID) != nil else {
        throw PublishError("YUKIMIRU_TESTFLIGHT_GROUP_ID must be the internal beta group UUID")
    }
    let key = try P256.Signing.PrivateKey(
        pemRepresentation: String(contentsOfFile: keyPath, encoding: .utf8)
    )
    let api = AppStoreConnect(key: key, keyID: keyID, issuerID: issuerID)
    let groupFilter = URLQueryItem(name: "filter[id]", value: groupID)
    let groups = try await api.get(
        "/v1/betaGroups",
        query: [groupFilter, URLQueryItem(name: "include", value: "app")],
        as: BetaGroupsResponse.self
    )

    guard groups.data.count == 1,
        let group = groups.data.first,
        group.id.lowercased() == groupID.lowercased(),
        group.attributes.isInternalGroup,
        let app = groups.included?.first(where: { $0.id == group.relationships.app.data.id }),
        app.attributes.bundleId == "com.iy0306.yukimiru"
    else {
        throw PublishError("The configured group must be an internal group for com.iy0306.yukimiru")
    }
    if checkGroup {
        print("Found the internal TestFlight group \(group.attributes.name) for \(app.attributes.bundleId)")
        return
    }

    let marketingVersion = arguments[1]
    let buildNumber = arguments[2]
    try upload(marketingVersion: marketingVersion, buildNumber: buildNumber)
    print("Waiting for App Store Connect to process \(marketingVersion) (\(buildNumber))")
    let filters = [
        URLQueryItem(name: "filter[app]", value: app.id),
        URLQueryItem(name: "filter[version]", value: buildNumber),
        URLQueryItem(name: "filter[preReleaseVersion.version]", value: marketingVersion),
    ]
    let deadline = ContinuousClock.now.advanced(by: .seconds(1_200))
    while ContinuousClock.now < deadline {
        let builds = try await api.get("/v1/builds", query: filters, as: BuildsResponse.self)
        guard builds.data.count <= 1 else {
            throw PublishError("The uploaded build lookup returned multiple matches")
        }
        if let build = builds.data.first {
            guard build.attributes.version == buildNumber, build.attributes.expired != true else {
                throw PublishError("The App Store Connect build does not match an active uploaded build")
            }
            switch build.attributes.processingState {
            case "VALID":
                try await api.attach(build: build, to: group)
                try await verifyDistribution(api: api, build: build, group: group)
                print("Distributed \(marketingVersion) (\(buildNumber)) to \(group.attributes.name)")
                return
            case "IN_PROGRESS":
                break
            default:
                throw PublishError("App Store Connect processing state: \(build.attributes.processingState)")
            }
        }
        try await Task.sleep(for: .seconds(20))
    }

    throw PublishError("Timed out waiting for the uploaded build to finish processing")
}

do {
    try await publish()
} catch {
    FileHandle.standardError.write(Data("TestFlight: \(error.localizedDescription)\n".utf8))
    exit(EXIT_FAILURE)
}
