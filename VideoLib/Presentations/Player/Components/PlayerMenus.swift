import ComposableArchitecture
import Defaults
import SwiftUI

// The player's menus, each a view of its own: the time moves ten times a second, and a menu drawn again with it closes its
// submenus under the pointer. They must not read the time.

/// The choice of subtitles, here and in the menu bar's «Воспроизведение».
struct PlayerSubtitlesPicker: View {
    let store: StoreOf<PlayerFeature>

    var body: some View {
        Picker("Субтитры", selection: Binding {
            store.shownSubtitles
        } set: { subtitles in
            store.send(.subtitlesSelected(subtitles))
        }) {
            Text(verbatim: "Без субтитров").tag(nil as String?)

            ForEach(store.subtitlesOptions) { subtitles in
                Text(subtitles.displayName).tag(subtitles.tag as String?)
            }
        }
    }
}

/// The speed, here and in the menu bar's «Воспроизведение».
struct PlayerRatePicker: View {
    @Default(.rate) private var rate

    var body: some View {
        Picker("Скорость", systemImage: "gauge.with.needle", selection: $rate) {
            ForEach(PlayerEngine.rates, id: \.self) { value in
                Text(verbatim: value == 1 ? "Обычная" : "\(value)×").tag(value)
            }
        }
    }
}

struct PlayerSubtitlesMenu: View {
    @Environment(StoreOf<PlayerFeature>.self) private var store

    var body: some View {
        Menu {
            PlayerSubtitlesPicker(store: store)
                .pickerStyle(.inline)
        } label: {
            Image(systemName: store.shownSubtitles == nil ? "captions.bubble" : "captions.bubble.fill")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(KPGlassIconButtonStyle(onPress: store.lockWhilePressed))
        .fixedSize()
        .help("Субтитры")
        .accessibilityLabel(Text(verbatim: "Субтитры"))
    }
}

/// The voice-over, the quality, the speed, the sleep timer and the picture.
struct PlayerSettingsMenu: View {
    @Environment(StoreOf<PlayerFeature>.self) private var store

    @Default(.videoGravity) private var videoGravity
    @Default(.ambientLight) private var ambientLight
    @Default(.isUserPremium) private var isUserPremium

    var body: some View {
        Menu {
            if store.actings.count > 1 {
                Picker("Озвучка", systemImage: "waveform", selection: Binding {
                    store.voiceActing.variant
                } set: { variant in
                    guard let acting = store.actings.first(where: { $0.variant == variant }) else { return }
                    store.send(.voiceSelected(acting))
                }) {
                    ForEach(store.actings) { acting in
                        Text(verbatim: voiceLabel(acting)).tag(acting.variant)
                    }
                }
                .pickerStyle(.menu)
            }

            if !store.playsFile, !store.movie.getAvailableQualities().isEmpty {
                Picker("Качество", systemImage: "4k.tv", selection: Binding {
                    store.quality
                } set: {
                    store.send(.qualitySelected($0))
                }) {
                    ForEach(store.movie.getAvailableQualities(), id: \.self) { value in
                        Text(value).tag(value)
                    }
                }
                .pickerStyle(.menu)
            }

            PlayerRatePicker()
                .pickerStyle(.menu)

            Picker("Таймер сна", systemImage: "moon.zzz", selection: Binding {
                store.timer
            } set: {
                store.send(.timerSelected($0))
            }) {
                Text(verbatim: "Выключен").tag(nil as Int?)

                ForEach(store.times, id: \.self) { time in
                    Text(verbatim: time == -1 ? "До конца серии" : time >= 3600 ? "1 час" : "\(time / 60) минут").tag(time as Int?)
                }
            }
            .pickerStyle(.menu)

            Picker("Картинка", systemImage: "arrow.up.left.and.arrow.down.right.rectangle", selection: $videoGravity) {
                ForEach(VideoGravity.allCases) { videoGravity in
                    Text(videoGravity.localizedKey).tag(videoGravity)
                }
            }
            .pickerStyle(.menu)

            Toggle(isOn: $ambientLight) {
                Label("Подсветка вокруг видео", systemImage: "light.panel")
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(KPGlassIconButtonStyle(onPress: store.lockWhilePressed))
        .fixedSize()
        .help("Озвучка, качество, скорость, таймер сна")
        .accessibilityLabel(Text(verbatim: "Озвучка, качество, скорость, таймер сна"))
    }

    /// «Дубляж  ·  42% · с рекламой»: the share of the viewers and the site's marks, as on the title's page.
    private func voiceLabel(_ acting: MovieVoiceActing) -> String {
        var parts: [String] = []
        if let percent = store.popularity.first(where: { $0.name == acting.name })?.percent {
            parts.append(percent < 1 ? "<1%" : "\(Int(percent.rounded()))%")
        }
        if acting.isAds == "1" { parts.append("с рекламой") }
        if acting.isCamrip == "1" { parts.append("CAMRip") }
        if acting.isDirector == "1" { parts.append("реж. версия") }
        if acting.isPremium, isUserPremium == nil { parts.append("Premium") }
        return parts.isEmpty ? acting.name : "\(acting.name)  ·  \(parts.joined(separator: " · "))"
    }
}

extension StoreOf<PlayerFeature> {
    /// The controls stay while one of them is held down.
    func lockWhilePressed(_ isPressed: Bool) {
        send(isPressed ? .lockMask(true) : .unlockMask(true), animation: .easeInOut)
    }
}
