#if os(macOS)
import AppKit
import OSLog

/// The surrounding menu remains native; only a long tag submenu gets a viewport.
@MainActor
enum TaskTagMenuHeight {
  private static let observer = Observer()
  static func install() { _ = observer }

  @MainActor
  private final class Observer: NSObject {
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
      for item in menu.items {
        guard let source = item.submenu else { continue }
        if (item.attributedTitle?.string ?? item.title) == "Добавить тег" {
          guard !replacements.contains(where: { $0.parent === item }) else { continue }
          source.delegate?.menuNeedsUpdate?(source)
          source.update()
          guard source.numberOfItems > 8 else { continue }
          let replacement = Replacement(parent: item, source: source, root: root)
          replacements.append(replacement)
          item.submenu = replacement.menu
          logger.debug("Configured scrolling tag submenu, items: \(source.numberOfItems)")
        } else { configure(source, root: root) }
      }
    }
    @objc private func ended(_ notification: Notification) {
      guard let root = notification.object as? NSMenu, root.supermenu == nil else { return }
      if activeRoot === root { activeRoot = nil }
      for replacement in replacements where replacement.root === root {
        if replacement.parent?.submenu === replacement.menu { replacement.parent?.submenu = replacement.source }
      }
      replacements.removeAll { $0.root == nil || $0.root === root }
    }
  }

  private final class Replacement: NSObject, NSMenuDelegate {
    weak var parent: NSMenuItem?
    weak var root: NSMenu?
    let source: NSMenu
    let sourceDelegate: (any NSMenuDelegate)?
    let menu: NSMenu
    init(parent: NSMenuItem, source: NSMenu, root: NSMenu) {
      self.parent = parent; self.source = source; self.root = root
      sourceDelegate = source.delegate
      menu = NSMenu(title: source.title)
      super.init()
      menu.autoenablesItems = false
      menu.font = source.font
      menu.delegate = self
      rebuild()
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
      sourceDelegate?.menuNeedsUpdate?(source)
      source.update()
      rebuild()
    }
    private func rebuild() {
      let items = source.items
      let rowHeight = max(22, ceil(source.font.ascender - source.font.descender + 8))
      let width = max(80, ceil(source.size.width))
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
      scroll.documentView = document
      scroll.contentView.postsBoundsChangedNotifications = true
      NotificationCenter.default.addObserver(document, selector: #selector(TagRows.scrolled(_:)),
        name: NSView.boundsDidChangeNotification, object: scroll.contentView)
      let holder = NSMenuItem(title: "Теги", action: nil, keyEquivalent: "")
      holder.view = scroll
      menu.removeAllItems()
      menu.addItem(holder)
    }
    private func choose(_ index: Int) {
      guard source.items.indices.contains(index), source.items[index].isEnabled else { return }
      let source = source
      let delegate = sourceDelegate
      let item = source.items[index]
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
      let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail
      let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
      let y = (bounds.height - font.ascender + font.descender) / 2
      (title as NSString).draw(in: NSRect(x: 30, y: y, width: max(0, bounds.width - 40), height: bounds.height - y), withAttributes: attributes)
      if state != .off {
        ((state == .on ? "✓" : "−") as NSString).draw(in: NSRect(x: 10, y: y, width: 18, height: bounds.height - y), withAttributes: attributes)
      }
    }
  }
}
#endif
