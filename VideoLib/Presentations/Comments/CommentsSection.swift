import ComposableArchitecture
import SwiftUI

/// The reviews at the bottom of a title's page: asked for with the page, ten at a time with «Показать ещё».
struct CommentsSection: View {
    @Bindable var store: StoreOf<CommentsFeature>

    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.stackGap) {
            KPSectionTitle(title: "Отзывы", count: store.count > 0 ? store.count : nil)

            if let error = store.comments.error {
                KPErrorView(message: error.kpMessage) { store.send(.reload) }
                    .frame(height: 200)
            } else if let comments = store.comments.data {
                if comments.isEmpty {
                    Text(verbatim: "Отзывов пока нет")
                        .font(KP.font(14))
                        .foregroundStyle(KP.fg55)
                }
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(store.shown) { comment in
                        CommentView(comment: comment)
                            .equatable()
                            .environment(store)
                    }
                }
                .padding(.top, 4)
            } else {
                KPLoadingView().frame(height: 160)
            }

            if store.hasMore {
                let isLoading = store.paginationState == .loading
                Button {
                    store.send(.showMoreTapped)
                } label: {
                    Text(verbatim: "Показать ещё")
                        .opacity(isLoading ? 0 : 1)
                        .overlay { if isLoading { ProgressView().controlSize(.small) } }
                }
                .buttonStyle(KPSecondaryButtonStyle())
                .disabled(isLoading)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: 980, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, KP.gutter)
        // Also after the page was reloaded under it.
        .onChange(of: store.comments == .idle, initial: true) { _, isIdle in
            if isIdle { store.send(.onAppear) }
        }
        .alert($store.scope(state: \.alert, action: \.alert))
        .dialogSeverity(.critical)
        .sheet(isPresented: $store.isCommentPresented) {
            KPSheet(title: "Комментарий", symbol: "text.bubble.fill", width: 680) {
                if let comment = store.comment {
                    ScrollView(.vertical) {
                        CommentView(comment: comment)
                            .equatable()
                            .environment(store)
                    }
                    .scrollIndicators(.visible, axes: .vertical)
                    .frame(maxHeight: 460)
                } else {
                    KPLoadingView().frame(height: 120)
                }
            }
        }
    }
}
