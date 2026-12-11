import Foundation

extension TaskRecord {
  public mutating func adoptRecurrence(from input: TaskInput, previous: TaskRecord?) {
    if input.clearRecurrence == true { recurrence = nil; return }
    if let configured = input.recurrence {
      var anchored = configured
      anchored.startDate = plannedAt.map(anchored.day) ?? plannedDate ?? anchored.startDate
      let rule = anchored.normalized
      var template = TaskInput(self)
      let base = plannedAt.map(rule.day) ?? plannedDate ?? previous?.recurrence?.date ?? rule.startDate
      if base != rule.startDate {
        var shiftedRule = rule; shiftedRule.startDate = base
        template = shiftedRule.shifted(template, to: rule.startDate)
        plannedAt = template.plannedAt; plannedDate = template.plannedDate; deadlineAt = template.deadlineAt; deadlineDate = template.deadlineDate
      }
      template.recurrence = nil; template.recurrenceScope = nil; template.clearRecurrence = nil
      recurrence = TaskRecurrence(rule: rule, date: rule.startDate, template: template)
    } else {
      recurrence = previous?.recurrence
      if recurrence != nil { recurrence?.exception = true }
    }
  }
}
extension Snapshot {
  public mutating func reconcileRecurrences(changed task: TaskRecord, previous: TaskRecord?) {
    if let old = previous?.recurrence, old.seriesID != task.recurrence?.seriesID {
      tasks.removeAll { $0.id != task.id && $0.recurrence?.seriesID == old.seriesID && ($0.recurrence?.index ?? -1) >= old.index && !$0.completed }
      for index in tasks.indices where tasks[index].recurrence?.seriesID == old.seriesID { tasks[index].recurrence?.active = false }
    }
    guard let recurrence = task.recurrence, recurrence.active else { return }
    let rule = recurrence.rule
    if rule.mode == .completion {
      if (task.completed || task.isSkipped) && !(previous?.completed == true || previous?.isSkipped == true) {
        let date = rule.nextAfterCompletion(task.completedAt ?? recurrence.completedAt ?? task.updatedAt)
        addOccurrence(rule: rule, template: recurrence.template ?? TaskInput(task), index: recurrence.index + 1, date: date)
      } else if !(task.completed || task.isSkipped) && (previous?.completed == true || previous?.isSkipped == true) {
        tasks.removeAll { $0.recurrence?.seriesID == recurrence.seriesID && $0.recurrence?.index == recurrence.index + 1 && !$0.completed && $0.recurrence?.exception != true }
      }
      return
    }
    guard previous?.recurrence?.seriesID != recurrence.seriesID else { return }
    if previous == nil, tasks.contains(where: { $0.id != task.id && $0.recurrence?.seriesID == recurrence.seriesID }) { return }
    let horizon = rule.day(rule.calendar.date(byAdding: .day, value: 400, to: .now)!)
    let template = recurrence.template ?? TaskInput(task)
    for index in 1...1000 {
      let date = rule.occurrenceDate(index)
      if date > horizon || !rule.allows(index: index, date: date) { break }
      addOccurrence(rule: rule, template: template, index: index, date: date)
    }
  }
  private mutating func addOccurrence(rule: RecurrenceRule, template: TaskInput, index: Int, date: String) {
    guard rule.allows(index: index, date: date) else { return }
    let id = rule.taskID(index: index)
    guard !tasks.contains(where: { $0.id == id }), recurrenceExclusions?.contains(id) != true else { return }
    var input = rule.shifted(template, to: date)
    if let parentID = input.parentID, let parent = tasks.first(where: { $0.id == parentID }) {
      guard !parent.completed else { return }
      let end = parent.deadlineDate ?? parent.deadlineAt.map(rule.day)
      if let end, date > end { return }
      input = TaskDeadlineInheritance.constraining(input, to: TaskInput(parent), timeZone: user.timeZone)
    }
    var task = TaskRecord(id: id, input: input)
    task.recurrence = TaskRecurrence(rule: rule, date: date, index: index, template: template)
    tasks.append(task)
  }
  public mutating func recurrenceAction(_ id: UUID, action: String, at: Date = .now) throws -> ChangeResult {
    guard let index = tasks.firstIndex(where: { $0.id == id }), let recurrence = tasks[index].recurrence else { throw TrackerError.notFound }
    let previous = tasks[index]
    switch action {
    case "skip", "unskip":
      tasks[index].recurrence?.skipped = action == "skip"
      tasks[index].recurrence?.completedAt = action == "skip" ? at : nil
      tasks[index].recurrence?.exception = true
      tasks[index].updatedAt = at
      let changed = tasks[index]
      reconcileRecurrences(changed: changed, previous: previous)
      return .task(changed)
    case "stop", "deleteFuture":
      tasks.removeAll { task in
        task.recurrence?.seriesID == recurrence.seriesID && (task.recurrence?.index ?? -1) >= recurrence.index
          && (task.id == id ? action == "deleteFuture" : !task.completed)
      }
      for i in tasks.indices where tasks[i].recurrence?.seriesID == recurrence.seriesID { tasks[i].recurrence?.active = false }
      if action == "deleteFuture" { return .deleted(.task, id) }
      guard let current = tasks.firstIndex(where: { $0.id == id }) else { throw TrackerError.notFound }
      tasks[current].recurrence = nil
      return .task(tasks[current])
    default: throw TrackerError.validation("Не удалось изменить повторение.")
    }
  }
}
