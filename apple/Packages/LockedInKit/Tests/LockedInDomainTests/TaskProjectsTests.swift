import XCTest
@testable import LockedInDomain

final class TaskProjectsTests: XCTestCase {
  func testProjectSupportsBothExplicitAndExistingChildRelationships() {
    let project = TaskRecord(input: TaskInput(title: "Project"))
    let child = TaskRecord(input: TaskInput(title: "Child", parentID: project.id))
    let emptyProject = TaskRecord(input: TaskInput(title: "Empty", isProject: true))
    let all = [child, project, emptyProject]
    XCTAssertTrue(TaskProjects.isProject(project, in: all))
    XCTAssertTrue(TaskProjects.isProject(emptyProject, in: all))
    XCTAssertFalse(TaskProjects.isProject(child, in: all))
    XCTAssertEqual(TaskProjects.project(of: child, in: all)?.id, project.id)
    XCTAssertNil(TaskProjects.project(of: project, in: all))
  }
  func testChildKeepsOwnListWhenProjectMoves() {
    let oldList = UUID(), newList = UUID()
    let project = TaskRecord(input: TaskInput(title: "Project", listID: newList))
    let child = TaskRecord(input: TaskInput(title: "Child", listID: oldList, parentID: project.id))
    let snapshot = Snapshot(tasks: [project, child])
    XCTAssertEqual(TrackerRules.tasks(in: oldList, snapshot: snapshot).map(\.id), [child.id])
    XCTAssertTrue(TrackerRules.tasks(in: newList, snapshot: snapshot).isEmpty)
    XCTAssertEqual(TaskProjects.project(of: child, in: snapshot.tasks)?.id, project.id)
  }
}
