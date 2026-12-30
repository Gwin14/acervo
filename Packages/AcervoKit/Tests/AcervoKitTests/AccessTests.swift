import Foundation
import Testing
@testable import AcervoKit

struct AccessTests {
    let free = Access(isPro: false), pro = Access(isPro: true)

    @Test func freeCollectionsStopAtTheLimit() {
        #expect(free.allowsCollection(owned: 0))
        #expect(free.allowsCollection(owned: Access.freeCollections - 1))
        #expect(!free.allowsCollection(owned: Access.freeCollections))
        // Someone whose plan ended keeps everything and only stops creating.
        #expect(!free.allowsCollection(owned: 40))
        #expect(pro.allowsCollection(owned: 400))
    }

    @Test func feedsStopAtTheLimit() {
        #expect(free.allowsFeed(following: Access.freeFeeds - 1))
        #expect(!free.allowsFeed(following: Access.freeFeeds))
        #expect(pro.allowsFeed(following: 90))
    }

    @Test func whatIsSharedStaysShared() {
        #expect(free.allowsSharing(isAlreadyShared: true))
        #expect(!free.allowsSharing(isAlreadyShared: false))
        #expect(pro.allowsSharing(isAlreadyShared: false))
        #expect(!free.allowsSmartCollection)
        #expect(pro.allowsSmartCollection)
    }

    @Test func questionsComeBackEveryMonth() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let end = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23)))
        let next = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 1)))
        let sameMonthNextYear = try #require(calendar.date(from: DateComponents(year: 2027, month: 12, day: 2)))
        var meter = QuestionMeter()
        for _ in 0..<Access.freeQuestions { meter.add(on: end, calendar: calendar) }
        #expect(!free.allowsQuestion(asked: meter.asked(on: end, calendar: calendar)))
        #expect(free.questionsLeft(asked: meter.asked(on: next, calendar: calendar)) == Access.freeQuestions)
        #expect(meter.asked(on: sameMonthNextYear, calendar: calendar) == 0)
        meter.add(on: next, calendar: calendar)
        #expect(meter.asked(on: next, calendar: calendar) == 1)
        #expect(pro.questionsLeft(asked: 500) == nil)
    }
}
