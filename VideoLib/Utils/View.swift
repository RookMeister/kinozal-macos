import Defaults
import SwiftUI

extension View {
    func viewModifier(
        @ViewBuilder body: (_ content: Self) -> some View
    ) -> some View {
        body(self)
    }
}
