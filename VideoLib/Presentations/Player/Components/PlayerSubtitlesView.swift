import ComposableArchitecture
import SwiftUI

/// The subtitles downloaded beside a film, over the picture (the stream's own are drawn by the system). They step up
/// above the controls while those are shown.
struct PlayerSubtitlesView: View {
    @Environment(StoreOf<PlayerFeature>.self) private var store

    var body: some View {
        GeometryReader { geometry in
            if let text = store.subtitleCues?.text(at: store.currentTime), !store.isPictureInPictureActive {
                let size = max(18, geometry.size.height * 0.042)
                Text(verbatim: text)
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .shadow(color: .black, radius: 1.5)
                    .shadow(color: .black.opacity(0.8), radius: 4, y: 1)
                    .padding(.horizontal, geometry.size.width * 0.1)
                    .padding(.bottom, store.isMaskShow ? 190 : geometry.size.height * 0.06)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .animation(.easeInOut(duration: 0.28), value: store.isMaskShow)
            }
        }
        .allowsHitTesting(false)
    }
}
