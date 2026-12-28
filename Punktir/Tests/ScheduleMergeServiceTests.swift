import XCTest
@testable import Punktir

final class ScheduleMergeServiceTests: XCTestCase {
    private let now = TestTime.minsk("2026-12-28", 12, 0)
    private let oldFetch = TestTime.minsk("2026-12-28", 8, 0)
    private let newFetch = TestTime.minsk("2026-12-28", 11, 0)

    // MARK: - Вспомогательные сегменты

    private func liveSvetlogorskGomel(
        price: Double = 8.42,
        departureMinute: Int = 45,
        durationMinutes: Int = 65,
        fetchedAt: Date? = nil
    ) -> TrainSegment {
        makeSegment(
            id: "2026-12-29-642-svetlogorsk-gomel",
            number: "642",
            from: "svetlogorsk",
            to: "gomel",
            dayKey: "2026-12-29",
            departureHour: 6,
            departureMinute: departureMinute,
            durationMinutes: durationMinutes,
            price: price,
            dataStatus: .live,
            dataMethod: .web,
            fetchedAt: fetchedAt ?? newFetch
        )
    }

    private func liveZhlobinGomel(fetchedAt: Date? = nil) -> TrainSegment {
        makeSegment(
            id: "2026-12-29-604-zhlobin-gomel",
            number: "604",
            from: "zhlobin",
            to: "gomel",
            dayKey: "2026-12-29",
            departureHour: 8,
            departureMinute: 10,
            durationMinutes: 180,
            price: 7.80,
            dataStatus: .live,
            dataMethod: .web,
            fetchedAt: fetchedAt ?? oldFetch
        )
    }

    private func manualSvetlogorskKalinkovichi() -> TrainSegment {
        makeSegment(
            id: "2026-12-29-650-svetlogorsk-kalinkovichi",
            number: "650",
            from: "svetlogorsk",
            to: "kalinkovichi",
            dayKey: "2026-12-29",
            departureHour: 7,
            departureMinute: 0,
            durationMinutes: 80,
            price: 4.00
        )
    }

    // MARK: - Успешное обновление

    func testFullSuccessReplacesPairAndReportsPriceChange() throws {
        let old = liveSvetlogorskGomel(price: 8.42, fetchedAt: oldFetch)
        let previous = makeSnapshot(segments: [old], status: .live, method: .web, fetchedAt: oldFetch)
        let key = pairKey(for: old)
        let updated = liveSvetlogorskGomel(price: 9.00)
        let result = makeFetchResult(segments: [updated], attempted: [key], succeeded: [key], fetchedAt: newFetch)

        let outcome = ScheduleMerger.merge(previous: previous, result: result, now: now)

        XCTAssertEqual(outcome.snapshot.status, .live)
        XCTAssertEqual(outcome.snapshot.method, .web)
        XCTAssertEqual(outcome.snapshot.fetchedAt, newFetch)
        XCTAssertEqual(outcome.snapshot.source, "Белорусская железная дорога")
        XCTAssertEqual(outcome.snapshot.sourceURL, "https://pass.rw.by/")
        XCTAssertEqual(outcome.snapshot.segments.count, 1)
        let segment = try XCTUnwrap(outcome.snapshot.segments.first)
        XCTAssertEqual(segment.id, updated.id)
        XCTAssertEqual(try XCTUnwrap(segment.minPrice), 9.00, accuracy: 0.0001)
        XCTAssertEqual(segment.dataStatus, .live)

        XCTAssertEqual(outcome.bannerText, "Расписание обновлено: 1 из 1 страниц. Изменились цены: 1.")
        XCTAssertTrue(outcome.snapshot.note.hasPrefix("Загружено страниц: 1 из 1."))
        XCTAssertTrue(outcome.snapshot.note.contains("Цены изменились в 1 сегментах."))

        let record = outcome.record
        XCTAssertEqual(record.date, now)
        XCTAssertEqual(record.status, .live)
        XCTAssertEqual(record.method, .web)
        XCTAssertEqual(record.attemptedPairs, 1)
        XCTAssertEqual(record.succeededPairs, 1)
        XCTAssertEqual(record.failedPairs, 0)
        XCTAssertEqual(record.scheduleChangedSegments, 0)
        XCTAssertEqual(record.message, outcome.snapshot.note)
        XCTAssertEqual(record.priceChanges.count, 1)
        let change = try XCTUnwrap(record.priceChanges.first)
        XCTAssertEqual(change.segmentID, updated.id)
        XCTAssertEqual(change.trainNumber, "642")
        XCTAssertEqual(change.routeDescription, "svetlogorsk → gomel")
        XCTAssertEqual(try XCTUnwrap(change.oldPrice), 8.42, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(change.newPrice), 9.00, accuracy: 0.0001)
    }

    func testSuccessWithoutPriceChangeUsesBaseBannerAndReportsTimeChange() {
        let old = liveSvetlogorskGomel(price: 8.42, departureMinute: 45, fetchedAt: oldFetch)
        let previous = makeSnapshot(segments: [old], status: .live, method: .web, fetchedAt: oldFetch)
        let key = pairKey(for: old)
        let updated = liveSvetlogorskGomel(price: 8.42, departureMinute: 50)
        let result = makeFetchResult(segments: [updated], attempted: [key], succeeded: [key], fetchedAt: newFetch)

        let outcome = ScheduleMerger.merge(previous: previous, result: result, now: now)

        XCTAssertEqual(outcome.bannerText, "Расписание обновлено: 1 из 1 страниц.")
        XCTAssertEqual(outcome.snapshot.status, .live)
        XCTAssertTrue(outcome.snapshot.note.hasPrefix("Загружено страниц: 1 из 1."))
        XCTAssertFalse(outcome.snapshot.note.contains("Цены изменились"))
        XCTAssertTrue(outcome.snapshot.note.contains("Время отправления или прибытия изменилось в 1 сегментах."))
        XCTAssertEqual(outcome.record.priceChanges.count, 0)
        XCTAssertEqual(outcome.record.scheduleChangedSegments, 1)
        XCTAssertEqual(outcome.snapshot.segments.first?.departure, TestTime.minsk("2026-12-29", 6, 50))
    }

    // MARK: - Частичное обновление

    func testPartialUpdateMarksFailedLiveAsCachedAndKeepsManual() throws {
        let liveA = liveSvetlogorskGomel(price: 8.42, fetchedAt: oldFetch)
        let liveB = liveZhlobinGomel()
        let manualC = manualSvetlogorskKalinkovichi()
        let previous = makeSnapshot(segments: [liveA, liveB, manualC], status: .live, method: .web, fetchedAt: oldFetch)

        let keyA = pairKey(for: liveA)
        let keyB = pairKey(for: liveB)
        let newA = liveSvetlogorskGomel(price: 8.42)
        let result = makeFetchResult(
            segments: [newA],
            attempted: [keyA, keyB],
            succeeded: [keyA],
            errors: ["Жлобин → Гомель: проверка браузера"],
            fetchedAt: newFetch,
            anyChallenge: true
        )

        let outcome = ScheduleMerger.merge(previous: previous, result: result, now: now)

        XCTAssertEqual(outcome.snapshot.status, .cached)
        XCTAssertEqual(outcome.snapshot.segments.count, 3)
        let byID = Dictionary(uniqueKeysWithValues: outcome.snapshot.segments.map { ($0.id, $0) })
        XCTAssertEqual(byID[liveA.id]?.dataStatus, .live)
        XCTAssertEqual(byID[liveA.id]?.fetchedAt, newFetch)
        XCTAssertEqual(byID[liveB.id]?.dataStatus, .cached)
        XCTAssertEqual(byID[liveB.id]?.fetchedAt, oldFetch)
        XCTAssertEqual(byID[manualC.id]?.dataStatus, .manual)
        XCTAssertNotNil(byID[manualC.id], "Не затронутая запросом ручная пара должна сохраниться")
        XCTAssertEqual(outcome.snapshot.segments.map(\.trainNumber), ["642", "650", "604"])

        XCTAssertEqual(outcome.bannerText, "Частичное обновление: 1 из 2 страниц. Неудачные данные помечены как кэш.")
        XCTAssertTrue(outcome.snapshot.note.hasPrefix("Загружено страниц: 1 из 2."))
        XCTAssertTrue(outcome.snapshot.note.contains("Не удалось загрузить: 1."))
        XCTAssertTrue(outcome.snapshot.note.contains("Данные по этим парам оставлены из кэша."))
        XCTAssertTrue(outcome.snapshot.note.contains("Жлобин → Гомель: проверка браузера"))

        let record = outcome.record
        XCTAssertEqual(record.status, .cached)
        XCTAssertEqual(record.method, .web)
        XCTAssertEqual(record.attemptedPairs, 2)
        XCTAssertEqual(record.succeededPairs, 1)
        XCTAssertEqual(record.failedPairs, 1)
        XCTAssertEqual(record.date, now)
        XCTAssertEqual(record.priceChanges.count, 0)
    }

    func testManualAndLiveAttemptedWithoutSuccessKeepHonestStatuses() {
        let liveA = liveSvetlogorskGomel(fetchedAt: oldFetch)
        let manualC = manualSvetlogorskKalinkovichi()
        let previous = makeSnapshot(segments: [liveA, manualC], status: .cached, method: .web, fetchedAt: oldFetch)
        let result = makeFetchResult(
            segments: [],
            attempted: [pairKey(for: liveA), pairKey(for: manualC)],
            succeeded: [],
            errors: ["первая ошибка", "вторая ошибка"],
            fetchedAt: newFetch
        )

        let outcome = ScheduleMerger.merge(previous: previous, result: result, now: now)

        XCTAssertEqual(outcome.snapshot.status, .cached)
        let byID = Dictionary(uniqueKeysWithValues: outcome.snapshot.segments.map { ($0.id, $0) })
        XCTAssertEqual(byID[liveA.id]?.dataStatus, .cached)
        XCTAssertEqual(byID[manualC.id]?.dataStatus, .manual, "Ручной снимок не должен превращаться в кэш или live")
        XCTAssertEqual(outcome.bannerText, "Частичное обновление: 0 из 2 страниц. Неудачные данные помечены как кэш.")
        XCTAssertTrue(outcome.snapshot.note.hasPrefix("Загружено страниц: 0 из 2."))
        XCTAssertTrue(outcome.snapshot.note.contains("Не удалось загрузить: 2."))
        XCTAssertTrue(outcome.snapshot.note.contains("первая ошибка; вторая ошибка"))
    }

    // MARK: - Честное «поездов нет» и нетронутый ручной снимок

    func testSuccessfulPairWithNoTrainsRemovesOldSegmentsAndBecomesUnavailable() {
        let old = liveSvetlogorskGomel(fetchedAt: oldFetch)
        let previous = makeSnapshot(segments: [old], status: .live, method: .web, fetchedAt: oldFetch)
        let key = pairKey(for: old)
        let result = makeFetchResult(segments: [], attempted: [key], succeeded: [key], fetchedAt: newFetch)

        let outcome = ScheduleMerger.merge(previous: previous, result: result, now: now)

        XCTAssertTrue(outcome.snapshot.segments.isEmpty)
        XCTAssertEqual(outcome.snapshot.status, .unavailable)
        XCTAssertEqual(outcome.snapshot.method, .web)
        XCTAssertEqual(outcome.snapshot.fetchedAt, newFetch)
        XCTAssertEqual(outcome.bannerText, "Расписание обновлено: 1 из 1 страниц.")
        XCTAssertTrue(outcome.snapshot.note.hasPrefix("Загружено страниц: 1 из 1."))
        XCTAssertFalse(outcome.snapshot.note.contains("Цены изменились"))
        XCTAssertEqual(outcome.record.status, .unavailable)
        XCTAssertEqual(outcome.record.failedPairs, 0)
        XCTAssertEqual(outcome.record.priceChanges.count, 0)
    }

    func testUntouchedManualSnapshotStaysManual() {
        let manualC = manualSvetlogorskKalinkovichi()
        let previous = makeSnapshot(segments: [manualC], status: .manual, method: .bundled, fetchedAt: oldFetch)
        let result = makeFetchResult(segments: [], attempted: [], succeeded: [], fetchedAt: newFetch)

        let outcome = ScheduleMerger.merge(previous: previous, result: result, now: now)

        XCTAssertEqual(outcome.snapshot.status, .manual)
        XCTAssertEqual(outcome.snapshot.segments.count, 1)
        XCTAssertEqual(outcome.snapshot.segments.first?.dataStatus, .manual)
        XCTAssertEqual(outcome.bannerText, "Расписание обновлено: 0 из 0 страниц.")
        XCTAssertTrue(outcome.snapshot.note.hasPrefix("Загружено страниц: 0 из 0."))
        XCTAssertEqual(outcome.record.status, .manual)
        XCTAssertEqual(outcome.record.attemptedPairs, 0)
    }

    // MARK: - Примечание и порядок

    func testNoteIncludesOnlyFirstThreeErrors() {
        let manualC = manualSvetlogorskKalinkovichi()
        let previous = makeSnapshot(segments: [manualC], status: .manual, method: .bundled, fetchedAt: oldFetch)
        let result = makeFetchResult(
            segments: [],
            attempted: [pairKey(for: manualC)],
            succeeded: [],
            errors: ["ошибка 1", "ошибка 2", "ошибка 3", "ошибка 4"],
            fetchedAt: newFetch
        )

        let outcome = ScheduleMerger.merge(previous: previous, result: result, now: now)

        XCTAssertEqual(outcome.snapshot.status, .manual)
        XCTAssertTrue(outcome.snapshot.note.contains("ошибка 1; ошибка 2; ошибка 3"))
        XCTAssertFalse(outcome.snapshot.note.contains("ошибка 4"))
        XCTAssertEqual(outcome.bannerText, "Частичное обновление: 0 из 1 страниц. Неудачные данные помечены как кэш.")
    }

    func testMergedSegmentsAreSortedByDepartureThenTrainNumber() {
        let kept = manualSvetlogorskKalinkovichi()
        let previous = makeSnapshot(segments: [kept], status: .manual, method: .bundled, fetchedAt: oldFetch)
        let newKey = SchedulePairKey(fromStationID: "svetlogorsk", toStationID: "gomel", dayKey: "2026-12-29")
        let first = makeSegment(
            id: "2026-12-29-600-svetlogorsk-gomel",
            number: "600",
            from: "svetlogorsk",
            to: "gomel",
            dayKey: "2026-12-29",
            departureHour: 6,
            departureMinute: 45,
            durationMinutes: 65,
            price: 8.00,
            dataStatus: .live,
            dataMethod: .web,
            fetchedAt: newFetch
        )
        let second = makeSegment(
            id: "2026-12-29-601-svetlogorsk-gomel",
            number: "601",
            from: "svetlogorsk",
            to: "gomel",
            dayKey: "2026-12-29",
            departureHour: 6,
            departureMinute: 45,
            durationMinutes: 65,
            price: 8.50,
            dataStatus: .live,
            dataMethod: .web,
            fetchedAt: newFetch
        )
        let result = makeFetchResult(segments: [second, first], attempted: [newKey], succeeded: [newKey], fetchedAt: newFetch)

        let outcome = ScheduleMerger.merge(previous: previous, result: result, now: now)

        XCTAssertEqual(outcome.snapshot.segments.map(\.trainNumber), ["600", "601", "650"])
        XCTAssertEqual(outcome.snapshot.status, .cached, "Смесь live и ручного снимка не должна называться live или manual")
    }
}
