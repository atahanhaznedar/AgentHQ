// Build separately with Source/OfficeLighting.swift. All clocks and zones are synthetic.
import Foundation

@main
struct LightingSmoke {
    static func main() {
        let iso = ISO8601DateFormatter()
        func check(_ zone: String, _ instant: String, night: Bool, next: String) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: zone)!
            let now = iso.date(from: instant)!
            let expected = iso.date(from: next)!
            let context = "\(zone) at \(instant)"
            precondition(LightingMode.auto.isNight(at: now, calendar: calendar) == night, context)
            precondition(expected > now && LightingMode.auto.nextSwitch(after: now, calendar: calendar) == expected, context)
            precondition(LightingMode.auto.isNight(at: expected, calendar: calendar) != night, context)
            for mode in [LightingMode.day, .night] {
                precondition(mode.isNight(at: now, calendar: calendar) == (mode == .night), context)
                precondition(mode.nextSwitch(after: now, calendar: calendar) == nil, context)
            }
        }

        let nepal = "Asia/Kathmandu"
        let morning = "2026-12-31T07:00:00+05:45"
        let evening = "2026-12-31T19:00:00+05:45"
        let tomorrow = "2027-01-01T07:00:00+05:45"
        check(nepal, "2026-12-31T06:59:59+05:45", night: true, next: morning)
        check(nepal, morning, night: false, next: evening)
        check(nepal, "2026-12-31T18:59:59+05:45", night: false, next: evening)
        check(nepal, evening, night: true, next: tomorrow)
        check(nepal, "2027-01-01T00:00:00+05:45", night: true, next: tomorrow)

        // Same instant as the Nepal morning, still nighttime in Denmark.
        let denmark = "Europe/Copenhagen"
        check(denmark, morning, night: true, next: "2026-12-31T07:00:00+01:00")
        // The nights spanning the two clock changes are 11 and 13 hours long.
        check(denmark, "2026-03-28T19:00:00+01:00", night: true, next: "2026-03-29T07:00:00+02:00")
        check(denmark, "2026-10-24T19:00:00+02:00", night: true, next: "2026-10-25T07:00:00+01:00")
        print("PASS. Day and night boundaries, fixed modes, midnight, time zones and daylight saving.")
    }
}
