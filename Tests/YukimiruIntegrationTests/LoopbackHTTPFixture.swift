import Foundation
import Network
import YukimiruCore

/// Serves one GET response per connection on an ephemeral loopback port.
final class LoopbackHTTPFixture: Sendable {
    struct Request: Sendable {
        let url: URLComponents
        let headers: [String: String]

        var query: [String: String] {
            Dictionary(url.queryItems?.compactMap { item in item.value.map { (item.name, $0) } } ?? []) { _, value in value }
        }

        init?(_ head: String) {
            let lines = head.components(separatedBy: "\r\n")
            guard let requestLine = lines.first else { return nil }
            let fields = requestLine.split(separator: " ")
            guard fields.count == 3, fields[0] == "GET",
                let url = URLComponents(string: String(fields[1]))
            else { return nil }
            self.url = url
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                let parts = line.split(separator: ":", maxSplits: 1)
                if parts.count == 2 {
                    headers[parts[0].lowercased()] = parts[1].trimmingCharacters(in: .whitespaces)
                }
            }
            self.headers = headers
        }
    }

    struct Response: Sendable {
        let body: String
        var status = 200
        var contentType = "application/json"
        var headers: [String: String] = [:]

        var bytes: Data {
            var head = [
                "HTTP/1.1 \(status) Fixture",
                "Content-Type: \(contentType)",
                "Content-Length: \(body.utf8.count)",
                "Connection: close",
            ]
            head += headers.map { "\($0.key): \($0.value)" }
            return Data((head.joined(separator: "\r\n") + "\r\n\r\n" + body).utf8)
        }
    }

    private enum FixtureError: Error {
        case listenerStopped
        case missingPort
    }

    let url: URL
    private let listener: NWListener

    private init(url: URL, listener: NWListener) {
        self.url = url
        self.listener = listener
    }

    static func start(handler: @escaping @Sendable (Request) -> Response) async throws -> LoopbackHTTPFixture {
        let queue = DispatchQueue(label: "yukimiru-integration-http")
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            receive(on: connection, pending: Data(), handler: handler)
        }
        return try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    guard let port = listener.port,
                        let url = URL(string: "http://127.0.0.1:\(port.rawValue)")
                    else {
                        listener.cancel()
                        continuation.resume(throwing: FixtureError.missingPort)
                        return
                    }
                    continuation.resume(returning: LoopbackHTTPFixture(url: url, listener: listener))
                case .waiting(let error), .failed(let error):
                    listener.stateUpdateHandler = nil
                    listener.cancel()
                    continuation.resume(throwing: error)
                case .cancelled:
                    listener.stateUpdateHandler = nil
                    continuation.resume(throwing: FixtureError.listenerStopped)
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    deinit { listener.cancel() }

    private static func receive(
        on connection: NWConnection,
        pending: Data,
        handler: @escaping @Sendable (Request) -> Response
    ) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8_192) { bytes, _, isComplete, error in
            var requestData = pending
            if let bytes { requestData += bytes }
            if let end = requestData.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: requestData[..<end.lowerBound], as: UTF8.self)
                let response = Request(head).map(handler) ?? Response(body: "Malformed request", status: 400)
                connection.send(content: response.bytes, completion: .contentProcessed { _ in connection.cancel() })
            } else if isComplete || error != nil || requestData.count > 16_384 {
                connection.cancel()
            } else {
                receive(on: connection, pending: requestData, handler: handler)
            }
        }
    }

    func withClient(_ action: (YukimiruAPI) async throws -> Void) async rethrows {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        try await action(YukimiruAPI(baseURL: url, deviceID: "roof-02", session: session))
    }
}
