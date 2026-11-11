import Foundation
import Testing
@testable import KopfstimmeKit

@Suite("Core Support")
struct CoreSupportTests {
    @Test func jsonValueRoundTrip() throws {
        let value: JSONValue = [
            "type": "object",
            "properties": ["title": ["type": "string"], "count": ["type": "integer", "maximum": 5]],
            "required": ["title"],
            "additionalProperties": false,
            "ratio": 0.5,
            "nothing": .null,
        ]
        let data = try JSONEncoder().encode(value)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
        #expect(decoded == value)
        #expect(decoded["properties"]?["count"]?["maximum"]?.intValue == 5)
        #expect(decoded["additionalProperties"]?.boolValue == false)
        #expect(decoded["required"]?[0]?.stringValue == "title")
    }

    @Test func jsonValueEncodesIntegersWithoutFraction() throws {
        let value: JSONValue = ["maxItems": 5, "ratio": 1.5]
        let text = value.jsonString()
        #expect(text == #"{"maxItems":5,"ratio":1.5}"#)
    }

    @Test func jsonValueDistinguishesBoolAndNumber() throws {
        let decoded = try JSONDecoder().decode(JSONValue.self, from: Data(#"[true, 1, "1", null]"#.utf8))
        #expect(decoded == .array([.bool(true), .number(1), .string("1"), .null]))
    }

    @Test func decodesHTMLEntities() {
        #expect(HTMLText.decodeEntities("Apple &amp; Co &#8211; neu") == "Apple & Co – neu")
        #expect(HTMLText.decodeEntities("&#8220;Hallo&#8221; &#x2026;") == "“Hallo” …")
        #expect(HTMLText.decodeEntities("Gr&uuml;&szlig;e &hellip; &unknown; & allein") == "Grüße … &unknown; & allein")
        #expect(HTMLText.decodeEntities("ohne") == "ohne")
    }

    @Test func escapesHTML() {
        #expect(HTMLText.escapeText("a < b & c > d \"x\"") == "a &lt; b &amp; c &gt; d \"x\"")
        #expect(HTMLText.escapeAttribute("a\"b&c") == "a&quot;b&amp;c")
    }

    @Test func errorDescriptionsAreGerman() {
        #expect(KopfstimmeError.cancelled.errorDescription == "Abgebrochen.")
        #expect(KopfstimmeError.claude(type: "overloaded_error", message: "x").errorDescription?.contains("überlastet") == true)
        #expect(KopfstimmeError.wordpress(code: "rest_forbidden", message: "Nope &amp; no").errorDescription
                == "WordPress meldet: Nope & no (rest_forbidden)")
        #expect(KopfstimmeError.http(status: 401, message: "").errorDescription?.contains("Zugangsdaten") == true)
    }
}
