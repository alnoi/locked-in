import SwiftUI

enum TaskSelectionMenuKind: String {
  case tags = "Теги"
  case projects = "Проекты"
}

extension View {
  func boundedTaskSelectionMenu(_ kind: TaskSelectionMenuKind, titles: [String]) -> some View {
    #if os(macOS)
    modifier(TaskSelectionMenuRegistration(kind: kind, titles: titles))
    #else
    self
    #endif
  }
}

#if os(macOS)
import AppKit
import OSLog

private enum TaskMenuLayout {
  static let textInset: CGFloat = 24
  static let trailingInset: CGFloat = 16
}

/// Native menus keep their items and actions; long tag/project choices get the same viewport.
@MainActor
enum TaskTagMenuHeight {
  private static let observer = Observer()
  static func install() { _ = observer }
  static func register(_ id: UUID, kind: TaskSelectionMenuKind, titles: [String]) {
    observer.rootMenus[id] = RootMenu(kind: kind, titles: titles)
  }
  static func unregister(_ id: UUID) { observer.rootMenus[id] = nil }

  private struct RootMenu {
    var kind: TaskSelectionMenuKind
    var titles: [String]
  }

  @MainActor
  private final class Observer: NSObject {
    var rootMenus: [UUID: RootMenu] = [:]
    private var replacements: [Replacement] = []
    private weak var activeRoot: NSMenu?
    private var configuring = false
    private let logger = Logger(subsystem: "com.alan.planner", category: "TagMenu")
    override init() {
      super.init()
      NotificationCenter.default.addObserver(self, selector: #selector(began(_:)),
        name: NSMenu.didBeginTrackingNotification, object: nil)
      NotificationCenter.default.addObserver(self, selector: #selector(ended(_:)),
        name: NSMenu.didEndTrackingNotification, object: nil)
      for name in [NSMenu.didAddItemNotification, NSMenu.didChangeItemNotification] {
        NotificationCenter.default.addObserver(self, selector: #selector(changed(_:)), name: name, object: nil)
      }
    }
    @objc private func began(_ notification: Notification) {
      guard let root = notification.object as? NSMenu, root.supermenu == nil else { return }
      activeRoot = root
      logger.debug("Root menu tracking began, items: \(root.numberOfItems)")
      refresh(root)
    }
    @objc private func changed(_ notification: Notification) {
      if let root = activeRoot { refresh(root) }
    }
    private func refresh(_ root: NSMenu) {
      guard !configuring else { return }
      configuring = true
      defer { configuring = false }
      configure(root, root: root)
    }
    private func configure(_ menu: NSMenu, root: NSMenu) {
      if menu === root {
        if replacements.contains(where: { $0.isRoot && $0.root === root }) { return }
        let items = menu.items.filter { !$0.isHidden && !$0.isSeparatorItem }
        if items.count > 8, items.allSatisfy({ $0.submenu == nil }),
          let registration = rootMenus.values.first(where: { $0.titles == items.map { $0.attributedTitle?.string ?? $0.title } }) {
          let replacement = Replacement(source: menu, root: root, kind: registration.kind)
          replacements.append(replacement)
          replacement.install()
          logger.debug("Configured scrolling root menu, items: \(items.count)")
          return
        }
      }
      for item in menu.items {
        guard let source = item.submenu else { continue }
        let title = item.attributedTitle?.string ?? item.title
        let kind: TaskSelectionMenuKind?
        switch title {
        case "Добавить тег": kind = .tags
        case "Переместить в проект": kind = .projects
        default: kind = nil
        }
        if let kind {
          guard !replacements.contains(where: { $0.parent === item }) else { continue }
          source.delegate?.menuNeedsUpdate?(source)
          source.update()
          guard source.items.filter({ !$0.isHidden && !$0.isSeparatorItem }).count > 8 else { continue }
          let replacement = Replacement(parent: item, source: source, root: root, kind: kind)
          replacements.append(replacement)
          replacement.install()
          item.submenu = replacement.menu
          logger.debug("Configured scrolling submenu, items: \(source.numberOfItems)")
        } else { configure(source, root: root) }
      }
    }
    @objc private func ended(_ notification: Notification) {
      guard let root = notification.object as? NSMenu, root.supermenu == nil else { return }
      if activeRoot === root { activeRoot = nil }
      configuring = true
      defer { configuring = false }
      for replacement in replacements where replacement.root === root { replacement.restore() }
      replacements.removeAll { $0.root == nil || $0.root === root }
    }
  }

  private final class Replacement: NSObject, NSMenuDelegate {
    weak var parent: NSMenuItem?
    weak var root: NSMenu?
    let source: NSMenu
    let sourceDelegate: (any NSMenuDelegate)?
    let menu: NSMenu
    private let kind: TaskSelectionMenuKind
    private let originalItems: [NSMenuItem]?
    private let originalVisibility: [Bool]
    private var restored = false
    private let originalAutoenablesItems: Bool
    private var presentedItems: [NSMenuItem] = []
    private var viewportItem: NSMenuItem?
    var isRoot: Bool { originalItems != nil }
    init(parent: NSMenuItem? = nil, source: NSMenu, root: NSMenu, kind: TaskSelectionMenuKind) {
      self.parent = parent; self.source = source; self.root = root; self.kind = kind
      sourceDelegate = source.delegate
      originalItems = parent == nil ? source.items : nil
      originalVisibility = source.items.map(\.isHidden)
      originalAutoenablesItems = source.autoenablesItems
      menu = parent == nil ? source : NSMenu(title: source.title)
      super.init()
      menu.autoenablesItems = false
      if !isRoot {
        menu.font = source.font
        menu.delegate = self
      }
    }
    func install() { rebuild() }
    func menuNeedsUpdate(_ menu: NSMenu) {
      guard !isRoot else { return }
      sourceDelegate?.menuNeedsUpdate?(source)
      source.update()
      rebuild()
    }
    func restore() {
      restored = true
      if let originalItems {
        for (item, hidden) in zip(originalItems, originalVisibility) { item.isHidden = hidden }
        if let viewportItem, menu.items.contains(where: { $0 === viewportItem }) { menu.removeItem(viewportItem) }
        menu.autoenablesItems = originalAutoenablesItems
      } else if parent?.submenu === menu { parent?.submenu = source }
    }
    private func rebuild() {
      let items = (originalItems ?? source.items).filter { !$0.isHidden && !$0.isSeparatorItem }
      presentedItems = items
      let rowHeight = max(22, ceil(source.font.ascender - source.font.descender + 8))
      let titleWidth = items.map {
        (($0.attributedTitle?.string ?? $0.title) as NSString).size(withAttributes: [.font: source.font]).width
      }.max() ?? 0
      let width: CGFloat = kind == .tags ? 100
        : min(360, max(120, ceil(titleWidth) + TaskMenuLayout.textInset + TaskMenuLayout.trailingInset))
      let height = CGFloat(min(8, items.count)) * rowHeight
      let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: height))
      scroll.drawsBackground = false
      scroll.hasVerticalScroller = items.count > 8
      scroll.scrollerStyle = .overlay
      scroll.borderType = .noBorder
      scroll.autoresizingMask = [.width]
      let document = TagRows(items: items, font: source.font, width: width, rowHeight: rowHeight)
      document.choose = { [weak self] index in self?.choose(index) }
      document.cancel = { [weak self] in self?.root?.cancelTracking() }
      document.autoresizingMask = [.width]
      scroll.documentView = document
      scroll.contentView.postsBoundsChangedNotifications = true
      NotificationCenter.default.addObserver(document, selector: #selector(TagRows.scrolled(_:)),
        name: NSView.boundsDidChangeNotification, object: scroll.contentView)
      let holder = NSMenuItem(title: kind.rawValue, action: nil, keyEquivalent: "")
      holder.view = scroll
      viewportItem = holder
      if let originalItems {
        menu.addItem(holder)
        for item in originalItems {
          guard !restored else { return }
          item.isHidden = true
        }
      } else {
        menu.removeAllItems()
        menu.addItem(holder)
      }
    }
    private func choose(_ index: Int) {
      guard presentedItems.indices.contains(index), presentedItems[index].isEnabled else { return }
      let source = source
      let delegate = sourceDelegate
      let item = presentedItems[index]
      let target = item.target
      let action = item.action
      root?.cancelTracking()
      DispatchQueue.main.async {
        withExtendedLifetime((source, delegate, item, target)) {
          if let action { NSApp.sendAction(action, to: target, from: item) }
        }
      }
    }
  }

  private final class TagRows: NSView {
    var choose: ((Int) -> Void)?
    var cancel: (() -> Void)?
    private var rows: [TagRow] = []
    private var highlighted: Int? { didSet { for (index, row) in rows.enumerated() { row.hovered = index == highlighted } } }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    init(items: [NSMenuItem], font: NSFont, width: CGFloat, rowHeight: CGFloat) {
      super.init(frame: NSRect(x: 0, y: 0, width: width, height: CGFloat(items.count) * rowHeight))
      for (index, item) in items.enumerated() {
        let row = TagRow(frame: NSRect(x: 0, y: CGFloat(index) * rowHeight, width: width, height: rowHeight))
        row.title = item.title; row.state = item.state; row.isEnabled = item.isEnabled; row.font = font
        row.tag = index; row.target = self; row.action = #selector(pressed(_:))
        row.autoresizingMask = [.width]
        row.hover = { [weak self] inside in self?.highlighted = inside && item.isEnabled ? index : nil }
        row.setAccessibilityLabel(item.title)
        row.setAccessibilityValue(item.state == .on ? "Выбран" : "Не выбран")
        rows.append(row); addSubview(row)
      }
    }
    required init?(coder: NSCoder) { nil }
    deinit { NotificationCenter.default.removeObserver(self) }
    @objc private func pressed(_ sender: NSButton) { choose?(sender.tag) }
    @objc func scrolled(_ notification: Notification) {
      guard let window else { return }
      let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
      highlighted = visibleRect.contains(point) ? rows.firstIndex { $0.isEnabled && $0.frame.contains(point) } : nil
    }
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if window != nil { window?.makeFirstResponder(self) }
    }
    override func keyDown(with event: NSEvent) {
      switch event.keyCode {
      case 125, 126:
        let enabled = rows.indices.filter { rows[$0].isEnabled }
        guard !enabled.isEmpty else { return }
        let current = highlighted.flatMap { enabled.firstIndex(of: $0) }
        let next = current.map { ($0 + (event.keyCode == 125 ? 1 : enabled.count - 1)) % enabled.count }
          ?? (event.keyCode == 125 ? 0 : enabled.count - 1)
        highlighted = enabled[next]
        rows[enabled[next]].scrollToVisible(rows[enabled[next]].bounds)
      case 36, 76: if let highlighted { choose?(highlighted) }
      case 53: cancel?()
      default: super.keyDown(with: event)
      }
    }
  }

  private final class TagRow: NSButton {
    var hover: ((Bool) -> Void)?
    var hovered = false { didSet { needsDisplay = true } }
    private var area: NSTrackingArea?
    override var isFlipped: Bool { true }
    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      if let area { removeTrackingArea(area) }
      let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
      addTrackingArea(area); self.area = area
    }
    override func mouseEntered(with event: NSEvent) { hover?(true) }
    override func mouseExited(with event: NSEvent) { hover?(false) }
    override func draw(_ dirtyRect: NSRect) {
      let selected = hovered && isEnabled
      if selected {
        NSColor.selectedContentBackgroundColor.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 5, yRadius: 5).fill()
      }
      let color: NSColor = !isEnabled ? .disabledControlTextColor : selected ? .selectedMenuItemTextColor : .labelColor
      let font = font ?? .menuFont(ofSize: 0)
      let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .left; paragraph.lineBreakMode = .byTruncatingTail
      let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
      let y = (bounds.height - font.ascender + font.descender) / 2
      (title as NSString).draw(in: NSRect(x: TaskMenuLayout.textInset, y: y, width: max(0, bounds.width - TaskMenuLayout.textInset - TaskMenuLayout.trailingInset), height: bounds.height - y), withAttributes: attributes)
      if state != .off {
        ((state == .on ? "✓" : "−") as NSString).draw(in: NSRect(x: 10, y: y, width: 18, height: bounds.height - y), withAttributes: attributes)
      }
    }
  }
}

private struct TaskSelectionMenuRegistration: ViewModifier {
  var kind: TaskSelectionMenuKind
  var titles: [String]
  @State private var id = UUID()
  func body(content: Content) -> some View {
    content
      .onAppear { TaskTagMenuHeight.register(id, kind: kind, titles: titles) }
      .onChange(of: titles) { _, value in TaskTagMenuHeight.register(id, kind: kind, titles: value) }
      .onDisappear { TaskTagMenuHeight.unregister(id) }
  }
}
#endif
