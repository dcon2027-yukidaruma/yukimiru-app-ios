#if DEBUG && targetEnvironment(simulator)
    import Foundation

    @MainActor
    enum UITestEnvironment {
        static func makeRootController() -> YukimiruTabBarController? {
            guard let sessionID = ProcessInfo.processInfo.environment["YUKIMIRU_UI_TEST_SESSION"],
                let identifier = UUID(uuidString: sessionID)
            else { return nil }

            let suiteName = "com.iy0306.yukimiru.uitest.\(identifier.uuidString)"
            guard let preferences = UserDefaults(suiteName: suiteName) else {
                preconditionFailure("Could not isolate the UI test preferences")
            }
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [FixtureURLProtocol.self]
            let api = YukimiruAPI(
                baseURL: URL(string: "https://yukimiru-ui-test.invalid")!,
                session: URLSession(configuration: configuration)
            )
            return YukimiruTabBarController(api: api, preferences: preferences)
        }
    }

    private final class FixtureURLProtocol: URLProtocol {
        override class func canInit(with request: URLRequest) -> Bool { true }

        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            guard let url = request.url, url.host == "yukimiru-ui-test.invalid",
                request.httpMethod == "GET",
                let response = Self.response(for: url)
            else {
                client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
                return
            }
            client?.urlProtocol(self, didReceive: response.headers, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: response.body)
            client?.urlProtocolDidFinishLoading(self)
        }

        override func stopLoading() {}

        private static func response(for url: URL) -> (headers: HTTPURLResponse, body: Data)? {
            let sourceValue = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "source" })?.value
            let source = sourceValue.flatMap(ReadingSource.init(rawValue:)) ?? .measured
            let now = Date.now.formatted(.iso8601)
            let deviceID = YukimiruAPI.defaultDeviceID
            let status: Int
            let body: String

            switch url.path {
            case "/api/v1/dashboard":
                status = 200
                let temperature = source == .measured ? -5.4 : -3.2
                body = """
                    {
                      "device_id": "\(deviceID)", "source": "\(source.rawValue)", "stale": false,
                      "latest": {
                        "device_id": "\(deviceID)", "source": "\(source.rawValue)", "observed_at": "\(now)",
                        "readings": {
                          "am2302": {"status": "ok", "values": {"temperature_c": \(temperature), "humidity_percent": 75}},
                          "hc_sr04": {"status": "ok", "values": {"distance_cm": 115}}
                        }
                      },
                      "history": [], "candidates": [], "server_time": "\(now)",
                      "sensor_states": {"am2302": "ok", "hc_sr04": "ok"}
                    }
                    """
            case "/api/v1/weather":
                status = 200
                body = """
                    {
                      "status": "unavailable", "location": "新潟県長岡市周辺", "provider": "Open-Meteo",
                      "source_url": "https://open-meteo.com/", "days": []
                    }
                    """
            case "/api/v1/snow-removal/recommendation":
                status = 200
                body = """
                    {
                      "device_id": "\(deviceID)", "source": "\(source.rawValue)",
                      "uncertainty": "unvalidated_on_real_snow", "status": "unavailable", "slots": []
                    }
                    """
            case "/api/v1/history/view":
                status = 200
                body = """
                    {"revision":"1","server_time":"\(now)","reset":true,"step":60,"buckets":[],"records":[],"page":0}
                    """
            case "/api/v1/events":
                status = 503
                body = "{}"
            default:
                return nil
            }

            guard
                let headers = HTTPURLResponse(
                    url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]
                )
            else { return nil }
            return (headers, Data(body.utf8))
        }
    }
#endif
