import PockitCore
import SwiftUI

/// Compact translucent capsule that peeks out playfully from the screen edge
/// with a gentle lean toward the cursor before morph-expanding into the full floating shelf.
struct PeekView: View {
    let store: ShelfStore
    let edge: DrawerEdge

    @State private var appeared = false

    private var leanAngle: Double {
        guard appeared, store.preferences.buddyMotionEnabled else { return 0 }
        return edge == .right ? -7.0 : 7.0
    }

    var body: some View {
        ZStack {
            VisualEffectBackdrop(material: .hudWindow, blendingMode: .behindWindow)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: edge == .right ? 22 : 6,
                        bottomLeadingRadius: edge == .right ? 22 : 6,
                        bottomTrailingRadius: edge == .right ? 6 : 22,
                        topTrailingRadius: edge == .right ? 6 : 22,
                        style: .continuous
                    )
                )
                .overlay(
                    UnevenRoundedRectangle(
                        topLeadingRadius: edge == .right ? 22 : 6,
                        bottomLeadingRadius: edge == .right ? 22 : 6,
                        bottomTrailingRadius: edge == .right ? 6 : 22,
                        topTrailingRadius: edge == .right ? 6 : 22,
                        style: .continuous
                    )
                    .strokeBorder(Color(red: 0.39, green: 0.90, blue: 0.68).opacity(0.85), lineWidth: 1.5)
                )

            VStack(spacing: 4) {
                PocketBuddyView(
                    itemCount: store.items.count,
                    paperStyles: store.buddyPaperStyles,
                    reaction: .dragHover,
                    reactionSequence: store.reactionSequence,
                    isDropTargeted: true,
                    hoverNormalizedPoint: CGPoint(x: edge == .right ? 0.15 : 0.85, y: 0.5),
                    isVisible: true,
                    motionEnabled: store.preferences.buddyMotionEnabled,
                    idleBlinkEnabled: false,
                    size: 46
                )
                .rotationEffect(.degrees(leanAngle))

                if !store.isEmpty {
                    Text("\(store.items.count)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6)
        }
        .frame(width: 62, height: 92)
        .scaleEffect(appeared ? 1.0 : 0.88)
        .shadow(color: Color.black.opacity(0.22), radius: 12, x: edge == .right ? -4 : 4, y: 4)
        .onAppear {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.58)) {
                appeared = true
            }
        }
        .onDisappear {
            appeared = false
        }
    }
}

struct VisualEffectBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
