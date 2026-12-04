import SwiftUI

/// On an iPhone Duo, the board's controls move into the system column — the
/// strip the device keeps beside the safe area for its clock — hanging from
/// under the clock, and the board takes the whole safe area. Everywhere else,
/// or when the column can't hold them, they float over the board's corner.
extension GameView {
    /// The controls and the tab bar the system also puts in the column, with
    /// some air between them.
    private static var columnMinHeight: CGFloat { 480 }

    var withSystemColumn: some View {
        GeometryReader { area in
            if let column = devicePosture.systemColumn, let top = controlsTop(in: column, area) {
                let trailing = (column.side == .right) == (layoutDirection == .leftToRight)
                let parked =
                    controls(fitLast: true)
                    .padding(.top, top)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .centered(in: column)
                HStack(spacing: 0) {
                    if !trailing { parked }
                    content(controlsInColumn: true)
                    if trailing { parked }
                }
                .ignoresSafeArea(.container, edges: trailing ? .trailing : .leading)
            } else {
                content(controlsInColumn: false)
            }
        }
    }

    /// How far below this view's top the controls start: at the end of the
    /// clock, in window space. Nil when the column below it can't hold them.
    private func controlsTop(in column: SystemColumn, _ area: GeometryProxy) -> CGFloat? {
        let frame = area.frame(in: .global)
        let start = max(column.free.lowerBound, frame.minY)
        guard column.free.upperBound - start >= Self.columnMinHeight else { return nil }
        return start - frame.minY
    }
}
