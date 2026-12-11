import Testing
@testable import UnderlayCore

@Test(arguments: [
  (nil as [String]?, SimpleRepeat.none), ([], .none),
  (["RRULE:FREQ=DAILY"], .daily), (["RRULE:FREQ=WEEKLY"], .weekly),
  (["RRULE:FREQ=MONTHLY"], .monthly), (["RRULE:FREQ=YEARLY"], .yearly)])
func mapsSimpleRules(input: [String]?, expected: SimpleRepeat) { #expect(SimpleRepeat(recurrence: input) == expected) }

@Test(arguments: [["RRULE:FREQ=WEEKLY;BYDAY=MO,WE"], ["RRULE:FREQ=DAILY;COUNT=5"],
                  ["RRULE:FREQ=WEEKLY;INTERVAL=2"], ["RRULE:FREQ=DAILY", "EXDATE:20261212T150000Z"]])
func complexRulesAreNil(input: [String]) { #expect(SimpleRepeat(recurrence: input) == nil) }

@Test func roundTrip() { for r in SimpleRepeat.allCases { #expect(SimpleRepeat(recurrence: r.recurrence) == r) } }
