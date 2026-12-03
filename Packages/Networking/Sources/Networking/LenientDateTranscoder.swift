import Foundation
import OpenAPIRuntime

/// El backend envía fechas ISO 8601 con y sin fracciones de segundo; aquí se aceptan ambas.
struct LenientDateTranscoder: DateTranscoder {
    func encode(_ date: Date) throws -> String {
        ISO8601DateFormatter().string(from: date)
    }

    func decode(_ dateString: String) throws -> Date {
        // El formateador no es Sendable, así que se crea en cada llamada.
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: dateString) { return date }

        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: dateString) { return date }

        throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Fecha ISO 8601 no válida"))
    }
}
