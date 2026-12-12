import XCTest
@testable import LockedInDomain

final class BoardTagInheritanceTests: XCTestCase {
  func testExclusionsPropagateAndCanBeReadded() throws {
    let tag = UUID(), other = UUID()
    let root = BoardRecord(input: BoardInput(name: "Root"))
    let parent = BoardRecord(input: BoardInput(name: "Parent", parentID: root.id, tagIDs: [tag, other]))
    var child = BoardRecord(input: BoardInput(name: "Child", parentID: parent.id, excludedInheritedTagIDs: [tag]))
    let leaf = BoardRecord(input: BoardInput(name: "Leaf", parentID: child.id))
    var snapshot = Snapshot(boards: [root, parent, child, leaf])
    XCTAssertEqual(TrackerRules.selection(for: parent.id, snapshot: snapshot)?.tagIDs, [tag, other])
    XCTAssertEqual(TrackerRules.selection(for: leaf.id, snapshot: snapshot)?.tagIDs, [other])
    child.tagIDs = [tag]
    snapshot.boards = [root, parent, child, leaf]
    XCTAssertEqual(TrackerRules.selection(for: leaf.id, snapshot: snapshot)?.tagIDs, [tag, other])
  }
  func testDefaultInheritanceSurvivesLegacyDecoding() throws {
    let root = BoardRecord(input: BoardInput(name: "Root"))
    let encoded = try JSONEncoder().encode(root)
    var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    object.removeValue(forKey: "excludedInheritedTagIDs")
    let restored = try JSONDecoder().decode(BoardRecord.self, from: JSONSerialization.data(withJSONObject: object))
    XCTAssertTrue(BoardInput(restored).excludedInheritedTagIDs?.isEmpty == true)
  }
}
