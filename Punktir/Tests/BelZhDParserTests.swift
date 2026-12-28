import XCTest
@testable import Punktir

final class BelZhDParserTests: XCTestCase {
    // MARK: - Время

    func testParseTimeMinutes() {
        XCTAssertEqual(BelZhDParser.parseTimeMinutes("06:45"), 405)
        XCTAssertEqual(BelZhDParser.parseTimeMinutes("6:05"), 365)
        XCTAssertEqual(BelZhDParser.parseTimeMinutes("23:59"), 1439)
        XCTAssertEqual(BelZhDParser.parseTimeMinutes("00:00"), 0)
        XCTAssertEqual(BelZhDParser.parseTimeMinutes("Отправление 08:10, путь 5"), 490)
        XCTAssertEqual(BelZhDParser.parseTimeMinutes(" \u{00A0}01:19\n"), 79)
        XCTAssertNil(BelZhDParser.parseTimeMinutes("24:00"))
        XCTAssertNil(BelZhDParser.parseTimeMinutes("12:60"))
        XCTAssertNil(BelZhDParser.parseTimeMinutes("123:45"))
        XCTAssertNil(BelZhDParser.parseTimeMinutes("без времени"))
    }

    // MARK: - Нормализация полей DOM

    func testNormalizationCleansNumbersTitlesDaysAndCurrencies() throws {
        let page = makeRawPage(
            rows: [
                makeRawRow(
                    number: " 605\u{00A0}б ",
                    title: " Полоцк\u{00A0}—\nБрест-Центральный ",
                    days: " Дни курсирования:\u{00A0}ежедневно ",
                    fares: [
                        makeRawFare(name: " Плацкартный\u{00A0} ", price: 14.79, seats: 29, seatsKnown: true, currency: " byn ")
                    ]
                )
            ]
        )
        let segment = try XCTUnwrap(try BelZhDParser.segments(from: page, request: makeFetchRequest()).first)
        XCTAssertEqual(segment.trainNumber, "605Б")
        XCTAssertEqual(segment.title, "Полоцк — Брест-Центральный")
        XCTAssertEqual(segment.daysDescription, "ежедневно")
        XCTAssertEqual(segment.id, "2026-12-29-605Б-svetlogorsk-gomel")
        XCTAssertEqual(segment.fares.map(\.name), ["Плацкартный"])
        XCTAssertEqual(segment.fares.map(\.currency), ["BYN"])
    }

    func testNormalizeDaysDescriptionStripsKnownLabels() {
        XCTAssertEqual(BelZhDParser.normalizeDaysDescription("Режим курсирования: ежедневно"), "ежедневно")
        XCTAssertEqual(BelZhDParser.normalizeDaysDescription("Days of operation: daily"), "daily")
        XCTAssertEqual(BelZhDParser.normalizeDaysDescription("  по\u{00A0}чётным  "), "по чётным")
    }

    func testNormalizeCurrencyDefaultsToBYN() {
        XCTAssertEqual(BelZhDParser.normalizeCurrency(nil), "BYN")
        XCTAssertEqual(BelZhDParser.normalizeCurrency("   "), "BYN")
        XCTAssertEqual(BelZhDParser.normalizeCurrency("byn"), "BYN")
        XCTAssertEqual(BelZhDParser.normalizeCurrency("RUB"), "RUB")
        XCTAssertEqual(BelZhDParser.normalizeCurrency(" eur "), "EUR")
    }

    func testSameNameWithDifferentCurrencyDoesNotMerge() throws {
        let page = makeRawPage(
            rows: [
                makeRawRow(
                    number: "606Б",
                    fares: [
                        makeRawFare(name: "Плацкартный", price: 14.79, seats: 20, seatsKnown: true, currency: "BYN"),
                        makeRawFare(name: "Плацкартный", price: 14.79, seats: 5, seatsKnown: true, currency: "RUB")
                    ]
                )
            ]
        )
        let segment = try XCTUnwrap(try BelZhDParser.segments(from: page, request: makeFetchRequest()).first)
        XCTAssertEqual(segment.fares.count, 2)
        XCTAssertEqual(segment.fares.map(\.currency), ["BYN", "RUB"])
        XCTAssertEqual(segment.fares.map(\.seats), [20, 5])
    }

    func testMultiplePricesForSameClassAndSeatsStaySeparate() throws {
        let page = makeRawPage(
            rows: [
                makeRawRow(
                    number: "876Б",
                    fares: [
                        makeRawFare(name: "Сидячий", price: 7.32, seats: 83, seatsKnown: true),
                        makeRawFare(name: "Сидячий", price: 10.46, seats: 83, seatsKnown: true)
                    ]
                )
            ]
        )
        let segment = try XCTUnwrap(try BelZhDParser.segments(from: page, request: makeFetchRequest()).first)
        XCTAssertEqual(segment.fares.map(\.name), ["Сидячий", "Сидячий"])
        XCTAssertEqual(segment.fares.map(\.price), [7.32, 10.46])
        XCTAssertEqual(segment.fares.map(\.seats), [83, 83])
        XCTAssertEqual(segment.minPrice ?? 0, 7.32, accuracy: 0.0001)
    }

    func testNonFinitePricesAreIgnored() throws {
        let page = makeRawPage(
            rows: [
                makeRawRow(
                    number: "607Б",
                    fares: [
                        makeRawFare(name: "Плацкартный", price: .nan, seats: 2, seatsKnown: true),
                        makeRawFare(name: "Купейный", price: .infinity, seats: 3, seatsKnown: true),
                        makeRawFare(name: "Сидячий", price: 9.59, seats: 12, seatsKnown: true)
                    ]
                )
            ]
        )
        let segment = try XCTUnwrap(try BelZhDParser.segments(from: page, request: makeFetchRequest()).first)
        XCTAssertEqual(segment.fares.map(\.name), ["Сидячий"])
        XCTAssertEqual(segment.fares.map(\.price), [9.59])
    }

    func testBlankFareNameContinuationUsesSameCarTypeName() throws {
        let page = makeRawPage(
            rows: [
                makeRawRow(
                    number: "622Б",
                    fares: [
                        makeRawFare(name: "Плацкартный", price: 14.79, seats: 29, seatsKnown: true),
                        makeRawFare(name: "   ", price: 14.79, seats: 149, seatsKnown: true),
                        makeRawFare(name: "Купейный", price: 20.42, seats: 7, seatsKnown: true),
                        makeRawFare(name: nil, price: 20.42, seats: 32, seatsKnown: true)
                    ]
                )
            ]
        )
        let segment = try XCTUnwrap(try BelZhDParser.segments(from: page, request: makeFetchRequest()).first)
        XCTAssertEqual(segment.fares.map(\.name), ["Плацкартный", "Купейный"])
        XCTAssertEqual(segment.fares.map(\.seats), [178, 39])
    }

    // MARK: - Сегменты

    func testSegmentsParsesRowFaresAndStatus() throws {
        let request = makeFetchRequest()
        let fetchedAt = TestTime.minsk("2026-12-28", 10, 0)
        let page = makeRawPage(
            rows: [
                makeRawRow(
                    number: " 642 ",
                    trainType: "regional_economy",
                    title: " Светлогорск — Гомель ",
                    dep: "06:45",
                    arr: "07:50",
                    durationMin: 65,
                    days: " Ежедневно ",
                    fares: [
                        makeRawFare(name: "Полный", price: 8.42, seats: 12, seatsKnown: true, currency: "BYN"),
                        makeRawFare(name: nil, price: 5.00, seats: 3, seatsKnown: false, currency: nil)
                    ],
                    ticketSalesAllowed: true
                )
            ]
        )

        let segments = try BelZhDParser.segments(from: page, request: request, fetchedAt: fetchedAt, status: .live, method: .web)
        XCTAssertEqual(segments.count, 1)
        let segment = try XCTUnwrap(segments.first)

        XCTAssertEqual(segment.id, "2026-12-29-642-svetlogorsk-gomel")
        XCTAssertEqual(segment.trainNumber, "642")
        XCTAssertEqual(segment.title, "Светлогорск — Гомель")
        XCTAssertEqual(segment.fromStationID, "svetlogorsk")
        XCTAssertEqual(segment.toStationID, "gomel")
        XCTAssertEqual(segment.trainType, .regionalEconomy)
        XCTAssertEqual(segment.departure, TestTime.minsk("2026-12-29", 6, 45))
        XCTAssertEqual(segment.arrival, TestTime.minsk("2026-12-29", 7, 50))
        XCTAssertEqual(segment.durationMinutes, 65)
        XCTAssertEqual(segment.duration, 65 * 60)
        XCTAssertEqual(segment.daysDescription, "Ежедневно")
        XCTAssertEqual(segment.dataStatus, .live)
        XCTAssertEqual(segment.dataMethod, .web)
        XCTAssertEqual(segment.fetchedAt, fetchedAt)
        XCTAssertEqual(segment.sourceURL, request.url.absoluteString)
        XCTAssertTrue(segment.ticketSalesAllowed)

        XCTAssertEqual(segment.fares.count, 2)
        let full = segment.fares[0]
        XCTAssertEqual(full.name, "Полный")
        XCTAssertEqual(try XCTUnwrap(full.price), 8.42, accuracy: 0.0001)
        XCTAssertTrue(full.seatsKnown)
        XCTAssertEqual(full.seats, 12)
        XCTAssertEqual(full.currency, "BYN")

        // Вторая строка без названия класса и без подтверждения мест:
        // название наследуется, а количество мест не должно выдумываться.
        let second = segment.fares[1]
        XCTAssertEqual(second.name, "Полный")
        XCTAssertEqual(try XCTUnwrap(second.price), 5.00, accuracy: 0.0001)
        XCTAssertFalse(second.seatsKnown)
        XCTAssertNil(second.seats)
        XCTAssertEqual(second.currency, "BYN")
    }

    func testSameClassAndPriceRowsMergeSeatsWithoutDuplicateFares() throws {
        let page = makeRawPage(
            rows: [
                makeRawRow(
                    number: "622Б",
                    fares: [
                        makeRawFare(name: "Плацкартный", price: 14.79, seats: 29, seatsKnown: true),
                        makeRawFare(name: "", price: 14.79, seats: 149, seatsKnown: true),
                        makeRawFare(name: "Купейный", price: 20.42, seats: 7, seatsKnown: true),
                        makeRawFare(name: "Купейный", price: 20.42, seats: 32, seatsKnown: true),
                        makeRawFare(name: "Сидячий", price: 9.59, seats: 236, seatsKnown: true),
                        makeRawFare(name: "Сидячий", price: 27.40, seats: 3, seatsKnown: true)
                    ]
                )
            ]
        )
        let segment = try XCTUnwrap(try BelZhDParser.segments(from: page, request: makeFetchRequest()).first)
        XCTAssertEqual(segment.fares.map(\.name), ["Плацкартный", "Купейный", "Сидячий", "Сидячий"])
        XCTAssertEqual(segment.fares.map(\.seats), [178, 39, 236, 3])
        XCTAssertTrue(segment.fares.allSatisfy(\.seatsKnown))
        XCTAssertEqual(segment.fares[0].price ?? 0, 14.79, accuracy: 0.0001)
    }

    func testMergingDoesNotInventSeatsForUnconfirmedRows() throws {
        let page = makeRawPage(
            rows: [
                makeRawRow(
                    number: "605Б",
                    fares: [
                        makeRawFare(name: "Плацкартный", price: 12.55, seats: 20, seatsKnown: true),
                        makeRawFare(name: "Плацкартный", price: 12.55, seats: nil, seatsKnown: false)
                    ]
                )
            ]
        )
        let segment = try XCTUnwrap(try BelZhDParser.segments(from: page, request: makeFetchRequest()).first)
        XCTAssertEqual(segment.fares.count, 1)
        XCTAssertTrue(segment.fares[0].seatsKnown)
        XCTAssertEqual(segment.fares[0].seats, 20)
    }

    func testSeatsAreNeverInventedWhenSourceDidNotConfirmThem() throws {
        let page = makeRawPage(
            rows: [
                makeRawRow(
                    number: "604",
                    fares: [
                        makeRawFare(name: "Сидячий", price: 7.80, seats: 40, seatsKnown: nil, currency: "BYN"),
                        makeRawFare(name: "Бизнес", price: 15.00, seats: nil, seatsKnown: true, currency: "BYN")
                    ]
                )
            ]
        )
        let segments = try BelZhDParser.segments(from: page, request: makeFetchRequest())
        let segment = try XCTUnwrap(segments.first)
        XCTAssertEqual(segment.fares.count, 2)
        XCTAssertFalse(segment.fares[0].seatsKnown)
        XCTAssertNil(segment.fares[0].seats)
        XCTAssertTrue(segment.fares[1].seatsKnown)
        XCTAssertEqual(segment.fares[1].seats, 0)
        XCTAssertFalse(segment.hasConfirmedSeats)
        XCTAssertTrue(segment.seatsAreReported)
        XCTAssertFalse(segment.isAvailableForSale)
    }

    func testOvernightArrivalIsComputedFromDuration() throws {
        let request = makeFetchRequest()
        let page = makeRawPage(
            rows: [
                makeRawRow(number: "605Б", dep: "23:40", arr: "06:10", durationMin: 390)
            ]
        )
        let segment = try XCTUnwrap(try BelZhDParser.segments(from: page, request: request).first)
        XCTAssertEqual(segment.departure, TestTime.minsk("2026-12-29", 23, 40))
        XCTAssertEqual(segment.arrival, TestTime.minsk("2026-12-30", 6, 10))
        XCTAssertEqual(segment.durationMinutes, 390)
        XCTAssertEqual(segment.arrival.timeIntervalSince(segment.departure), 390 * 60)
        XCTAssertEqual(BelarusTime.dayKey(segment.arrival), "2026-12-30")
    }

    func testOvernightArrivalIsComputedFromTimesWhenDurationIsMissing() throws {
        let page = makeRawPage(
            rows: [
                makeRawRow(number: "641", dep: "23:30", arr: "01:10", durationMin: 0)
            ]
        )
        let segment = try XCTUnwrap(try BelZhDParser.segments(from: page, request: makeFetchRequest()).first)
        XCTAssertEqual(segment.durationMinutes, 100)
        XCTAssertEqual(segment.arrival, TestTime.minsk("2026-12-30", 1, 10))
    }

    func testTicketSalesAllowedRequiresFares() throws {
        let page = makeRawPage(
            rows: [
                makeRawRow(number: "101", fares: [], ticketSalesAllowed: true),
                makeRawRow(number: "102", fares: [makeRawFare()], ticketSalesAllowed: false),
                makeRawRow(number: "103", fares: [makeRawFare(price: nil, seatsKnown: false)], ticketSalesAllowed: true),
                makeRawRow(number: "104", fares: [makeRawFare(price: -1, seatsKnown: false)], ticketSalesAllowed: true)
            ]
        )
        let segments = try BelZhDParser.segments(from: page, request: makeFetchRequest())
        XCTAssertEqual(segments.count, 4)
        let byNumber = Dictionary(uniqueKeysWithValues: segments.map { ($0.trainNumber, $0) })
        XCTAssertFalse(try XCTUnwrap(byNumber["101"]).ticketSalesAllowed)
        XCTAssertFalse(try XCTUnwrap(byNumber["102"]).ticketSalesAllowed)
        XCTAssertFalse(try XCTUnwrap(byNumber["103"]).ticketSalesAllowed)
        XCTAssertFalse(try XCTUnwrap(byNumber["104"]).ticketSalesAllowed)
        XCTAssertTrue(try XCTUnwrap(byNumber["101"]).fares.isEmpty)
        XCTAssertNil(try XCTUnwrap(byNumber["103"]).minPrice)
        XCTAssertNil(try XCTUnwrap(byNumber["104"]).minPrice)
    }

    func testInvalidOrZeroDurationRowsAreSkipped() throws {
        let page = makeRawPage(
            rows: [
                makeRawRow(number: "201", dep: "без времени", arr: "10:00", durationMin: 60),
                makeRawRow(number: "202", dep: "10:00", arr: "10:00", durationMin: 0),
                makeRawRow(number: "   ", dep: "10:00", arr: "11:00", durationMin: 60),
                makeRawRow(number: "203", dep: "10:00", arr: "11:00", durationMin: 0),
                makeRawRow(number: "204", dep: "10:00", arr: "11:00", durationMin: 60)
            ]
        )
        let segments = try BelZhDParser.segments(from: page, request: makeFetchRequest())
        XCTAssertEqual(segments.map(\.trainNumber), ["203", "204"])
        XCTAssertEqual(segments[0].durationMinutes, 60)
        XCTAssertEqual(segments[1].durationMinutes, 60)
    }

    func testTrainTypeMapping() throws {
        let page = makeRawPage(
            rows: [
                makeRawRow(number: "301", trainType: "regional_economy"),
                makeRawRow(number: "302", trainType: "regional_business"),
                makeRawRow(number: "303", trainType: "interregional_economy"),
                makeRawRow(number: "304", trainType: "interregional_business"),
                makeRawRow(number: "305", trainType: "international"),
                makeRawRow(number: "306", trainType: "unknown_code")
            ]
        )
        let types = try BelZhDParser.segments(from: page, request: makeFetchRequest()).map(\.trainType)
        XCTAssertEqual(types, [
            .regionalEconomy,
            .regionalBusiness,
            .interregionalEconomy,
            .interregionalBusiness,
            .international,
            .other
        ])
    }

    func testStatusAndMethodArePropagatedHonestly() throws {
        let page = makeRawPage(rows: [makeRawRow(number: "401")])
        let segments = try BelZhDParser.segments(from: page, request: makeFetchRequest(), status: .cached, method: .manualEditor)
        let segment = try XCTUnwrap(segments.first)
        XCTAssertEqual(segment.dataStatus, .cached)
        XCTAssertEqual(segment.dataMethod, .manualEditor)
    }

    // MARK: - Ошибки источника

    func testChallengeThrowsVerificationRequired() {
        let page = makeRawPage(rows: [makeRawRow()], challenge: true)
        XCTAssertThrowsError(try BelZhDParser.segments(from: page, request: makeFetchRequest())) { error in
            guard case BelZhDError.verificationRequired = error else {
                return XCTFail("Ожидалась ошибка verificationRequired, получено: \(error)")
            }
        }
    }

    func testMessageThrowsOfflineWithDetail() {
        let page = makeRawPage(message: "Сервис временно недоступен")
        XCTAssertThrowsError(try BelZhDParser.segments(from: page, request: makeFetchRequest())) { error in
            guard case BelZhDError.offline(let detail) = error else {
                return XCTFail("Ожидалась ошибка offline, получено: \(error)")
            }
            XCTAssertEqual(detail, "Сервис временно недоступен")
        }
    }

    func testNonSuccessfulHTTPStatusThrowsOffline() {
        let page = makeRawPage(status: 503)
        XCTAssertThrowsError(try BelZhDParser.segments(from: page, request: makeFetchRequest())) { error in
            guard case BelZhDError.offline(let detail) = error else {
                return XCTFail("Ожидалась ошибка offline, получено: \(error)")
            }
            XCTAssertEqual(detail, "HTTP 503")
        }
    }

    func testInvalidDayKeyThrowsInvalidURL() {
        let request = makeFetchRequest(dayKey: "не-дата")
        XCTAssertThrowsError(try BelZhDParser.segments(from: makeRawPage(rows: [makeRawRow()]), request: request)) { error in
            guard case BelZhDError.invalidURL = error else {
                return XCTFail("Ожидалась ошибка invalidURL, получено: \(error)")
            }
        }
    }

    // MARK: - Декодирование страниц

    func testDecodePagesReadsRowsAndFlags() throws {
        let json = """
        [
          {
            "id": "2026-12-29-svetlogorsk-gomel",
            "status": 200,
            "rows": [
              {
                "number": "642",
                "trainType": "regional_economy",
                "title": "Светлогорск — Гомель",
                "dep": "06:45",
                "arr": "07:50",
                "from": "Светлогорск",
                "to": "Гомель",
                "durationMin": 65,
                "days": "Ежедневно",
                "fares": [
                  { "name": "Полный", "price": 8.42, "seats": null, "seatsKnown": false, "currency": "BYN" }
                ],
                "ticketSalesAllowed": true
              }
            ],
            "notFound": false,
            "challenge": null,
            "message": null
          },
          {
            "id": "2026-12-30-gomel-svetlogorsk",
            "status": 403,
            "rows": [],
            "notFound": null,
            "challenge": true,
            "message": "Проверка браузера"
          }
        ]
        """
        let pages = try BelZhDParser.decodePages(json)
        XCTAssertEqual(pages.count, 2)
        XCTAssertEqual(pages[0].id, "2026-12-29-svetlogorsk-gomel")
        XCTAssertEqual(pages[0].status, 200)
        XCTAssertEqual(pages[0].rows.count, 1)
        XCTAssertEqual(pages[0].rows[0].number, "642")
        XCTAssertEqual(pages[0].rows[0].fares.count, 1)
        XCTAssertEqual(pages[0].rows[0].fares[0].price, 8.42)
        XCTAssertNil(pages[0].challenge)
        XCTAssertEqual(pages[1].challenge, true)
        XCTAssertEqual(pages[1].message, "Проверка браузера")
    }

    func testDecodePagesThrowsOnBrokenJSON() {
        XCTAssertThrowsError(try BelZhDParser.decodePages("{not an array")) { error in
            XCTAssertFalse(error is BelZhDError, "Ошибка декодирования не должна подменяться ошибкой источника")
        }
    }
}
