import XCTest
@testable import VasistasKit

final class InspectionTests: XCTestCase {
    private func element(_ kind: String, _ label: String, value: String = "",
                         x: Int = 160, y: Int = 100, width: Int = 260, height: Int = 44) -> Element {
        Element(kind: kind, label: label, value: value, x: x, y: y, width: width, height: height)
    }

    func testKeepsButtonPositionsAndDistinctTargetsRegardlessOfInputOrder() throws {
        let button = element("button", "Général")
        let controls = Controls(elements: [
            element("button", "Général", y: 170),
            element("text", "Général", x: 65, width: 65), button, button,
            element("text", "Général", y: 250)
        ], keyboard: false)
        let report = try Inspection(query: "  GENER  ").report(for: controls)
        XCTAssertTrue(report.contains("Keyboard closed. 3 matches."))
        XCTAssertEqual(Array(report.split(separator: "\n").suffix(3)), [
            #"160,100 button "Général""#, #"160,170 button "Général""#, #"160,250 text "Général""#
        ])
        XCTAssertTrue(try Inspection(kind: "text").report(for: controls).contains(#"65,100 text "Général""#))
    }

    func testSearchUsesValuesAndReportsKeyboardWithoutExposingPasswords() throws {
        let controls = Controls(elements: [
            element("field", "Recherche", value: "L’écran   d’accueil"),
            element("text", "Recherche", x: 92, width: 80),
            element("password", "Code", value: "sensitive", y: 200)
        ], keyboard: true)
        let report = try Inspection(query: "l'ecran d'", kind: "field").report(for: controls)
        XCTAssertTrue(report.contains("Keyboard open. 1 match."))
        XCTAssertTrue(report.contains(#"field "Recherche" = "L’écran   d’accueil""#))
        XCTAssertFalse(try Inspection().report(for: controls).contains("sensitive"))
        XCTAssertEqual(try Inspection(query: "sensitive").report(for: controls), "Keyboard open. 0 matches.")
        XCTAssertEqual(try Inspection(kind: "switch").report(for: controls), "Keyboard open. 0 matches.")
    }

    func testFiltersBlankContentAndScrollBarsAndQuotesNames() throws {
        let controls = Controls(elements: [
            element("item", "scroll", value: "45%", width: 8, height: 190),
            element("text", "\u{200B}"),
            element("button", "Go\n\u{202E}\"now\""),
            element("text", "More", y: 150)
        ], keyboard: false)
        let report = try Inspection(limit: 1).report(for: controls)
        XCTAssertTrue(report.contains("2 matches. Showing the first 1."))
        XCTAssertTrue(report.contains(#"button "Go \"now\"""#))
        XCTAssertFalse(report.contains("More"))
        XCTAssertEqual(report.split(separator: "\n").count, 3)
    }

    func testDuplicateTextViewValueKeepsTheLabelAndPreservesSeparateFields() throws {
        let field = element("field", "Suggestions Siri")
        let value = element("field", "", value: "Suggestions Siri")
        let other = element("field", "", value: "Suggestions Siri", y: 190)
        let controls = Controls(elements: [value, field, other], keyboard: false)
        XCTAssertEqual(try Inspection(kind: "field").matches(in: controls), [field, other])
    }

    func testMalformedFiltersDoNotFallBackToListingEverything() {
        XCTAssertThrowsError(try Inspection(kind: "but"))
        XCTAssertThrowsError(try Inspection(query: "\u{200B} "))
        XCTAssertThrowsError(try Inspection(limit: 0))
        XCTAssertThrowsError(try Inspection(limit: 201))
        XCTAssertThrowsError(try Inspection(query: String(repeating: "a", count: 2001)))
    }

    func testTargetRequiresAFullLabelAndConsidersMatchesBeyondTheReportLimit() throws {
        let wanted = element("button", "L’écran d’accueil")
        var controls = Controls(elements: [wanted, element("field", "Recherche", value: wanted.label, y: 180),
                                           element("button", "L’écran d’accueil et plus", y: 240)], keyboard: false)
        let search = try Inspection(query: "L'ECRAN   d'ACCUEIL", kind: "button", limit: 1)
        XCTAssertEqual(try search.target(in: controls), wanted)
        XCTAssertThrowsError(try Inspection(query: "ecran", kind: "button").target(in: controls))
        XCTAssertThrowsError(try Inspection(query: wanted.label, kind: "field").target(in: controls))
        XCTAssertThrowsError(try Inspection(query: wanted.label).target(in: controls))
        controls.elements.append(element("button", wanted.label, y: 320))
        XCTAssertThrowsError(try search.target(in: controls))
    }
}
