// 独立快捷入口只显示系统日期，点按交给主应用处理，不读取日记、设置或共享容器。
import Foundation
import SwiftUI
import WidgetKit

private enum ShortcutURL {
  static let newDiary = URL(string: "jotsy-widget://open/new-diary?homeWidget=1")!
  static let todos = URL(string: "jotsy-widget://open/todos?homeWidget=1")!
}

private struct ShortcutEntry: TimelineEntry {
  let date: Date
}

private struct ShortcutProvider: TimelineProvider {
  func placeholder(in context: Context) -> ShortcutEntry {
    ShortcutEntry(date: Date())
  }

  func getSnapshot(in context: Context, completion: @escaping (ShortcutEntry) -> Void) {
    completion(ShortcutEntry(date: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<ShortcutEntry>) -> Void) {
    let now = Date()
    var entries = [ShortcutEntry(date: now)]
    guard context.family == .systemSmall else {
      completion(Timeline(entries: entries, policy: .never))
      return
    }

    // 预排一周，避免依赖系统恰好在零点唤醒扩展。按当地日界推进，兼容夏令时。
    let calendar = Calendar.current
    var cursor = now
    for _ in 0..<7 {
      guard let midnight = calendar.dateInterval(of: .day, for: cursor)?.end else { break }
      entries.append(ShortcutEntry(date: midnight))
      cursor = midnight
    }
    completion(Timeline(entries: entries, policy: .atEnd))
  }
}

private struct ShortcutView: View {
  @Environment(\.widgetFamily) private var family
  let date: Date

  private var isHomeScreen: Bool {
    family == .systemSmall || family == .systemMedium
  }

  var body: some View {
    if #available(iOSApplicationExtension 17.0, *) {
      content.containerBackground(for: .widget) {
        if isHomeScreen { Color(uiColor: .systemBackground) }
      }
    } else if isHomeScreen {
      content.padding(14).background(Color(uiColor: .systemBackground))
    } else {
      content
    }
  }

  @ViewBuilder private var content: some View {
    if #available(iOSApplicationExtension 16.0, *), family == .accessoryCircular {
      ZStack {
        AccessoryWidgetBackground()
        Image(systemName: "square.and.pencil").font(.title3.weight(.semibold))
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text("widget.newDiary"))
      .accessibilityAddTraits(.isLink)
      .widgetURL(ShortcutURL.newDiary)
    } else if family == .systemMedium {
      HStack(spacing: 0) {
        Link(destination: ShortcutURL.newDiary) {
          action("widget.newDiary", symbol: "square.and.pencil", tint: .indigo)
        }
        Divider().padding(.vertical, 10)
        Link(destination: ShortcutURL.todos) {
          action("widget.todos", symbol: "checklist", tint: .teal)
        }
      }
    } else {
      VStack(spacing: 6) {
        Text(date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
          .font(.subheadline.weight(.medium))
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .minimumScaleFactor(0.75)
        action("widget.newDiary", symbol: "square.and.pencil", tint: .indigo)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text("widget.newDiary"))
      .accessibilityValue(Text(date, style: .date))
      .accessibilityAddTraits(.isLink)
      .widgetURL(ShortcutURL.newDiary)
    }
  }

  private func action(_ title: LocalizedStringKey, symbol: String, tint: Color) -> some View {
    VStack(spacing: 8) {
      Image(systemName: symbol)
        .font(.title2.weight(.medium))
        .frame(width: 44, height: 44)
        .background(tint.opacity(0.15), in: Circle())
        .accessibilityHidden(true)
      Text(title)
        .font(.headline)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
    .foregroundStyle(.primary)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .contentShape(Rectangle())
  }
}

@main
struct JotsyWidgets: Widget {
  private var families: [WidgetFamily] {
    if #available(iOSApplicationExtension 16.0, *) {
      return [.systemSmall, .systemMedium, .accessoryCircular]
    }
    return [.systemSmall, .systemMedium]
  }

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "JotsyWidgets", provider: ShortcutProvider()) { entry in
      ShortcutView(date: entry.date)
    }
    .configurationDisplayName(Text("widget.name"))
    .description(Text("widget.description"))
    .supportedFamilies(families)
  }
}
