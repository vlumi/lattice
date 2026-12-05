import SwiftUI

/// The board's controls: help and Undo (Cancel while a dot is pending) always,
/// Fit only when the camera has moved. They float over the board's
/// bottom-trailing corner, which the board reserves (see
/// Layout.controlsClearInset), or sit in an iPhone Duo's system column.
/// Subtle circular buttons on a faint material so they read as controls
/// without competing with the board.
struct BoardControls: View {
    @ObservedObject var session: GameSession
    @ObservedObject var camera: BoardCamera
    /// "?" is on — show each button's keyboard-shortcut badge.
    var showShortcuts = false
    /// Opens the rules. Permanent rather than a first-run popup: help you can
    /// only find once isn't help, and a new player shouldn't have to go digging
    /// through Settings to learn the one rule the game turns on.
    var onHelp: (() -> Void)?
    /// In a system column the stack hangs from the clock, so Fit — the one
    /// button that comes and goes — goes last, where it moves no other.
    var fitLast = false

    var body: some View {
        VStack(spacing: 10) {
            if !fitLast { fit }
            // Cancel stands in for Undo while a dot is pending: the header must
            // not change then, or a wrap would shrink and re-fit the board.
            if session.tentative != nil {
                button(
                    systemName: "xmark", label: Text("Cancel", bundle: .module), shortcut: "esc"
                ) {
                    session.cancel()
                }
            } else {
                button(
                    systemName: "arrow.uturn.backward", label: Text("Undo", bundle: .module),
                    shortcut: "⌘Z", enabled: session.undoAllowed
                ) {
                    session.undo()
                }
                .disabled(!session.undoAllowed)
            }
            if let onHelp {
                button(
                    systemName: "questionmark", label: Text("How to play", bundle: .module),
                    shortcut: "⌘?", action: onHelp)
            }
            if fitLast { fit }
        }
    }

    @ViewBuilder private var fit: some View {
        if !camera.isIdentity {
            button(systemName: "viewfinder", label: Text("Fit", bundle: .module), shortcut: "⌘0") {
                camera.reset()
            }
        }
    }

    private func button(
        systemName: String, label: Text, shortcut: String, enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.title3)
                .frame(width: 44, height: 44)
                .background(.thinMaterial, in: Circle())
                .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .overlay(alignment: .topLeading) {
            if showShortcuts { ShortcutBadge(shortcut) }
        }
    }
}

extension View {
    /// Pins a shortcut badge to a control in the top bar. Anchored bottom-trailing
    /// rather than the floating controls' top-leading: these buttons sit against
    /// the top edge, where a badge above them is clipped by the window.
    func shortcutBadge(_ text: String, showing: Bool) -> some View {
        overlay(alignment: .bottomTrailing) {
            if showing {
                ShortcutBadge(text).offset(x: 6, y: 8)
            }
        }
    }
}

/// A small key-combo badge pinned to a control while the cheatsheet is on.
struct ShortcutBadge: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(verbatim: text)
            .font(.caption2.monospaced().weight(.semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(.tint, in: Capsule())
            .foregroundStyle(.white)
            .fixedSize()
    }
}
