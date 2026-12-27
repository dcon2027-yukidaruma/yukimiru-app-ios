import Foundation

public enum ReadingSource: String, CaseIterable, Codable, Sendable {
    case measured
    case simulation

    public var title: String {
        switch self {
        case .measured: "実測"
        case .simulation: "デモ・再生"
        }
    }
}

public enum SensorState: String, CaseIterable, Codable, Sendable {
    case ok
    case uncalibrated
    case notConnected = "not_connected"
    case readError = "read_error"
    case missing
}

public enum JSONValue: Decodable, Equatable, Sendable {
    case number(Double)
    case object([String: JSONValue])
    case string(String)
    case bool(Bool)
    case array([JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let bool = try? value.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? value.decode(Double.self) {
            self = .number(number)
        } else if let string = try? value.decode(String.self) {
            self = .string(string)
        } else if let object = try? value.decode([String: JSONValue].self) {
            self = .object(object)
        } else {
            self = .array(try value.decode([JSONValue].self))
        }
    }

    public var number: Double? {
        guard case .number(let value) = self else { return nil }
        return value
    }

    public subscript(key: String) -> JSONValue? {
        guard case .object(let object) = self else { return nil }
        return object[key]
    }
}

public struct Reading: Decodable, Equatable, Sendable {
    public let status: String
    public let values: [String: JSONValue]?
    public let error: String?

    public init(status: String, values: [String: JSONValue]? = nil, error: String? = nil) {
        self.status = status
        self.values = values
        self.error = error
    }
}

public struct Sample: Decodable, Equatable, Sendable {
    public let deviceID: String
    public let observedAt: Date
    public let source: ReadingSource
    public let readings: [String: Reading]

    public init(deviceID: String, observedAt: Date, source: ReadingSource, readings: [String: Reading]) {
        self.deviceID = deviceID
        self.observedAt = observedAt
        self.source = source
        self.readings = readings
    }

    private enum CodingKeys: String, CodingKey {
        case deviceID = "device_id"
        case observedAt = "observed_at"
        case source, readings
    }
}

public struct Candidate: Decodable, Equatable, Sendable {
    public let date: String
    public let status: String
    public let reason: String
    public let source: String
    public let uncertainty: String

    public init(date: String, status: String, reason: String, source: String, uncertainty: String) {
        self.date = date
        self.status = status
        self.reason = reason
        self.source = source
        self.uncertainty = uncertainty
    }
}

public struct Dashboard: Decodable, Equatable, Sendable {
    public let deviceID: String
    public let source: ReadingSource
    public let latest: Sample?
    public let history: [Sample]
    public let candidates: [Candidate]
    public let stale: Bool
    public let serverTime: Date?
    public let sensorStates: [String: SensorState]

    public init(
        deviceID: String,
        source: ReadingSource,
        latest: Sample?,
        history: [Sample] = [],
        candidates: [Candidate] = [],
        stale: Bool,
        serverTime: Date? = nil,
        sensorStates: [String: SensorState]
    ) {
        self.deviceID = deviceID
        self.source = source
        self.latest = latest
        self.history = history
        self.candidates = candidates
        self.serverTime = serverTime
        self.sensorStates = sensorStates
        if let latest, let serverTime {
            self.stale = stale || serverTime.timeIntervalSince(latest.observedAt) > 600
        } else {
            self.stale = stale || latest == nil
        }
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            deviceID: fields.decode(String.self, forKey: .deviceID),
            source: fields.decode(ReadingSource.self, forKey: .source),
            latest: fields.decodeIfPresent(Sample.self, forKey: .latest),
            history: fields.decode([Sample].self, forKey: .history),
            candidates: fields.decode([Candidate].self, forKey: .candidates),
            stale: fields.decode(Bool.self, forKey: .stale),
            serverTime: fields.decodeIfPresent(Date.self, forKey: .serverTime),
            sensorStates: fields.decode([String: SensorState].self, forKey: .sensorStates)
        )
    }

    private enum CodingKeys: String, CodingKey {
        case deviceID = "device_id"
        case source, latest, history, candidates, stale
        case serverTime = "server_time"
        case sensorStates = "sensor_states"
    }
}

public enum WeatherStatus: String, Decodable, Sendable {
    case fresh, stale, unavailable
}

public struct WeatherForecast: Decodable, Equatable, Sendable {
    public static let openMeteoURL = URL(string: "https://open-meteo.com/")!

    public let status: WeatherStatus
    public let location: String
    public let provider: String
    public let sourceURL: URL
    public let fetchedAt: Date?
    public let days: [WeatherDay]
    public let current: WeatherCurrent?
    public let hours: [WeatherHour]
    public let laterHours: [WeatherHour]

    public init(
        status: WeatherStatus,
        location: String,
        provider: String = "Open-Meteo",
        sourceURL: URL = openMeteoURL,
        fetchedAt: Date? = nil,
        days: [WeatherDay],
        current: WeatherCurrent? = nil,
        hours: [WeatherHour] = [],
        laterHours: [WeatherHour] = []
    ) {
        self.status = status
        self.location = location
        self.provider = provider
        self.sourceURL = sourceURL
        self.fetchedAt = fetchedAt
        self.days = days
        self.current = current
        self.hours = hours
        self.laterHours = laterHours
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            status: fields.decode(WeatherStatus.self, forKey: .status),
            location: fields.decode(String.self, forKey: .location),
            provider: fields.decode(String.self, forKey: .provider),
            sourceURL: fields.decode(URL.self, forKey: .sourceURL),
            fetchedAt: fields.decodeIfPresent(Date.self, forKey: .fetchedAt),
            days: fields.decode([WeatherDay].self, forKey: .days),
            current: fields.decodeIfPresent(WeatherCurrent.self, forKey: .current),
            hours: fields.decodeIfPresent([WeatherHour].self, forKey: .hours) ?? [],
            laterHours: fields.decodeIfPresent([WeatherHour].self, forKey: .laterHours) ?? []
        )
    }

    private enum CodingKeys: String, CodingKey {
        case status, location, provider, days, current, hours
        case sourceURL = "source_url"
        case fetchedAt = "fetched_at"
        case laterHours = "later_hours"
    }
}

public struct WeatherDay: Decodable, Equatable, Sendable {
    public let date: String
    public let weatherCode: Int?
    public let temperatureMinC: Double?
    public let temperatureMaxC: Double?
    public let snowfallCm: Double?
    public let precipitationProbabilityPercent: Double?
    public let windGustMaxMS: Double?

    public init(
        date: String,
        weatherCode: Int? = nil,
        temperatureMinC: Double? = nil,
        temperatureMaxC: Double? = nil,
        snowfallCm: Double? = nil,
        precipitationProbabilityPercent: Double? = nil,
        windGustMaxMS: Double? = nil
    ) {
        self.date = date
        self.weatherCode = weatherCode
        self.temperatureMinC = temperatureMinC
        self.temperatureMaxC = temperatureMaxC
        self.snowfallCm = snowfallCm
        self.precipitationProbabilityPercent = precipitationProbabilityPercent
        self.windGustMaxMS = windGustMaxMS
    }

    private enum CodingKeys: String, CodingKey {
        case date
        case weatherCode = "weather_code"
        case temperatureMinC = "temperature_min_c"
        case temperatureMaxC = "temperature_max_c"
        case snowfallCm = "snowfall_cm"
        case precipitationProbabilityPercent = "precipitation_probability_percent"
        case windGustMaxMS = "wind_gust_max_m_s"
    }
}

public struct WeatherCurrent: Decodable, Equatable, Sendable {
    public let time: Date
    public let weatherCode: Int?
    public let temperatureC: Double?
    public let windSpeedMS: Double?
    public let windGustMS: Double?

    public init(
        time: Date,
        weatherCode: Int? = nil,
        temperatureC: Double? = nil,
        windSpeedMS: Double? = nil,
        windGustMS: Double? = nil
    ) {
        self.time = time
        self.weatherCode = weatherCode
        self.temperatureC = temperatureC
        self.windSpeedMS = windSpeedMS
        self.windGustMS = windGustMS
    }

    private enum CodingKeys: String, CodingKey {
        case time
        case weatherCode = "weather_code"
        case temperatureC = "temperature_c"
        case windSpeedMS = "wind_speed_m_s"
        case windGustMS = "wind_gust_m_s"
    }
}

public struct WeatherHour: Decodable, Equatable, Sendable {
    public let time: Date
    public let weatherCode: Int?
    public let temperatureC: Double?
    public let snowfallCm: Double?
    public let precipitationProbabilityPercent: Double?
    public let windGustMS: Double?

    public init(
        time: Date,
        weatherCode: Int? = nil,
        temperatureC: Double? = nil,
        snowfallCm: Double? = nil,
        precipitationProbabilityPercent: Double? = nil,
        windGustMS: Double? = nil
    ) {
        self.time = time
        self.weatherCode = weatherCode
        self.temperatureC = temperatureC
        self.snowfallCm = snowfallCm
        self.precipitationProbabilityPercent = precipitationProbabilityPercent
        self.windGustMS = windGustMS
    }

    private enum CodingKeys: String, CodingKey {
        case time
        case weatherCode = "weather_code"
        case temperatureC = "temperature_c"
        case snowfallCm = "snowfall_cm"
        case precipitationProbabilityPercent = "precipitation_probability_percent"
        case windGustMS = "wind_gust_m_s"
    }
}

public enum RecommendationStatus: String, Decodable, Sendable {
    case candidate
    case notReached = "not_reached"
    case alreadyReached = "already_reached"
    case noSlot = "no_slot"
    case unavailable
}

public struct SnowRemovalRecommendation: Decodable, Equatable, Sendable {
    public let deviceID: String?
    public let source: ReadingSource
    public let modelSource: String?
    public let modelVersion: String?
    public let uncertainty: String
    public let asOf: Date?
    public let status: RecommendationStatus
    public let reason: String?
    public let candidate: RecommendationSlot?
    public let weatherReference: RecommendationWindow?
    public let slots: [RecommendationSlot]
    public let latest: RecommendationReading?

    private enum CodingKeys: String, CodingKey {
        case deviceID = "device_id"
        case source
        case modelSource = "model_source"
        case modelVersion = "model_version"
        case uncertainty
        case asOf = "as_of"
        case status, reason, candidate
        case weatherReference = "weather_reference"
        case slots, latest
    }
}

public struct RecommendationWindow: Decodable, Equatable, Sendable {
    public let start: Date
    public let end: Date
}

public struct RecommendationSlot: Decodable, Equatable, Sendable {
    public let start: Date
    public let end: Date
    public let score: Double
    public let beforeLimit: Bool

    private enum CodingKeys: String, CodingKey {
        case start, end, score
        case beforeLimit = "before_limit"
    }
}

public struct RecommendationReading: Decodable, Equatable, Sendable {
    public let observedAt: Date
    public let snowMassKg: Double?
    public let distanceCm: Double?
    public let probeTemperatureC: Double?
    public let airTemperatureC: Double?
    public let humidityPercent: Double?

    private enum CodingKeys: String, CodingKey {
        case observedAt = "observed_at"
        case snowMassKg = "snow_mass_kg"
        case distanceCm = "distance_cm"
        case probeTemperatureC = "probe_temperature_c"
        case airTemperatureC = "air_temperature_c"
        case humidityPercent = "humidity_percent"
    }
}
