import Foundation

public enum TaskProjects {
  public static func isProject(_ task: TaskRecord, in tasks: [TaskRecord]) -> Bool {
    task.isProject == true || tasks.contains { $0.parentID == task.id }
  }
  public static func project(of task: TaskRecord, in tasks: [TaskRecord]) -> ProjectRecord? {
    task.parentID.flatMap { parentID in tasks.first { $0.id == parentID }.map(ProjectRecord.init) }
  }
  public static func taskRecords(in records: [TaskRecord]) -> [TaskRecord] {
    let parents = Set(records.compactMap(\.parentID))
    return records.filter { $0.isProject != true && !parents.contains($0.id) }
  }
  public static func projects(in records: [TaskRecord]) -> [ProjectRecord] {
    let parents = Set(records.compactMap(\.parentID))
    return records.filter { $0.isProject == true || parents.contains($0.id) }.map(ProjectRecord.init)
  }
}
