import SwiftUI
import WidgetKit

@main
struct AuraWidgets: WidgetBundle {
  var body: some Widget { AuraPlayerWidget() }
}

struct AuraPlayerWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: PlayerState.widget, provider: Provider()) { entry in
      PlayerView(entry: entry).containerBackground(.background, for: .widget)
    }
    .configurationDisplayName("AURA")
    .description("What is playing, with buttons")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

struct Entry: TimelineEntry {
  let date: Date
  let state: PlayerState
  let cover: UIImage?
}

struct Provider: TimelineProvider {
  private func current() -> Entry {
    let state = PlayerState.load()
    let cover = state.hasCover ? PlayerState.cover.flatMap { UIImage(contentsOfFile: $0.path) } : nil
    return Entry(date: .now, state: state, cover: cover)
  }

  func placeholder(in context: Context) -> Entry { Entry(date: .now, state: PlayerState(), cover: nil) }
  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(current()) }
  /// The app says when there is something new.
  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    completion(Timeline(entries: [current()], policy: .never))
  }
}

struct PlayerView: View {
  @Environment(\.widgetFamily) private var family
  let entry: Entry

  private var state: PlayerState { entry.state }

  var body: some View {
    if family == .systemSmall {
      VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .top) {
          cover.frame(width: 52, height: 52)
          Spacer()
          playButton
        }
        Spacer(minLength: 0)
        text
      }
    } else {
      HStack(spacing: 16) {
        cover.aspectRatio(1, contentMode: .fit)
        VStack(alignment: .leading, spacing: 12) {
          text
          HStack(spacing: 12) {
            // Without anything to play there is nothing to move in either.
            if state.title != nil {
              if state.spoken {
                button(.back, "gobackward.15", "Back 15 seconds")
              } else {
                button(.previous, "backward.fill", "Previous")
              }
            }
            playButton
            if state.title != nil {
              if state.spoken {
                button(.forward, "goforward.30", "Forward 30 seconds")
              } else {
                button(.next, "forward.fill", "Next")
              }
            }
          }
        }
        Spacer(minLength: 0)
      }
    }
  }

  private var cover: some View {
    ZStack {
      if let image = entry.cover {
        Image(uiImage: image).resizable().scaledToFill()
      } else {
        LinearGradient(
          colors: [Color(red: 0.42, green: 0.36, blue: 0.91), Color(red: 0.85, green: 0.42, blue: 0.68)],
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
        Image(systemName: "music.note").foregroundStyle(.white)
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: 10))
    .accessibilityHidden(true)
  }

  private var text: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(verbatim: state.title ?? "AURA").font(.headline).lineLimit(family == .systemSmall ? 2 : 1)
      if let artist = state.artist {
        Text(verbatim: artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
      }
    }
  }

  @ViewBuilder private var playButton: some View {
    if state.playing {
      button(.pause, "pause.fill", "Pause")
    } else {
      button(.play, "play.fill", "Play")
    }
  }

  private func button(_ command: PlayerCommand, _ symbol: String, _ label: LocalizedStringKey) -> some View {
    Button(intent: PlayerIntent(command)) {
      Image(systemName: symbol).frame(width: 44, height: 44)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(label))
  }
}
