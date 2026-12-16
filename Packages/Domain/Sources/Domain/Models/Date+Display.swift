import Foundation

/// Fechas tal como se muestran en la app, sin depender del idioma del dispositivo.
public extension Date {
    /// `dd/MM/yyyy`
    func displayDate(timeZone: TimeZone = .current) -> String {
        formatted(Date.VerbatimFormatStyle(
            format: "\(day: .twoDigits)/\(month: .twoDigits)/\(year: .defaultDigits)",
            timeZone: timeZone,
            calendar: Calendar(identifier: .gregorian)
        ))
    }

    /// `dd/MM/yyyy HH:mm`
    func displayDateTime(timeZone: TimeZone = .current) -> String {
        formatted(Date.VerbatimFormatStyle(
            format: "\(day: .twoDigits)/\(month: .twoDigits)/\(year: .defaultDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            timeZone: timeZone,
            calendar: Calendar(identifier: .gregorian)
        ))
    }
}
