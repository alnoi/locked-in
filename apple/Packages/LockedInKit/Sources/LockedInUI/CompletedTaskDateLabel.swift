import LockedInDomain
import SwiftUI

struct CompletedTaskDateLabel: View {
  var task: TaskRecord
  private var completionDate: Date? { task.completedAt ?? task.recurrence?.completedAt }
  private var date: Date { completionDate ?? task.updatedAt }
  private var formattedDate: String { date.formatted(.dateTime.day().month(.abbreviated).year()) }
  var body: some View {
    Text(formattedDate)
      .font(.caption2).foregroundStyle(.tertiary)
      .help("Дата завершения задачи")
      .accessibilityLabel("Завершено " + formattedDate)
  }
}
