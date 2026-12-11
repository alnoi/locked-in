import SwiftUI
import LockedInDomain
import UniformTypeIdentifiers

struct CalendarWorkspace: View {
    @Bindable var model: AppModel
    var search: String
    var showCompleted: Bool
    var focus: CalendarTaskFocus?
    var open: (TaskRecord) -> Void
    var create: (Date) -> Void
    @State private var day = Calendar.current.startOfDay(for: Date())
    #if os(macOS)
    @State private var mode: CalendarDisplayMode = .week
    #else
    @State private var mode: CalendarDisplayMode = .day
    #endif
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pageDirection = CalendarPageDirection()
    @State private var isPaging = false
    @State private var preparingMonth = false
    @State private var hoveredWeekDay: Date?
    @State private var taskRenderCache = CalendarTaskRenderCache()
    @State private var blockOverlapCache = CalendarBlockOverlapCache()
    @State private var interaction: CalendarTaskInteraction?
    @State private var blockDragging = false
    @State private var blockResizing = false
    @State private var timelineIdentity = UUID()
    @State private var timelineFrame = CGRect.zero
    @State private var timelineViewport = CGRect.zero
    @State private var timelineScroller = CalendarTimelineScroller()
    @State private var edgeMotion = CalendarDragEdges()
    @State private var nativePointer: CGPoint?
    @State private var nativeTarget: String?
    @State private var outgoingPeriod: CalendarOutgoingPeriod?
    @State private var edgePageProgress: CGFloat = 0
    var edgeDayChanged: ((Date) -> Void)?
    var interactionChanged: ((Bool) -> Void)?
    private let edgeClock = Timer.publish(every: 1.0 / 60, on: .main, in: .common).autoconnect()
    @State private var pickDate = false
    @State private var showUnplanned = true
    private let calendar = Calendar.current
    private let timelineOnly: Bool
    private let selectedDay: Date?
    private let timelineScale: CGFloat
    private var hourHeight: CGFloat { 80 * timelineScale }
    init(model: AppModel, search: String, showCompleted: Bool, focus: CalendarTaskFocus? = nil,
      open: @escaping (TaskRecord) -> Void, create: @escaping (Date) -> Void,
      timelineOnly: Bool = false, selectedDay: Date? = nil, timelineScale: CGFloat = 1,
      edgeDayChanged: ((Date) -> Void)? = nil, interactionChanged: ((Bool) -> Void)? = nil) {
      self.model = model; self.search = search; self.showCompleted = showCompleted
      self.focus = focus; self.open = open; self.create = create
      self.timelineOnly = timelineOnly; self.selectedDay = selectedDay
      self.timelineScale = timelineScale
      self.edgeDayChanged = edgeDayChanged
      self.interactionChanged = interactionChanged
      _day = State(initialValue: Calendar.current.startOfDay(for: selectedDay ?? focus?.date ?? .now))
      #if os(macOS)
      let savedMode = UserDefaults.standard.string(forKey: "trackit.calendar.mode:" + model.settings.identity)
        .flatMap(CalendarDisplayMode.init(rawValue:)) ?? .week
      _mode = State(initialValue: focus == nil ? savedMode : .day)
      #else
      _mode = State(initialValue: .day)
      #endif
    }
    private var scrollHour: Int {
      let date = focus.flatMap { calendar.isDate($0.date, inSameDayAs: day) ? $0.date : nil } ?? .now
      return max(0, calendar.component(.hour, from: date) - 1)
    }
    private var week: [Date] {
        var calendar = self.calendar; calendar.firstWeekday = 2
        let start = calendar.dateInterval(of: .weekOfYear, for: day)!.start
        return (0..<7).map { calendar.date(byAdding: .day, value: $0, to: start)! }
    }
    private var renderData: CalendarTaskRenderData {
      taskRenderCache.value(tasks: model.snapshot.tasks, order: model.taskOrderIDs, listOrder: model.listOrderIDs,
        lists: model.snapshot.lists, search: search, showCompleted: showCompleted, calendar: calendar,
        ordered: model.tasksInBoardOrder, current: { model.snapshot.currentTasks })
    }
    private var tasks: [TaskRecord] { renderData.tasks }
    private var modeTransition: AnyTransition {
      .opacity
    }
    private var periodTransition: AnyTransition {
      reduceMotion ? .opacity : .asymmetric(
        insertion: .modifier(active: CalendarPageSlide(progress: 1, direction: pageDirection),
          identity: CalendarPageSlide(progress: 0, direction: pageDirection)),
        removal: .modifier(active: CalendarPageSlide(progress: -1, direction: pageDirection),
          identity: CalendarPageSlide(progress: 0, direction: pageDirection)))
    }
    var body: some View {
        let displayedDates = mode == .week ? week : [day]
        let displayedWeek = mode == .week
        VStack(spacing: 0) {
            if !timelineOnly {
              calendarHeader.modifier(CalendarPeriodSwipe(enabled: interaction == nil && !blockDragging && !preparingMonth, shift: shift))
              if showUnplanned && !unplannedTasks.isEmpty { unplanned }
              Divider()
            }
            ZStack {
            if mode == .month || preparingMonth {
              CalendarMonthGrid(day: day, tasks: tasks, blocks: model.snapshot.calendarBlocks, tags: model.snapshot.tags,
                pendingIDs: model.visibleUnsyncedTaskIDs, navigationID: timelineIdentity,
                ready: finishMonthPreparation, visibleMonthChanged: { if mode == .month { day = $0 } }) { date in
                selectDate(date)
                mode = .day
              }.opacity(mode == .month ? 1 : 0).allowsHitTesting(mode == .month)
                .accessibilityHidden(mode != .month).transition(modeTransition)
            }
            if mode != .month {
            ZStack {
            GeometryReader { viewport in
                let dates = displayedDates
                #if os(macOS)
                let minimumWidth: CGFloat = displayedWeek ? 120 : 250
                #else
                let minimumWidth: CGFloat = displayedWeek ? 155 : 250
                #endif
                let width = max(viewport.size.width, CGFloat(dates.count) * minimumWidth + 48)
                Group {
                        VStack(spacing: 0) {
                            if displayedWeek {
                            HStack(spacing: 0) {
                                Color.clear.frame(width: 48, height: 1)
                                ForEach(dates, id: \.self) { date in
                                    Button { openWeekDay(date) } label: {
                                      Text(date.formatted(.dateTime.weekday(.abbreviated).day())).font(.caption.weight(.semibold))
                                        .foregroundStyle(calendar.isDateInToday(date) ? Color.accent : .secondary)
                                        .frame(width: (width - 48) / CGFloat(dates.count), height: 40)
                                        .contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                      .disabled(interaction != nil || nativePointer != nil || isPaging)
                                      .accessibilityLabel("Открыть " + date.formatted(date: .complete, time: .omitted))
                                }
                            }
                            }
                            if allDayBandHeight(dates: dates) > 0 {
                              allDayBand(dates: dates, width: width)
                            }
                            ScrollViewReader { proxy in
                              ScrollView(.vertical) {
                               ZStack(alignment: .topLeading) {
                                timelineRuler().offset(x: incomingPageOffset)
                                HStack(spacing: 0) {
                                    Color.clear.frame(width: 48)
                                    ForEach(dates.indices, id: \.self) { index in timelineDay(dates[index], index: index, width: (width - 48) / CGFloat(dates.count)) }
                                }
                                if let outgoingPeriod, !reduceMotion {
                                  outgoingTimeline(dates: outgoingPeriod.dates, width: (width - 48) / CGFloat(dates.count))
                                    .offset(x: (edgePageProgress - 1) * outgoingPeriod.direction * timelineFrame.width)
                                    .allowsHitTesting(false)
                                }
                                CalendarBlocksLayer(model: model, dates: dates, columnWidth: (width - 48) / CGFloat(dates.count),
                                  hourHeight: hourHeight, timelineFrame: timelineFrame, pageOffset: incomingPageOffset, interactive: !isPaging && interaction == nil,
                                  dragChanged: { pointer, resizing in
                                    blockDragging = pointer != nil; blockResizing = resizing; nativePointer = pointer
                                    if pointer == nil { edgeMotion.reset() }
                                  }, taskHover: { pointer in nativePointer = pointer },
                                  dropTask: { id, date, hour, point in
                                    scheduleDroppedTask(id, date: date, hour: hour, location: point)
                                    nativePointer = nil; nativeTarget = nil; edgeMotion.reset()
                                  })
                                timelineTaskBlocks(dates: dates, width: (width - 48) / CGFloat(dates.count))
                                if let interaction {
                                  CalendarInteractionShadow(task: interaction.projectedTask ?? interaction.task, duration: interaction.duration)
                                    .frame(width: interaction.frame.width, height: interaction.frame.height)
                                    .background(TaskTagStyle.color(interaction.task, tags: model.snapshot.tags).opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
                                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TaskTagStyle.color(interaction.task, tags: model.snapshot.tags).opacity(0.6)) }
                                    .themeShadow(darkOpacity: 0.16, lightOpacity: 0.05, radius: 8, y: 3)
                                    .opacity(interaction.handingOff ? 0 : interaction.settling ? 1 : 0.62)
                                    .offset(x: interaction.frame.minX, y: interaction.frame.minY)
                                    .allowsHitTesting(false)
                                }
                               }
                               .frame(height: hourHeight * 24).padding(.bottom,16)
                               .modifier(CalendarFrameReader(enabled: !isPaging) { frame in
                                 guard !isPaging, frame != timelineFrame else { return }
                                 timelineFrame = frame
                                 refreshInteraction()
                               })
                               .background { CalendarScrollAnchor(controller: timelineScroller).allowsHitTesting(false) }
                              }
                              .modifier(CalendarFrameReader(enabled: !isPaging) { frame in
                                let next = frame.intersection(viewport.frame(in: .global))
                                guard !isPaging, next != timelineViewport else { return }
                                timelineViewport = next
                              })
                              .onAppear { positionTimeline(proxy) }
                              .onChange(of: day) { _,_ in if interaction == nil && nativePointer == nil { positionTimeline(proxy) } }
                              .onChange(of: focus?.id) { _,_ in positionTimeline(proxy) }
                            }.frame(height: max(1,viewport.size.height - (displayedWeek ? 40 : 0) - allDayBandHeight(dates: dates)))
                        }.frame(width: width)
                        #if os(macOS)
                        .onContinuousHover { phase in
                          guard displayedWeek else { hoveredWeekDay = nil; return }
                          switch phase {
                          case .active(let point):
                            let columnWidth = (width - 48) / CGFloat(dates.count)
                            let index = Int(floor((point.x - 48) / columnWidth))
                            let next = dates.indices.contains(index) ? dates[index] : nil
                            if hoveredWeekDay != next { hoveredWeekDay = next }
                          case .ended: hoveredWeekDay = nil
                          }
                        }
                        #endif
                }.modifier(CalendarTimelineHorizontalScroll(enabled: !timelineOnly))
            }.id(timelineIdentity).transition(periodTransition)
            }.transition(modeTransition)
            }
            }.clipped()
              .modifier(CalendarModeMagnification(enabled: !timelineOnly && mode != .month && !preparingMonth &&
                interaction == nil && !blockDragging && nativePointer == nil && !pickDate && !isPaging,
                zoomIn: { if mode == .week, let date = hoveredWeekDay { openWeekDay(date) } },
                zoomOut: { if mode == .day { setMode(.week) } }))
              .modifier(CalendarPeriodSwipe(enabled: !timelineOnly && interaction == nil && !blockDragging && mode != .month && !preparingMonth, shift: shift))
        }.onReceive(edgeClock) { _ in advanceDragEdges() }
        .onChange(of: interaction != nil) { _, active in interactionChanged?(active || blockDragging) }
        .onChange(of: blockDragging) { _, active in interactionChanged?(active || interaction != nil) }
        .onChange(of: model.mutationRevision) { _, _ in finishLandingIfReady() }
        .onDisappear { nativePointer = nil; nativeTarget = nil; outgoingPeriod = nil; edgeMotion.reset(); interactionChanged?(false) }
        .onChange(of: mode) { _, value in
          cancelInteraction(); nativePointer = nil; edgeMotion.reset()
          #if os(macOS)
          if !timelineOnly {
            UserDefaults.standard.set(value.rawValue, forKey: "trackit.calendar.mode:" + model.settings.identity)
          }
          #endif
        }
        .onChange(of: selectedDay) { _, value in
          guard let value, !calendar.isDate(value, inSameDayAs: day) else { return }
          cancelInteraction()
          pageDirection.sign = value > day ? 1 : -1
          day = calendar.startOfDay(for: value)
          timelineIdentity = UUID()
        }
        .onChange(of: focus?.id) { _, _ in
          guard let focus else { return }
          cancelInteraction()
          day = calendar.startOfDay(for: selectedDay ?? focus.date)
          timelineIdentity = UUID()
          mode = .day
        }
        .background {
          AppShortcutHandler(priority: 10, enabled: !timelineOnly && interaction == nil && !pickDate) { shortcut in
            switch shortcut {
            case .previousPeriod: shift(-1)
            case .nextPeriod: shift(1)
            case .today: selectDate(calendar.startOfDay(for: .now))
            case .day: setMode(.day)
            case .week: setMode(.week)
            case .month: setMode(.month)
            default: return false
            }
            return true
          }.allowsHitTesting(false)
        }
    }
    private var calendarHeader: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Button { pickDate = true } label: { HStack(spacing: 5) { Text(day.formatted(.dateTime.month(.wide).year())).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.65); Image(systemName: "chevron.down").font(.caption) } }.buttonStyle(.plain)
                    .popover(isPresented: $pickDate) { DatePicker("Дата", selection: Binding(get: { day }, set: selectDate), displayedComponents: .date).datePickerStyle(.graphical).padding().frame(minWidth: 300) }
                Spacer(minLength: 0)
                CalendarBlockMenu(model: model, date: day)
                Picker("Вид", selection: Binding(get: { preparingMonth ? .month : mode }, set: setMode)) {
                  Text("День").tag(CalendarDisplayMode.day)
                  Text("Неделя").tag(CalendarDisplayMode.week)
                  Text("Месяц").tag(CalendarDisplayMode.month)
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 250)
            }
            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(.plain).accessibilityLabel("Предыдущий период")
                Button("Сегодня") { selectDate(calendar.startOfDay(for: .now)) }.buttonStyle(.bordered).controlSize(.small)
                Button { shift(1) } label: { Image(systemName: "chevron.right") }.buttonStyle(.plain).accessibilityLabel("Следующий период")
                Spacer()
                Button { withAnimation { showUnplanned.toggle() } } label: { Label("Без времени", systemImage: showUnplanned ? "tray.fill" : "tray") }.font(.caption).buttonStyle(.plain).foregroundStyle(.secondary)
            }
            if mode == .day {
                HStack(spacing: 6) {
                    ForEach(week, id: \.self) { date in
                        let selected = calendar.isDate(date, inSameDayAs: day)
                        Button { selectDate(date) } label: {
                            VStack(spacing: 2) { Text(date.formatted(.dateTime.weekday(.abbreviated))).font(.caption2); Text(date.formatted(.dateTime.day())).font(.headline) }
                                .frame(maxWidth: .infinity).padding(.vertical, 4)
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .background(selected ? Color.accent : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }.padding(20)
    }
    private var unplannedTasks: [TaskRecord] { renderData.unplanned }
  private var unplanned: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Image(systemName: "tray").foregroundStyle(.secondary)
                ForEach(unplannedTasks) { task in
                    Button { open(task) } label: { Text(task.title).font(.caption.weight(.medium)).lineLimit(2).truncationMode(.tail).multilineTextAlignment(.leading).frame(width: 170, height: 32, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 8).foregroundStyle(TaskTagStyle.color(task, tags: model.snapshot.tags)).background(TaskTagStyle.color(task, tags: model.snapshot.tags).opacity(0.12), in: RoundedRectangle(cornerRadius: 12)).overlay(alignment: .topTrailing) { PendingSyncBadge(pending: model.visibleUnsyncedTaskIDs.contains(task.id)).padding(4) } }
                        .buttonStyle(.plain).onDrag {
                          ListDragProvider(text: task.id.uuidString) {
                            Task { @MainActor in nativePointer = nil; nativeTarget = nil; edgeMotion.reset() }
                          }
                        }
                }
            }.padding(.horizontal, 20).padding(.bottom, 12)
        }
    }
    private func allDayTasks(on date: Date) -> [TaskRecord] {
      renderData.allDay(on: date)
    }
    private func allDayBandHeight(dates: [Date]) -> CGFloat {
      let count = dates.map { allDayTasks(on: $0).count }.max() ?? 0
      return count == 0 ? 0 : CGFloat(min(count, 3)) * 30 + 12
    }
    private func allDayBand(dates: [Date], width: CGFloat) -> some View {
      let height = allDayBandHeight(dates: dates)
      return HStack(alignment: .top, spacing: 0) {
        Text("Весь\nдень").font(.system(size: 10)).foregroundStyle(.secondary)
          .multilineTextAlignment(.center).frame(width: 48, height: height)
        ForEach(dates, id: \.self) { date in
          ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 4) {
              ForEach(allDayTasks(on: date)) { task in
                CalendarAllDayTaskCard(model: model, task: task, open: { open(task) }, dragEnded: {
                  nativePointer = nil; nativeTarget = nil; edgeMotion.reset()
                })
              }
            }.padding(.horizontal, 3).padding(.vertical, 6)
          }.frame(width: (width - 48) / CGFloat(dates.count), height: height)
            .overlay(alignment: .leading) { Rectangle().fill(Color.primary.opacity(0.05)).frame(width: 1) }
        }
      }.frame(height: height).background(Color.primary.opacity(0.025))
    }
    private var incomingPageOffset: CGFloat {
      edgePageProgress * (outgoingPeriod?.direction ?? 0) * timelineFrame.width
    }
    private func timelineRuler(scrollTargets: Bool = true) -> some View {
      VStack(spacing: 0) {
        ForEach(0..<24) { hour in
          HStack(alignment: .top, spacing: 0) {
            Text(String(format: "%02d:00", hour)).font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
              .frame(width: 44, alignment: .trailing).padding(.trailing, 4)
            Rectangle().fill(Color.primary.opacity(0.065)).frame(height: 1)
          }.frame(height: hourHeight, alignment: .top).id(scrollTargets ? "hour-\(hour)" : "outgoing-hour-\(hour)")
        }
      }.allowsHitTesting(false)
    }
    private func outgoingTimeline(dates: [Date], width: CGFloat) -> some View {
      ZStack(alignment: .topLeading) {
        timelineRuler(scrollTargets: false)
        ForEach(dates.indices, id: \.self) { index in
          Rectangle().fill(Color.primary.opacity(0.05)).frame(width: 1, height: hourHeight * 24)
            .offset(x: 48 + CGFloat(index) * width)
        }
        CalendarBlocksLayer(model: model, dates: dates, columnWidth: width, hourHeight: hourHeight,
          timelineFrame: timelineFrame, interactive: false)
        ForEach(taskLayouts(dates: dates, width: width, includeSource: false)) { layout in
          CalendarTaskBlock(model: model, task: layout.task, open: {}, changed: { _, _ in }, ended: {}, cancelled: {})
            .frame(width: layout.frame.width, height: layout.frame.height)
            .offset(x: layout.frame.minX, y: layout.frame.minY)
        }
      }.frame(height: hourHeight * 24)
    }
    private func timelineDay(_ date: Date, index: Int, width: CGFloat) -> some View {
      ZStack(alignment: .topLeading) {
        VStack(spacing: 0) {
          ForEach(0..<24) { hour in
            let target = "\(index):\(hour)"
            Color.clear.frame(height: hourHeight).contentShape(Rectangle())
              .onTapGesture(count: 2) { if model.canEdit { create(time(date, hour: hour, minute: 0)) } }
              .onDrop(of: [UTType.text.identifier], delegate: CalendarTaskDropDelegate(enabled: model.canEdit,
                hover: { location in
                  nativeTarget = target
                  nativePointer = CGPoint(x: timelineFrame.minX + 48 + CGFloat(index) * width + location.x,
                    y: timelineFrame.minY + CGFloat(hour) * hourHeight + location.y)
                }, exit: {
                  if nativeTarget == target { nativePointer = nil; nativeTarget = nil }
                }, accept: { id, location in
                  let dates = mode == .week ? week : [day]
                  scheduleDroppedTask(id, date: dates[min(index, dates.count - 1)], hour: hour, location: location)
                  nativePointer = nil; nativeTarget = nil; edgeMotion.reset()
                }))
          }
        }
        Rectangle().fill(Color.primary.opacity(0.05)).frame(width: 1).offset(x: incomingPageOffset)
        if calendar.isDateInToday(date) {
          TimelineView(.periodic(from: .now, by: 60)) { tick in
            let parts = calendar.dateComponents([.hour, .minute], from: tick.date)
            HStack(spacing: 0) {
              Circle().fill(timelineOnly ? Color.accent : .red).frame(width: 5, height: 5)
              Rectangle().fill(timelineOnly ? Color.accent : .red).frame(height: 1)
            }.offset(x: incomingPageOffset, y: CGFloat((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) / 60 * hourHeight)
          }.allowsHitTesting(false)
        }
      }.frame(width: width, height: hourHeight * 24)
    }
    private func scheduleDroppedTask(_ id: UUID, date: Date, hour: Int, location: CGPoint) {
      guard model.canEdit, let task = tasks.first(where: { $0.id == id }), !task.completed else { return }
      let duration = Double(task.durationMinutes ?? 60)
      let neighbors = TimelineLayout.placements(tasks: renderData.timed(on: date).filter { $0.id != id }, day: date, calendar: calendar)
      let raw = Double(hour * 60) + Double(location.y / hourHeight * 60)
      let minute = Int(CalendarSnapping.minute(raw,
        boundaries: neighbors.flatMap { [$0.startMinute + $0.durationMinutes, $0.startMinute - duration] },
        maximum: max(0, 1440 - duration)))
      model.schedule(id, at: time(date, hour: minute / 60, minute: minute % 60))
    }
    private func taskHeight(minutes: Double) -> CGFloat {
      max(1, CGFloat(minutes) / 60 * hourHeight)
    }
    private func taskFrame(_ placement: TimelinePlacement, on date: Date, index: Int, width: CGFloat,
      blocks: CalendarBlockOverlapData) -> CGRect {
      let laneWidth = (width - 6) / CGFloat(placement.columns)
      var frame = CGRect(x: 48 + CGFloat(index) * width + 3 + laneWidth * CGFloat(placement.column),
        y: CGFloat(placement.startMinute) / 60 * hourHeight,
        width: max(1, laneWidth - 3), height: taskHeight(minutes: placement.durationMinutes))
      if blocks.overlaps(placement, on: date) {
        // Inset inside the task's own lane so neighbouring tasks keep their slots.
        frame = frame.insetBy(dx: min(8, frame.width * 0.08), dy: 0)
      }
      return frame
    }
    private func taskLayouts(dates: [Date], width: CGFloat, includeSource: Bool = true) -> [CalendarTaskLayout] {
      var layouts: [CalendarTaskLayout] = []
      if includeSource, let landing = interaction?.landingLayouts {
        layouts = landing.filter { $0.task.id != interaction?.task.id }
      } else {
        let data = renderData
        let blocks = blockOverlapCache.value(blocks: model.snapshot.calendarBlocks, calendar: calendar)
        for (index, date) in dates.enumerated() {
          for placement in data.placements(on: date) where placement.id != interaction?.task.id {
            let frame = taskFrame(placement, on: date, index: index, width: width, blocks: blocks)
            layouts.append(CalendarTaskLayout(task: placement.task, date: date, dayIndex: index, frame: frame))
          }
        }
      }
      if includeSource, let interaction {
        // Keep the gesture's carrier identity alive while its final frame settles.
        layouts.append(CalendarTaskLayout(task: interaction.projectedTask ?? interaction.task, date: interaction.date,
          dayIndex: interaction.sourceIndex, frame: interaction.settling ? interaction.frame : interaction.originalFrame))
      }
      return layouts
    }
    private func timelineTaskBlocks(dates: [Date], width: CGFloat) -> some View {
      ForEach(taskLayouts(dates: dates, width: width)) { layout in
        CalendarTaskBlock(model: model, task: layout.task, open: { open(layout.task) },
          changed: { drag, resizing in
            updateInteraction(task: layout.task, date: layout.date, sourceIndex: layout.dayIndex,
              frame: layout.frame, drag: drag, resizing: resizing)
          }, ended: finishInteraction, cancelled: cancelInteraction)
          .frame(width: layout.frame.width, height: layout.frame.height)
          .opacity(taskOpacity(layout, dates: dates))
          .offset(x: layout.frame.minX + (interaction?.task.id == layout.task.id ? 0 : incomingPageOffset), y: layout.frame.minY)
      }
    }
    private func taskOpacity(_ layout: CalendarTaskLayout, dates: [Date]) -> Double {
      guard let interaction, interaction.task.id == layout.task.id else { return 1 }
      if interaction.settling { return interaction.handingOff ? 1 : 0 }
      return dates.contains(layout.date) ? 0.18 : 0.001
    }
    private func landingLayouts(for task: TaskRecord, dates: [Date], width: CGFloat) -> [CalendarTaskLayout] {
      let data = renderData
      let blocks = blockOverlapCache.value(blocks: model.snapshot.calendarBlocks, calendar: calendar)
      return dates.enumerated().flatMap { index, date in
        let existing = data.placements(on: date)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: date) ?? date
        let affected = existing.contains { $0.id == task.id } || TrackerRules.overlaps(task, from: date, to: dayEnd)
        let placements: [TimelinePlacement]
        if affected {
          let projected = data.timed(on: date).filter { $0.id != task.id } + [task]
          placements = TimelineLayout.placements(tasks: projected, day: date, calendar: calendar)
        } else {
          placements = existing
        }
        return placements.map { placement in
          CalendarTaskLayout(task: placement.task, date: date, dayIndex: index,
            frame: taskFrame(placement, on: date, index: index, width: width, blocks: blocks))
        }
      }
    }
    private func finishLandingIfReady() {
      guard let value = interaction, value.settling, value.animationFinished, !value.handingOff,
        let projected = value.projectedTask,
        let saved = model.snapshot.tasks.first(where: { $0.id == value.task.id }),
        saved.plannedAt == projected.plannedAt, saved.plannedDate == projected.plannedDate,
        saved.durationMinutes == projected.durationMinutes else { return }
      handoffLanding(value)
    }
    private func handoffLanding(_ pending: CalendarTaskInteraction) {
      var value = pending
      value.handingOff = true
      let token = value.token
      let phase = value.landingPhase
      // Handoff as soon as the local snapshot is ready, without waiting for reminders or networking.
      withAnimation(.easeOut(duration: reduceMotion ? 0.06 : 0.1)) { interaction = value } completion: {
        guard interaction?.token == token, interaction?.landingPhase == phase else { return }
        var transaction = Transaction(); transaction.disablesAnimations = true
        withTransaction(transaction) { interaction = nil }
      }
    }
    private func advanceDragEdges() {
      let moving = interaction.map { !$0.settling } ?? (nativePointer != nil)
      guard moving else { edgeMotion.reset(); return }
      let pointer = interaction?.pointer ?? nativePointer
      let visible = timelineScroller.visibleViewport(timelineViewport, contentFrame: timelineFrame)
      let left = max(visible.minX, timelineFrame.minX + 48)
      let edges = CGRect(x: left, y: visible.minY, width: max(0, visible.maxX - left), height: visible.height)
      let step = edgeMotion.advance(pointer: pointer, viewport: edges,
        canPage: interaction?.resizing != true && !blockResizing && outgoingPeriod == nil, time: ProcessInfo.processInfo.systemUptime)
      if step.period != 0 { pageWhileDragging(step.period) }
      if step.scroll != 0 {
        let delta = timelineScroller.scroll(by: step.scroll)
        if delta != 0 { timelineFrame.origin.y -= delta; refreshInteraction() }
      }
    }
    private func pageWhileDragging(_ amount: Int) {
      guard outgoingPeriod == nil,
        let next = calendar.date(byAdding: .day, value: amount * (mode == .week ? 7 : 1), to: day) else { return }
      let page = CalendarOutgoingPeriod(dates: mode == .week ? week : [day], direction: CGFloat(amount))
      pageDirection.sign = CGFloat(amount)
      var transaction = Transaction(); transaction.disablesAnimations = true
      withTransaction(transaction) {
        outgoingPeriod = page
        edgePageProgress = reduceMotion ? 0 : 1
        day = next
      }
      edgeDayChanged?(next)
      Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(20))
        guard outgoingPeriod?.id == page.id else { return }
        withAnimation(reduceMotion ? .easeOut(duration: 0.1) : .easeInOut(duration: 0.2)) {
          edgePageProgress = 0
        } completion: {
          guard outgoingPeriod?.id == page.id else { return }
          outgoingPeriod = nil
        }
      }
    }
    private func refreshInteraction(_ latest: CalendarTaskInteraction? = nil) {
      guard var value = latest ?? interaction, !value.settling else { return }
      let point = CGPoint(x: value.pointer.x - timelineFrame.minX, y: value.pointer.y - timelineFrame.minY)
      if value.resizing {
        value.frame.size.height = min(hourHeight * 24 - value.originalFrame.minY,
          max(taskHeight(minutes: 15), value.originalFrame.height + point.y - value.grabPoint.y - value.originalFrame.minY))
        value.translation.height = value.frame.height - value.originalFrame.height
        value.duration = max(15, Int(value.frame.height / hourHeight * 60))
      } else {
        value.frame.origin = CGPoint(x: point.x - value.grabPoint.x, y: point.y - value.grabPoint.y)
      }
      var transaction = Transaction(); transaction.disablesAnimations = true
      withTransaction(transaction) { interaction = value }
    }
    private func cancelInteraction() {
      guard interaction?.settling != true else { return }
      interaction = nil
    }
    private func updateInteraction(task: TaskRecord, date: Date, sourceIndex: Int,
      frame: CGRect, drag: DragGesture.Value, resizing: Bool) {
      guard model.canEdit, !task.completed, interaction?.settling != true else { return }
      let grab = CGPoint(x: drag.startLocation.x - timelineFrame.minX - frame.minX,
        y: drag.startLocation.y - timelineFrame.minY - frame.minY)
      var value = interaction ?? CalendarTaskInteraction(task: task, date: date, sourceIndex: sourceIndex,
        originalFrame: frame, frame: frame, resizing: resizing, duration: task.durationMinutes ?? 60,
        pointer: drag.location, grabPoint: grab)
      guard value.task.id == task.id else { return }
      value.pointer = drag.location
      value.translation = drag.translation
      refreshInteraction(value)
    }
    private func finishInteraction() {
      let dates = mode == .week ? week : [day]
      let width = max(1, (timelineFrame.width - 48) / CGFloat(dates.count))
      guard var value = interaction, !value.settling else { return }
      let targetIndex = value.resizing ? (dates.firstIndex(of: value.date) ?? 0)
        : min(dates.count - 1, max(0, Int(floor((value.frame.midX - 48) / width))))
      let date = dates[targetIndex]
      let neighbors = renderData.placements(on: date).filter { $0.id != value.task.id }
      var input = TaskInput(value.task)
      let originalStart = value.originalFrame.minY / hourHeight * 60
      var minute = originalStart
      if value.resizing {
        let rawEnd = originalStart + Double(value.task.durationMinutes ?? 60) + Double(value.translation.height / hourHeight * 60)
        let end = CalendarSnapping.minute(rawEnd,
          boundaries: neighbors.flatMap { [$0.startMinute, $0.startMinute + $0.durationMinutes] },
          minimum: originalStart + 15, maximum: 1440)
        input.durationMinutes = Int(end - originalStart)
      } else {
        let duration = Double(value.task.durationMinutes ?? 60)
        minute = CalendarSnapping.minute(Double(value.frame.minY / hourHeight * 60),
          boundaries: neighbors.flatMap { [$0.startMinute + $0.durationMinutes, $0.startMinute - duration] },
          maximum: max(0, 1440 - duration))
        input.plannedAt = time(date, hour: Int(minute) / 60, minute: Int(minute) % 60)
        input.plannedDate = nil
        if input.durationMinutes == nil { input.durationMinutes = 60 }
      }
      var projected = value.task
      projected.plannedAt = input.plannedAt
      projected.plannedDate = input.plannedDate
      projected.durationMinutes = input.durationMinutes
      let landing = landingLayouts(for: projected, dates: dates, width: width)
      if let target = landing.first(where: { $0.task.id == projected.id && $0.dayIndex == targetIndex }) {
        value.frame = target.frame
      }
      value.duration = input.durationMinutes ?? 60
      value.projectedTask = projected
      value.landingLayouts = landing
      value.settling = true
      let token = value.token
      let phase = value.landingPhase
      // The shadow and neighbouring columns start their final movement together.
      withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .smooth(duration: 0.24)) {
        interaction = value
      } completion: {
        guard interaction?.token == token, interaction?.landingPhase == phase else { return }
        interaction?.animationFinished = true
        if model.snapshot.tasks.contains(where: {
          $0.id == projected.id && $0.plannedAt == projected.plannedAt && $0.plannedDate == projected.plannedDate
            && $0.durationMinutes == projected.durationMinutes
        }) {
          finishLandingIfReady()
        } else {
          // Snapshot, cache and widget updates must not block the first landing frames.
          persistLanding(value, input: input)
        }
      }
    }
    private func persistLanding(_ value: CalendarTaskInteraction, input: TaskInput) {
      let token = value.token
      Task { @MainActor in
        do {
          try await model.mutate(.task(value.task.id, input))
          finishLandingIfReady()
        } catch {
          model.errorMessage = model.friendly(error)
          guard interaction?.token == token else { return }
          var restored = value
          restored.frame = value.originalFrame
          restored.projectedTask = value.task
          restored.landingLayouts = nil
          restored.animationFinished = false
          restored.handingOff = false
          restored.landingPhase = UUID()
          let rollbackPhase = restored.landingPhase
          withAnimation(.smooth(duration: 0.18)) { interaction = restored } completion: {
            guard let current = interaction, current.token == token, current.landingPhase == rollbackPhase else { return }
            // Errors must release the gesture even if a concurrent update changed the task.
            handoffLanding(current)
          }
        }
      }
    }
    private func positionTimeline(_ proxy: ScrollViewProxy) {
      var transaction = Transaction(); transaction.disablesAnimations = true
      withTransaction(transaction) { proxy.scrollTo("hour-\(scrollHour)", anchor: .topLeading) }
    }
    private func selectDate(_ date: Date) {
      guard interaction == nil, !isPaging, date != day else { return }
      pageDirection.sign = date > day ? 1 : -1
      isPaging = true
      withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .easeInOut(duration: 0.18)) {
        day = date
        timelineIdentity = UUID()
      } completion: {
        isPaging = false
      }
    }
    private func openWeekDay(_ date: Date) {
      guard !isPaging, interaction == nil, nativePointer == nil else { return }
      withAnimation(reduceMotion ? .easeOut(duration: 0.1) : .easeInOut(duration: 0.18)) {
        day = calendar.startOfDay(for: date)
        mode = .day
      }
    }
    private func finishMonthPreparation(_ month: Date) {
      if mode == .month { day = month; return }
      guard preparingMonth else { return }
      guard interaction == nil else { preparingMonth = false; return }
      withAnimation(.easeInOut(duration: reduceMotion ? 0.12 : 0.22)) {
        day = month
        mode = .month
        preparingMonth = false
      }
    }
    private func setMode(_ value: CalendarDisplayMode) {
      guard !isPaging, interaction == nil else { return }
      if value == .month, mode != .month {
        var transaction = Transaction(); transaction.disablesAnimations = true
        withTransaction(transaction) { preparingMonth = true }
        return
      }
      withAnimation(.easeInOut(duration: 0.18)) {
        preparingMonth = false
        if value == .day { day = calendar.startOfDay(for: .now) }
        mode = value
      }
    }
    private func shift(_ amount: Int) {
      guard interaction == nil else { return }
      selectDate(calendar.date(byAdding: mode == .month ? .month : .day,
        value: amount * (mode == .week ? 7 : 1), to: day) ?? day)
    }
    private func time(_ date: Date, hour: Int, minute: Int) -> Date { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date)! }
}
private struct CalendarOutgoingPeriod {
    let id = UUID()
    var dates: [Date]
    var direction: CGFloat
}
private struct CalendarTaskLayout: Identifiable {
    var task: TaskRecord
    var date: Date
    var dayIndex: Int
    var frame: CGRect
    var id: String { "\(task.id):\(dayIndex)" }
}
private struct CalendarTaskInteraction {
    let token = UUID()
    var task: TaskRecord
    var date: Date
    var sourceIndex: Int
    var originalFrame: CGRect
    var frame: CGRect
    var resizing: Bool
    var duration: Int
    var pointer: CGPoint
    var grabPoint: CGPoint
    var translation: CGSize = .zero
    var settling = false
    var projectedTask: TaskRecord?
    var landingLayouts: [CalendarTaskLayout]?
    var animationFinished = false
    var handingOff = false
    var landingPhase = UUID()
}
private struct CalendarInteractionShadow: View {
    var task: TaskRecord
    var duration: Int
    var body: some View {
      GeometryReader { geometry in
        VStack(alignment: .leading, spacing: 3) {
          Text(task.title).font(.caption.weight(.semibold))
            .strikethrough(task.completed).lineLimit(geometry.size.height > 65 ? 2 : 1)
          if geometry.size.height > 36 {
            Text("\(duration) мин").font(.system(size: 10)).foregroundStyle(.secondary)
          }
        }.padding(.horizontal, 7).padding(.vertical, geometry.size.height < 24 ? 1 : 4)
          .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading).clipped()
      }
    }
}
private struct CalendarTaskBlock: View {
    @Bindable var model: AppModel
    var task: TaskRecord
    var open: () -> Void
    var changed: (DragGesture.Value, Bool) -> Void
    var ended: () -> Void
    var cancelled: () -> Void
    @GestureState private var tracking = false
    private var color: Color { TaskTagStyle.color(task, tags: model.snapshot.tags) }
    private func drag(resizing: Bool) -> some Gesture {
      #if os(iOS)
      LongPressGesture(minimumDuration: 0.3, maximumDistance: 10)
        .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
        .updating($tracking) { value, state, _ in
          if case .second(true, _) = value { state = true }
        }
        .onChanged { value in
          if case .second(true, let drag?) = value { changed(drag, resizing) }
        }
        .onEnded { value in
          if case .second(true, _) = value { ended() }
        }
      #else
      DragGesture(minimumDistance: 3, coordinateSpace: .global)
        .updating($tracking) { _, state, _ in state = true }
        .onChanged { changed($0, resizing) }
        .onEnded { _ in ended() }
      #endif
    }
    var body: some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .top, spacing: 3) {
                  Text(task.title).font(.caption.weight(.semibold)).strikethrough(task.completed).lineLimit(geometry.size.height > 65 ? 2 : 1)
                  PendingSyncBadge(pending: model.visibleUnsyncedTaskIDs.contains(task.id))
                }
                if geometry.size.height > 42, let start = task.plannedAt {
                  Text(start.formatted(date: .omitted, time: .shortened) + (task.durationMinutes.map { " · \($0) мин" } ?? "")).font(.system(size: 10)).lineLimit(1)
                }
            }.padding(.horizontal, 7).padding(.top, geometry.size.height < 24 ? 1 : 4)
                .padding(.bottom, geometry.size.height < 32 ? 0 : 10).foregroundStyle(color)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 3).padding(.vertical, min(5, geometry.size.height / 5)) }.clipped()
                .contentShape(Rectangle()).onTapGesture(perform: open)
                .gesture(drag(resizing: false), including: model.canEdit && !task.completed ? .all : .none)
                .overlay(alignment: .bottom) {
                  if model.canEdit && !task.completed {
                    Capsule().fill(color.opacity(0.45)).frame(width: 24, height: geometry.size.height < 24 ? 2 : 3)
                      .frame(maxWidth: .infinity).padding(.vertical, geometry.size.height < 24 ? 1 : 4).contentShape(Rectangle())
                      .highPriorityGesture(drag(resizing: true)).accessibilityLabel("Изменить длительность")
                  }
                }
                .contextMenu {
                    Button("Открыть", action: open)
                    Button(task.completed ? "Вернуть в работу" : "Завершить") { model.perform(.completed(task.id, !task.completed)) }.disabled(!model.canEdit)
                    if task.recurrence != nil && !task.completed {
                      Button("Пропустить повторение", systemImage: "forward.end") { model.perform(.recurrenceAction(task.id, "skip")) }.disabled(!model.canEdit)
                    }
                    if !task.completed {
                      Button("Убрать из календаря") { model.perform(.task(task.id, CalendarTaskNavigation.unschedule(task))) }.disabled(!model.canEdit)
                    }
                }
        }.onChange(of: tracking) { _, active in if !active { cancelled() } }
    }
}

private struct CalendarTimelineHorizontalScroll: ViewModifier {
  var enabled: Bool
  func body(content: Content) -> some View {
    if enabled { ScrollView(.horizontal) { content } }
    else { content }
  }
}
