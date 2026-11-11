import Foundation

public struct CacheControl: Sendable, Encodable, Equatable {
    public var type: String
    public var ttl: String?

    public init(type: String = "ephemeral", ttl: String? = nil) {
        self.type = type
        self.ttl = ttl
    }

    /// {"type":"ephemeral"}
    public static let ephemeral5m = CacheControl()
    /// {"type":"ephemeral","ttl":"1h"}
    public static let ephemeral1h = CacheControl(ttl: "1h")

    private enum CodingKeys: String, CodingKey { case type, ttl }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(type, forKey: .type)
        try container.encodeIfPresent(ttl, forKey: .ttl)
    }
}

public enum ContentBlock: Sendable, Encodable, Equatable {
    case text(String, cache: CacheControl? = nil)
    case image(data: Data, mediaType: String)            // base64-kodiert beim Encoding
    case pdf(data: Data, title: String? = nil)            // type "document", source base64 application/pdf

    private enum CodingKeys: String, CodingKey {
        case type, text, source, title
        case cacheControl = "cache_control"
    }

    private enum SourceKeys: String, CodingKey {
        case type
        case mediaType = "media_type"
        case data
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text(let text, let cache):
            try container.encode("text", forKey: .type)
            try container.encode(text, forKey: .text)
            try container.encodeIfPresent(cache, forKey: .cacheControl)
        case .image(let data, let mediaType):
            try container.encode("image", forKey: .type)
            var source = container.nestedContainer(keyedBy: SourceKeys.self, forKey: .source)
            try source.encode("base64", forKey: .type)
            try source.encode(mediaType, forKey: .mediaType)
            try source.encode(data.base64EncodedString(), forKey: .data)
        case .pdf(let data, let title):
            try container.encode("document", forKey: .type)
            var source = container.nestedContainer(keyedBy: SourceKeys.self, forKey: .source)
            try source.encode("base64", forKey: .type)
            try source.encode("application/pdf", forKey: .mediaType)
            try source.encode(data.base64EncodedString(), forKey: .data)
            try container.encodeIfPresent(title, forKey: .title)
        }
    }
}

public struct ChatMessage: Sendable, Encodable, Equatable {
    public enum Role: String, Sendable, Encodable { case user, assistant }
    public var role: Role
    public var content: [ContentBlock]

    public init(role: Role, content: [ContentBlock]) {
        self.role = role
        self.content = content
    }

    public static func user(_ text: String) -> ChatMessage {
        ChatMessage(role: .user, content: [.text(text)])
    }

    public static func assistant(_ text: String) -> ChatMessage {
        ChatMessage(role: .assistant, content: [.text(text)])
    }
}

public struct ServerTool: Sendable, Encodable, Equatable {
    public var type: String
    public var name: String
    public var maxUses: Int?
    public var maxContentTokens: Int?

    public init(type: String, name: String, maxUses: Int? = nil, maxContentTokens: Int? = nil) {
        self.type = type
        self.name = name
        self.maxUses = maxUses
        self.maxContentTokens = maxContentTokens
    }

    /// Claude Web-Fetch-Server-Tool: {"type":"web_fetch_20260318","name":"web_fetch","max_uses":n,"max_content_tokens":m}
    public static func webFetch(maxUses: Int = 5, maxContentTokens: Int = 20_000) -> ServerTool {
        ServerTool(type: "web_fetch_20260318", name: "web_fetch", maxUses: maxUses, maxContentTokens: maxContentTokens)
    }

    private enum CodingKeys: String, CodingKey {
        case type, name
        case maxUses = "max_uses"
        case maxContentTokens = "max_content_tokens"
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(type, forKey: .type)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(maxUses, forKey: .maxUses)
        try container.encodeIfPresent(maxContentTokens, forKey: .maxContentTokens)
    }
}

public struct MessagesRequest: Sendable, Encodable {
    public var model: ClaudeModel
    public var maxTokens: Int
    public var system: [ContentBlock]          // nur .text
    public var messages: [ChatMessage]
    public var tools: [ServerTool]
    public var temperature: Double?
    /// Optionales JSON-Schema für Structured Outputs: output_config.format = {type:"json_schema", schema:…}
    public var jsonSchema: JSONValue?
    /// Wird vom Client gesetzt (stream()).
    var stream: Bool = false

    public init(model: ClaudeModel, maxTokens: Int = 8_000, system: [ContentBlock] = [],
                messages: [ChatMessage], tools: [ServerTool] = [], temperature: Double? = nil,
                jsonSchema: JSONValue? = nil) {
        self.model = model
        self.maxTokens = maxTokens
        self.system = system
        self.messages = messages
        self.tools = tools
        self.temperature = temperature
        self.jsonSchema = jsonSchema
    }

    private enum CodingKeys: String, CodingKey {
        case model
        case maxTokens = "max_tokens"
        case system, messages, tools, temperature
        case outputConfig = "output_config"
        case stream
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(model.rawValue, forKey: .model)
        try container.encode(maxTokens, forKey: .maxTokens)
        if !system.isEmpty {
            try container.encode(system, forKey: .system)
        }
        try container.encode(messages, forKey: .messages)
        if !tools.isEmpty {
            try container.encode(tools, forKey: .tools)
        }
        try container.encodeIfPresent(temperature, forKey: .temperature)
        if let schema = jsonSchema {
            let config: JSONValue = .object([
                "format": .object([
                    "type": .string("json_schema"),
                    "schema": schema,
                ])
            ])
            try container.encode(config, forKey: .outputConfig)
        }
        if stream {
            try container.encode(true, forKey: .stream)
        }
    }
}

public struct Usage: Sendable, Decodable, Equatable {
    public var inputTokens: Int
    public var outputTokens: Int
    public var cacheReadInputTokens: Int
    public var cacheCreationInputTokens: Int

    public init(inputTokens: Int = 0, outputTokens: Int = 0,
                cacheReadInputTokens: Int = 0, cacheCreationInputTokens: Int = 0) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadInputTokens = cacheReadInputTokens
        self.cacheCreationInputTokens = cacheCreationInputTokens
    }

    private enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheReadInputTokens = "cache_read_input_tokens"
        case cacheCreationInputTokens = "cache_creation_input_tokens"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        inputTokens = (try? container.decodeIfPresent(Int.self, forKey: .inputTokens)) ?? 0
        outputTokens = (try? container.decodeIfPresent(Int.self, forKey: .outputTokens)) ?? 0
        cacheReadInputTokens = (try? container.decodeIfPresent(Int.self, forKey: .cacheReadInputTokens)) ?? 0
        cacheCreationInputTokens = (try? container.decodeIfPresent(Int.self, forKey: .cacheCreationInputTokens)) ?? 0
    }

    /// geschätzte Kosten in USD (Preise: opus 4/20, sonnet 2/10, haiku 0.10/0.50 je 1 Mio.; Cache-Read 0.05×, Cache-Write 1h 2×)
    public func estimatedCostUSD(model: ClaudeModel) -> Double {
        let input = model.inputPricePerMillion
        let output = model.outputPricePerMillion
        let total = Double(inputTokens) * input
            + Double(outputTokens) * output
            + Double(cacheReadInputTokens) * input * 0.05
            + Double(cacheCreationInputTokens) * input * 2
        return total / 1_000_000
    }

    /// Summe zweier Usages (z. B. über mehrere Aufrufe).
    public static func + (lhs: Usage, rhs: Usage) -> Usage {
        Usage(inputTokens: lhs.inputTokens + rhs.inputTokens,
              outputTokens: lhs.outputTokens + rhs.outputTokens,
              cacheReadInputTokens: lhs.cacheReadInputTokens + rhs.cacheReadInputTokens,
              cacheCreationInputTokens: lhs.cacheCreationInputTokens + rhs.cacheCreationInputTokens)
    }
}

public struct MessagesResponse: Sendable {
    public var text: String        // alle Text-Blöcke verkettet
    public var stopReason: String?
    public var usage: Usage

    public init(text: String, stopReason: String?, usage: Usage) {
        self.text = text
        self.stopReason = stopReason
        self.usage = usage
    }
}

public enum StreamEvent: Sendable, Equatable {
    case textDelta(String)
    case usage(Usage)
    case stop(reason: String?)
}
