import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

public enum AppAccent: String, CaseIterable, Identifiable {
  case violet, blue, cyan, teal, green, amber, orange, pink, red, graphite, system, custom
  public static let preferenceKey = "trackit.accentColor"
  static let customPreferenceKey = "trackit.customAccentColor"
  static let defaultCustomHex = "#6558E8"
  static let palette: [Self] = [.system, .violet, .blue, .cyan, .teal, .green, .orange, .pink, .red, .custom]
  static var systemColorAvailable: Bool {
    #if os(macOS)
    guard let value = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleAccentColor"] as? NSNumber else { return false }
    return value.intValue >= -1
    #else
    return false
    #endif
  }
  public var id: Self { self }
  var title: String {
    switch self {
    case .violet: "Фиолетовый"
    case .blue: "Синий"
    case .cyan: "Голубой"
    case .teal: "Бирюзовый"
    case .green: "Зелёный"
    case .amber: "Золотой"
    case .orange: "Оранжевый"
    case .pink: "Розовый"
    case .red: "Красный"
    case .graphite: "Графитовый"
    case .system: "Как в системе"
    case .custom: "Свой цвет"
    }
  }
  private var hex: String? {
    switch self {
    case .violet: "#6558E8"
    case .blue: "#3478F6"
    case .cyan: "#0891B2"
    case .teal: "#0D9488"
    case .green: "#258544"
    case .amber: "#B7790B"
    case .orange: "#D96716"
    case .pink: "#D33C89"
    case .red: "#D84949"
    case .graphite: "#667085"
    case .system: nil
    case .custom: UserDefaults.standard.string(forKey: Self.customPreferenceKey) ?? Self.defaultCustomHex
    }
  }
  var color: Color { resolvedColor(customHex: UserDefaults.standard.string(forKey: Self.customPreferenceKey) ?? Self.defaultCustomHex) }
  func resolvedColor(customHex: String) -> Color {
    if self == .custom { return Color(hex: customHex) }
    if let hex { return Color(hex: hex) }
    #if os(macOS)
    if Self.systemColorAvailable { return Color(nsColor: .controlAccentColor) }
    #endif
    return Self.violet.color
  }
  var brandHighlight: Color { self == .violet ? Color(hex: "#8174F3") : lightened(by: 0.22) }
  var buttonHighlight: Color { self == .violet ? Color(hex: "#796AF0") : lightened(by: 0.14) }
  private func lightened(by amount: Double) -> Color {
    guard let hex else { return color }
    let value = UInt32(hex.dropFirst(), radix: 16) ?? 0x6558E8
    func channel(_ shift: UInt32) -> Double {
      let component = Double((value >> shift) & 255) / 255
      return component + (1 - component) * amount
    }
    return Color(red: channel(16), green: channel(8), blue: channel(0))
  }
}

public extension View {
  func trackItAccent() -> some View { modifier(AppAccentAppearance()) }
}

private struct AppAccentAppearance: ViewModifier {
  @AppStorage(AppAccent.preferenceKey) private var accent: AppAccent = .violet
  @AppStorage(AppAccent.customPreferenceKey) private var customHex = AppAccent.defaultCustomHex
  @State private var systemAvailable = AppAccent.systemColorAvailable
  func body(content: Content) -> some View {
    content.accentColor(accent == .system && systemAvailable ? nil : accent.resolvedColor(customHex: customHex))
      .tint(accent.resolvedColor(customHex: customHex))
      #if os(macOS)
      .onReceive(NotificationCenter.default.publisher(for: NSColor.systemColorsDidChangeNotification)) { _ in
        systemAvailable = AppAccent.systemColorAvailable
      }
      .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
        systemAvailable = AppAccent.systemColorAvailable
      }
      #endif
  }
}

struct AccentColorSelection: View {
  @Binding var selected: AppAccent
  @Binding var customHex: String
  @State private var customPickerOpened = false
  @State private var systemAvailable = AppAccent.systemColorAvailable
  private var customColor: Binding<Color> {
    Binding(get: { Color(hex: customHex) }, set: { value in
      guard let hex = Self.hex(value) else { return }
      customPickerOpened = true
      customHex = hex
      selected = .custom
    })
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(selected.title).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
        ForEach(AppAccent.palette) { item in
          if item == .custom {
            VStack(spacing: 3) {
              ColorPicker("Свой цвет", selection: customColor, supportsOpacity: false)
                .labelsHidden().frame(width: 32, height: 32).clipShape(Circle()).opacity(0.01)
                .overlay {
                  Circle().fill(Color(hex: customHex))
                    .overlay {
                      Image(systemName: selected == .custom ? "checkmark" : "paintbrush.pointed")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    }.allowsHitTesting(false)
                }
                .padding(5)
                .overlay { Circle().strokeBorder(selected == .custom ? Color(hex: customHex).opacity(0.5) : .clear, lineWidth: 2).allowsHitTesting(false) }
                .simultaneousGesture(TapGesture().onEnded {
                  customPickerOpened = true
                  selected = .custom
                })
              caption("Свой цвет")
            }.frame(maxWidth: .infinity).help("Выбрать свой цвет")
              .accessibilityAddTraits(selected == .custom ? .isSelected : [])
          } else {
            Button { selected = item } label: {
              VStack(spacing: 3) {
                Circle().fill(item == .system && !systemAvailable ? .clear : item.color)
                  .frame(width: 32, height: 32)
                  .overlay { Circle().strokeBorder(item == .system && !systemAvailable ? Color.secondary.opacity(0.25) : .clear) }
                  .overlay {
                    if selected == item && (item != .system || systemAvailable) {
                      Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    }
                  }.padding(5)
                  .overlay { Circle().strokeBorder(selected == item && (item != .system || systemAvailable) ? item.color.opacity(0.5) : .clear, lineWidth: 2) }
                caption(item == .system ? "Как в системе" : " ").accessibilityHidden(item != .system)
              }.frame(maxWidth: .infinity).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(item == .system && !systemAvailable)
              .help(item == .system && !systemAvailable ? "В системе не выбран акцентный цвет" : item.title)
              .accessibilityLabel(item.title + (item == .violet ? ", по умолчанию" : ""))
              .accessibilityAddTraits(selected == item ? .isSelected : [])
          }
        }
      }
    }
    .onAppear { normalizeSystemSelection() }
    #if os(macOS)
    .onDisappear {
      if customPickerOpened && NSColorPanel.sharedColorPanelExists {
        NSColorPanel.shared.close()
      }
      customPickerOpened = false
    }
    .onReceive(NotificationCenter.default.publisher(for: NSColor.systemColorsDidChangeNotification)) { _ in
      systemAvailable = AppAccent.systemColorAvailable
      normalizeSystemSelection()
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      systemAvailable = AppAccent.systemColorAvailable
      normalizeSystemSelection()
    }
    #endif
  }
  private func normalizeSystemSelection() {
    if selected == .system && !systemAvailable { selected = .violet }
  }
  private func caption(_ title: String) -> some View {
    Text(title).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
  }
  private static func hex(_ value: Color) -> String? {
    #if os(macOS)
    guard let rgb = NSColor(value).usingColorSpace(.sRGB) else { return nil }
    let components = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
    #else
    var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
    guard UIColor(value).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
    let components = [red, green, blue]
    #endif
    let bytes = components.map { Int((min(1, max(0, $0)) * 255).rounded()) }
    return String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
  }
}
