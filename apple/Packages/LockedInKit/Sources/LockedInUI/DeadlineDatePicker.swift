import SwiftUI

struct DeadlineDatePicker: View {
  let title: String
  @Binding var selection: Date
  var latest: Date = .distantFuture
  var displayedComponents: DatePickerComponents

  init(_ title: String, selection: Binding<Date>, latest: Date = .distantFuture,
    displayedComponents: DatePickerComponents) {
    self.title = title
    _selection = selection
    self.latest = latest
    self.displayedComponents = displayedComponents
  }
  private var today: Date { Calendar.current.startOfDay(for: .now) }
  private var boundedSelection: Binding<Date> {
    Binding(get: { selection }, set: { value in
      guard latest >= today else { return }
      selection = min(max(value, today), latest)
    })
  }
  var body: some View {
    DatePicker(title, selection: boundedSelection, in: today...max(today, latest),
      displayedComponents: displayedComponents)
      .disabled(latest < today)
  }
}
