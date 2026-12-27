import Foundation

public enum YukimiruAPIError: LocalizedError, Equatable, Sendable {
    case httpStatus(Int)
    case invalidRequest
    case invalidResponse
    case invalidData

    public var errorDescription: String? {
        switch self {
        case .httpStatus(let status): "データを取得できません（HTTP \(status)）。"
        case .invalidRequest: "取得条件を確認してください。"
        case .invalidResponse: "サーバーの応答を確認できません。"
        case .invalidData: "データの形式が正しくありません。"
        }
    }
}

public struct YukimiruAPI: Sendable {
    public static let productionURL = URL(string: "https://api.yukimiru.iy0306.com")!
    public static let defaultDeviceID = "roof-01"
    public static let defaultThresholdKg = 1.35

    public let deviceID: String
    private let baseURL: URL
    private let session: URLSession

    public init(
        baseURL: URL = productionURL,
        deviceID: String = defaultDeviceID,
        session: URLSession = .shared
    ) {
        self.baseURL = baseURL
        self.deviceID = deviceID
        self.session = session
    }

    public func dashboard(source: ReadingSource) async throws -> Dashboard {
        let dashboard: Dashboard = try await get(
            "/api/v1/dashboard",
            query: queryItems(for: source) + [URLQueryItem(name: "history", value: "0")]
        )
        guard dashboard.deviceID == deviceID,
              dashboard.source == source,
              dashboard.latest.map({ belongsToSource($0, source: source) }) ?? true,
              dashboard.history.allSatisfy({ belongsToSource($0, source: source) })
        else { throw YukimiruAPIError.invalidData }
        return dashboard
    }

    public func weather() async throws -> WeatherForecast {
        let forecast: WeatherForecast = try await get("/api/v1/weather")
        guard forecast.provider == "Open-Meteo",
              forecast.sourceURL == WeatherForecast.openMeteoURL,
              !forecast.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              forecast.days.count <= 7,
              forecast.hours.count <= 24,
              forecast.laterHours.count <= 144
        else { throw YukimiruAPIError.invalidData }
        return forecast
    }

    public func snowRemovalRecommendation(
        source: ReadingSource,
        thresholdKg: Double = defaultThresholdKg
    ) async throws -> SnowRemovalRecommendation {
        guard (0.01...15).contains(thresholdKg) else { throw YukimiruAPIError.invalidRequest }
        let query = queryItems(for: source) + [URLQueryItem(name: "threshold_kg", value: String(thresholdKg))]
        let recommendation: SnowRemovalRecommendation = try await get(
            "/api/v1/snow-removal/recommendation",
            query: query,
            timeout: 8
        )
        guard recommendation.source == source,
              recommendation.deviceID.map({ $0 == deviceID }) ?? true,
              recommendation.uncertainty == "unvalidated_on_real_snow",
              recommendation.status == .unavailable || (source == .simulation && recommendation.modelSource == "simulation"),
              recommendation.hasValidWindows
        else { throw YukimiruAPIError.invalidData }
        return recommendation
    }

    public func events(source: ReadingSource) -> AsyncThrowingStream<Void, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                do {
                    var request = try request(
                        "/api/v1/events",
                        query: queryItems(for: source),
                        timeout: 45
                    )
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    let (bytes, response) = try await session.bytes(for: request)
                    let http = try checkedResponse(response)
                    guard http.mimeType == "text/event-stream" else { throw YukimiruAPIError.invalidResponse }

                    var parser = RefreshEventParser()
                    for try await byte in bytes {
                        if parser.consume(byte: byte) {
                            continuation.yield(())
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func queryItems(for source: ReadingSource) -> [URLQueryItem] {
        [URLQueryItem(name: "device_id", value: deviceID), URLQueryItem(name: "source", value: source.rawValue)]
    }

    func get<Response: Decodable>(
        _ path: String,
        query: [URLQueryItem] = [],
        timeout: TimeInterval = 15
    ) async throws -> Response {
        let (value, _): (Response, HTTPURLResponse) = try await getWithResponse(path, query: query, timeout: timeout)
        return value
    }

    func getWithResponse<Response: Decodable>(
        _ path: String,
        query: [URLQueryItem] = [],
        timeout: TimeInterval = 15
    ) async throws -> (Response, HTTPURLResponse) {
        var request = try request(path, query: query, timeout: timeout)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        let http = try checkedResponse(response)
        do {
            return (try Self.decoder().decode(Response.self, from: data), http)
        } catch is DecodingError {
            throw YukimiruAPIError.invalidData
        }
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer()
            let string = try value.decode(String.self)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string) {
                return date
            }
            if let date = try? Date.ISO8601FormatStyle().parse(string) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Expected an RFC 3339 timestamp.")
        }
        return decoder
    }

    private func request(_ path: String, query: [URLQueryItem], timeout: TimeInterval) throws -> URLRequest {
        guard var url = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              let scheme = url.scheme, scheme == "https" || scheme == "http",
              url.host != nil
        else { throw YukimiruAPIError.invalidRequest }
        url.path = path
        url.queryItems = query.isEmpty ? nil : query
        url.fragment = nil
        guard let endpoint = url.url else { throw YukimiruAPIError.invalidRequest }
        return URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
    }

    private func checkedResponse(_ response: URLResponse) throws -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse else { throw YukimiruAPIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw YukimiruAPIError.httpStatus(http.statusCode) }
        return http
    }

    private func belongsToSource(_ sample: Sample, source: ReadingSource) -> Bool {
        sample.deviceID == deviceID && sample.source == source
    }
}

private extension SnowRemovalRecommendation {
    var hasValidWindows: Bool {
        guard slots.allSatisfy(\.isValid), status != .unavailable || slots.isEmpty else { return false }
        if status == .candidate {
            guard let candidate, candidate.isValid, candidate.beforeLimit else { return false }
        } else if candidate != nil {
            return false
        }
        if let weatherReference {
            return status == .notReached && weatherReference.start < weatherReference.end
        }
        return true
    }
}

private extension RecommendationSlot {
    var isValid: Bool { start < end && (0...1).contains(score) }
}

// The SSE protocol dispatches on blank lines. Preserve those separators and accept
// LF, CRLF and CR while consuming the response without buffering the whole stream.
struct RefreshEventParser {
    private var line: [UInt8] = []
    private var previousWasCR = false
    private var isFirstLine = true
    private var lineTooLong = false
    private var eventName = ""
    private var sawData = false
    private var matchesRefresh = false

    mutating func consume(byte: UInt8) -> Bool {
        let nextLine = byte == 10 || byte == 13
        defer { previousWasCR = byte == 13 }
        if byte == 10 && previousWasCR { return false }
        guard nextLine else {
            if line.count < 4096 {
                line.append(byte)
            } else {
                lineTooLong = true
            }
            return false
        }

        defer {
            line.removeAll(keepingCapacity: true)
            lineTooLong = false
            isFirstLine = false
        }
        if lineTooLong {
            eventName = "invalid"
            return false
        }
        var text = String(decoding: line, as: UTF8.self)
        if isFirstLine && text.first == "\u{FEFF}" {
            text.removeFirst()
        }
        return consume(text)
    }

    mutating func consume(_ line: String) -> Bool {
        if line.isEmpty {
            defer {
                eventName = ""
                sawData = false
                matchesRefresh = false
            }
            return matchesRefresh && (eventName.isEmpty || eventName == "message")
        }
        let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        var value = parts.count == 2 ? parts[1] : ""
        if value.first == " " { value.removeFirst() }
        switch parts[0] {
        case "data":
            matchesRefresh = !sawData && value == "refresh"
            sawData = true
        case "event":
            eventName = String(value)
        default:
            break
        }
        return false
    }
}
