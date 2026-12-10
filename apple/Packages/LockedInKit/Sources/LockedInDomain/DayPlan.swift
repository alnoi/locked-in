import Foundation

public enum DayPlan {
  public static func tasks(_ tasks: [TaskRecord], on day: Date = .now, calendar: Calendar = .current) -> [TaskRecord] {
    TaskProjects.taskRecords(in: tasks).filter { task in task.plannedDay(calendar: calendar).map { calendar.isDate($0, inSameDayAs: day) } == true }
  }
}
