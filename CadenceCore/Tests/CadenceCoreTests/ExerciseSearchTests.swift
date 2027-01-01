import XCTest
@testable import CadenceCore

final class ExerciseSearchTests: XCTestCase {
    func testMatchesEveryAuthoredSearchField() {
        let fields = (
            name: "Nordic Hamstring Curl",
            movementGroup: "hinge",
            movementPatternName: "Hamstring isolation",
            exerciseType: "bodyweight",
            aliases: ["Nordic curl"],
            strategyTags: ["posterior-chain"]
        )
        for query in ["nordic ham", "HINGE", "isolation", "body", "nordic curl", "posterior"] {
            XCTAssertTrue(ExerciseSearch.matches(
                query, name: fields.name, movementGroup: fields.movementGroup,
                movementPatternName: fields.movementPatternName,
                exerciseType: fields.exerciseType, aliases: fields.aliases,
                strategyTags: fields.strategyTags
            ), "expected \(query) to match")
        }
    }

    func testConditioningSearchUsesCommonNamesAlongsidePersonalAliases() {
        func matches(_ query: String, _ name: String, type: String = "conditioning") -> Bool {
            ExerciseSearch.matches(
                query, name: name, movementGroup: "conditioning",
                movementPatternName: "Easy aerobic", exerciseType: type, aliases: ["Gym circuit"]
            )
        }

        for (query, name) in [(" RUCKING ", "Ruck"), ("treadmill", "Walk"), ("treadmill run", "Run"),
                              ("StairMaster", "Stair Climber"), ("stair master", "Stair Climber"),
                              ("stair stepper", "Stair Climber"), ("gym circuit", "Walk")] {
            XCTAssertTrue(matches(query, name), "\(query) should find \(name)")
        }
        XCTAssertFalse(matches("treadmill", "Monster Walk"))
        XCTAssertFalse(matches("rucking", "Ruck", type: "barbell"))
        XCTAssertFalse(matches("stairmaster", "Walk"))
    }

    func testEmptyAndDiacriticInsensitiveQueries() {
        XCTAssertTrue(ExerciseSearch.matches(
            "  ", name: "Press", movementGroup: "press",
            movementPatternName: "Horizontal press", exerciseType: "barbell"
        ))
        XCTAssertTrue(ExerciseSearch.matches(
            "degage", name: "Dégagé Step", movementGroup: "squat",
            movementPatternName: "Unilateral lower", exerciseType: "bodyweight"
        ))
        XCTAssertFalse(ExerciseSearch.matches(
            "row", name: "Back Squat", movementGroup: "squat",
            movementPatternName: "Squat", exerciseType: "barbell"
        ))
    }

    func testRecentNamesAreDistinctNewestFirstAndCapped() {
        let sessions = [["Back Squat", "Bench Press", "Back Squat"], ["Barbell Row", "", "Back Squat", "Overhead Press"], ["Deadlift"]]
        XCTAssertEqual(ExerciseSearch.recentNames(sessionsNewestFirst: sessions),
                       ["Back Squat", "Bench Press", "Barbell Row", "Overhead Press", "Deadlift"])
        XCTAssertEqual(ExerciseSearch.recentNames(sessionsNewestFirst: sessions, limit: 4),
                       ["Back Squat", "Bench Press", "Barbell Row", "Overhead Press"])
        XCTAssertEqual(ExerciseSearch.recentNames(sessionsNewestFirst: sessions, limit: 0), [])
        XCTAssertEqual(ExerciseSearch.recentNames(sessionsNewestFirst: [[String]]()), [])
    }
}
