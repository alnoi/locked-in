import Foundation

public enum TaskTagInheritance {
  public static func union(_ own: [UUID], _ inherited: [UUID]) -> [UUID] {
    Array(Set(own).union(inherited)).sorted { $0.uuidString < $1.uuidString }
  }
  public static func applying(_ input: TaskInput, own: [UUID], inherited: [UUID]) -> TaskInput {
    var result = input
    result.ownTagIDs = union(own, [])
    result.tagIDs = union(own, inherited)
    return result
  }
  public static func ownTags(_ task: TaskRecord, in tasks: [TaskRecord]) -> [UUID] {
    if let own = task.ownTagIDs { return own }
    let inherited = task.parentID.flatMap { id in tasks.first { $0.id == id }?.tagIDs } ?? []
    return task.tagIDs.filter { !inherited.contains($0) }
  }
  public static func refresh(_ tasks: inout [TaskRecord]) {
    let original = tasks
    for index in tasks.indices where tasks[index].ownTagIDs == nil {
      tasks[index].ownTagIDs = ownTags(tasks[index], in: original)
    }
    let parents = Dictionary(uniqueKeysWithValues: tasks.filter { $0.parentID == nil }.map { ($0.id, $0.ownTagIDs ?? $0.tagIDs) })
    for index in tasks.indices {
      let inherited = tasks[index].parentID.flatMap { parents[$0] } ?? []
      tasks[index].tagIDs = union(tasks[index].ownTagIDs ?? [], inherited)
    }
  }
  public static func resolving(_ input: TaskInput, id: UUID?, in snapshot: Snapshot) -> TaskInput {
    let current = snapshot.tasks.first { $0.id == id }
    let inherited = input.parentID.flatMap { parent in snapshot.tasks.first { $0.id == parent }?.tagIDs } ?? []
    let oldOwn = current.map { ownTags($0, in: snapshot.tasks) } ?? []
    let oldInherited = current?.tagIDs.filter { !oldOwn.contains($0) } ?? []
    let own = input.ownTagIDs ?? input.tagIDs.filter {
      oldOwn.contains($0) || (!oldInherited.contains($0) && !inherited.contains($0))
    }
    return applying(input, own: own, inherited: inherited)
  }
  public static func setting(_ tagID: UUID, selected: Bool, input: TaskInput, inherited: [UUID]) -> TaskInput {
    var own = input.ownTagIDs ?? input.tagIDs.filter { !inherited.contains($0) }
    own.removeAll { $0 == tagID }
    if selected { own.append(tagID) }
    return applying(input, own: own, inherited: inherited)
  }
}
