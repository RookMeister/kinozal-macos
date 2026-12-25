import Defaults
import SwiftUI

/// Over the pages while the site refuses this Mac: nothing is asked of it until «Повторить» is pressed. «История», the
/// downloads and what's downloaded go on without it.
struct SiteClosedBar: View {
    let ban: SiteBan

    @State private var isTrying = false
    @State private var isStillClosed = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "hand.raised.fill")
                .foregroundStyle(KP.fg55)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: ban.text)
                    .font(KP.font(13.5, .semibold))
                    .foregroundStyle(KP.fg)
                Text(verbatim: isStillClosed ? "Пока закрыто. Проверьте, открывается ли сайт в браузере." : "КиноЗал к нему не обращается. «История» и загрузки работают.")
                    .font(KP.font(12.5))
                    .foregroundStyle(KP.fg55)
            }
            .fixedSize(horizontal: false, vertical: true)
            Button {
                isTrying = true
                Task {
                    isStillClosed = await !SiteAccess.retry()
                    isTrying = false
                }
            } label: { Text(verbatim: isTrying ? "Проверяем…" : "Повторить") }
                .buttonStyle(KPSecondaryButtonStyle(size: 13))
                .disabled(isTrying)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KP.surface))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 4)
        .padding(.horizontal, KP.gutter)
        .padding(.bottom, 18)
    }
}
