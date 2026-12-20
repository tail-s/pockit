import PockitCore
import SwiftUI

/// Vector-crafted, plush-shaded Pocket Buddy character supporting the full interactive motion suite:
/// - Drag hover: wide eyes + open mouth + cursor gaze tracking
/// - Drop bounce: paper slides in + squishy spring rebound
/// - Fullness swell: pouch grows plumper & displays content-aware paper/photo/link/zip cards
/// - Idle blink: natural random blinks while visible & empty (zero timers when hidden)
/// - Drag-out & export happy: papers lift eagerly, then cheerful half-moon smiling eyes (^ ^)
/// - Squishy tap easter egg: playful jelly squish + happy blink when tapped while empty
/// - Near-full (80+ items): subtle sweat drop bobbing on the temple
/// - Undo inhale: vertical stretch inhaling restored papers back into the pocket
struct PocketBuddyView: View {
    let itemCount: Int
    let paperStyles: [BuddyPaperStyle]
    let reaction: BuddyReaction
    let reactionSequence: Int
    let isDropTargeted: Bool
    let hoverNormalizedPoint: CGPoint?
    let isVisible: Bool
    let motionEnabled: Bool
    let idleBlinkEnabled: Bool
    var size: CGFloat = 92
    var allowInteractiveTap: Bool = false
    var onTap: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    @State private var isBlinking = false
    @State private var isHappySmiling = false
    @State private var isHoveringBuddy = false
    @State private var bounceScaleX: CGFloat = 1.0
    @State private var bounceScaleY: CGFloat = 1.0
    @State private var paperOffsetY: CGFloat = 0
    @State private var shakeOffsetX: CGFloat = 0
    @State private var bodyTiltDegrees: Double = 0
    @State private var sweatBob = false

    private var animationsAllowed: Bool {
        motionEnabled && !systemReduceMotion
    }

    private var fullness: BuddyFullnessTier {
        BuddyFullnessTier(itemCount: itemCount)
    }

    private var isNearCapacity: Bool {
        itemCount >= 80
    }

    private var mouthOpenFactor: CGFloat {
        if isDropTargeted { return 1.12 }
        if reaction == .draggingOut { return 1.06 }
        return 1.0
    }

    private var effectiveEyeScaleX: CGFloat {
        if isBlinking { return 1.08 }
        if isDropTargeted { return 1.14 }
        return 1.0
    }

    private var effectiveEyeScaleY: CGFloat {
        if isBlinking { return 0.08 }
        if isDropTargeted { return 1.24 }
        if reaction == .error { return 0.72 }
        return 1.0
    }

    private var eyeGazeOffset: CGSize {
        guard animationsAllowed, isDropTargeted, let pt = hoverNormalizedPoint else {
            return .zero
        }
        let maxShift = size * 0.038
        let dx = (min(max(pt.x, 0), 1) - 0.5) * 2.0 * maxShift
        let dy = (min(max(pt.y, 0), 1) - 0.5) * 2.0 * maxShift
        return CGSize(width: dx, height: dy)
    }

    private var blinkTaskID: String {
        "\(isVisible)-\(itemCount == 0)-\(idleBlinkEnabled)-\(animationsAllowed)"
    }

    private var sweatTaskID: String {
        "\(isVisible)-\(isNearCapacity)-\(animationsAllowed)"
    }

    var body: some View {
        let swellX = CGFloat(fullness.swellScaleX)
        let swellY = CGFloat(fullness.swellScaleY)
        let hoverBoost: CGFloat = (allowInteractiveTap && isHoveringBuddy && animationsAllowed) ? 1.035 : 1.0

        ZStack {
            // 1. Back rim & dark inner cavity of the pocket
            backPocketOpening
                .scaleEffect(x: swellX * mouthOpenFactor * bounceScaleX, y: bounceScaleY, anchor: .bottom)

            // 2. Content-aware layered cards (document / polaroid image / web link / archive)
            if fullness.visiblePaperCount > 0 {
                paperStack
                    .offset(y: paperOffsetY + (reaction == .draggingOut ? -size * 0.075 : 0))
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            // 3. Plush 3D-shaded mint front pouch body (swells with item count)
            frontPouchBody
                .scaleEffect(x: swellX * bounceScaleX, y: swellY * bounceScaleY, anchor: .bottom)

            // 4. Expressive eyes (oval or happy half-moon smile ^ ^)
            eyesLayer
                .offset(x: eyeGazeOffset.width, y: eyeGazeOffset.height + (reaction == .error ? size * 0.025 : 0))
                .scaleEffect(x: bounceScaleX, y: bounceScaleY, anchor: .bottom)

            // 5. Cute animated sweat drop when near 100-item capacity (80+)
            if isNearCapacity {
                sweatDropView
                    .offset(
                        x: size * 0.34,
                        y: -size * 0.02 + (sweatBob ? size * 0.04 : 0)
                    )
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(hoverBoost)
        .rotationEffect(.degrees(bodyTiltDegrees))
        .offset(x: shakeOffsetX)
        .contentShape(Rectangle())
        .onHover { hovering in
            if allowInteractiveTap {
                withAnimation(animationsAllowed ? .spring(response: 0.24, dampingFraction: 0.65) : nil) {
                    isHoveringBuddy = hovering
                }
            }
        }
        .onTapGesture {
            guard allowInteractiveTap else { return }
            onTap?()
        }
        .animation(
            animationsAllowed ? .spring(response: 0.36, dampingFraction: 0.66) : nil,
            value: fullness
        )
        .animation(
            animationsAllowed ? .spring(response: 0.22, dampingFraction: 0.72) : nil,
            value: isDropTargeted
        )
        .animation(
            animationsAllowed ? .spring(response: 0.26, dampingFraction: 0.70) : nil,
            value: reaction == .draggingOut
        )
        .onChange(of: reactionSequence) { _, _ in
            handleReactionChange()
        }
        .task(id: blinkTaskID) {
            await runIdleBlinkLoop()
        }
        .task(id: sweatTaskID) {
            await runSweatDropLoop()
        }
        .accessibilityHidden(true)
    }

    // MARK: - Layers

    private var backPocketOpening: some View {
        let w = size * 0.70
        let h = size * 0.21 * mouthOpenFactor
        return ZStack {
            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.65, green: 0.98, blue: 0.81),
                            Color(red: 0.38, green: 0.84, blue: 0.61)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: w + size * 0.03, height: h + size * 0.025)

            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.14, green: 0.42, blue: 0.30),
                            Color(red: 0.27, green: 0.64, blue: 0.46)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: w - size * 0.04, height: h - size * 0.025)
        }
        .offset(y: -size * 0.055)
    }

    private var paperStack: some View {
        let count = fullness.visiblePaperCount
        let resolvedStyles: [BuddyPaperStyle] = (0..<count).map { idx in
            if idx < paperStyles.count {
                return paperStyles[idx]
            }
            return .document
        }

        return ZStack {
            if count >= 3 {
                BuddyCardView(size: size * 0.44, style: resolvedStyles[0], depth: 2)
                    .rotationEffect(.degrees(-8.5))
                    .offset(x: -size * 0.065, y: -size * 0.175)
            }
            if count >= 2 {
                let style = count >= 3 ? resolvedStyles[1] : resolvedStyles[0]
                BuddyCardView(size: size * 0.46, style: style, depth: 1)
                    .rotationEffect(.degrees(6.8))
                    .offset(x: size * 0.055, y: -size * 0.165)
            }
            BuddyCardView(size: size * 0.50, style: resolvedStyles.last ?? .document, depth: 0)
                .rotationEffect(.degrees(-1.2))
                .offset(y: -size * 0.145)
        }
    }

    private var frontPouchBody: some View {
        let bellyFactor = CGFloat(fullness.rawValue) * 0.032 + (isNearCapacity ? 0.025 : 0.0)
        return ZStack {
            PouchSilhouetteShape(bellyRoundness: bellyFactor, mouthOpen: isDropTargeted ? 0.03 : 0.0)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.67, green: 0.98, blue: 0.82),
                            Color(red: 0.46, green: 0.92, blue: 0.70),
                            Color(red: 0.30, green: 0.79, blue: 0.56)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: Color.black.opacity(0.20), radius: size * 0.065, y: size * 0.035)

            PouchSilhouetteShape(bellyRoundness: bellyFactor, mouthOpen: isDropTargeted ? 0.03 : 0.0)
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.87, green: 1.0, blue: 0.93).opacity(0.45),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.5, y: 0.52),
                        startRadius: 0,
                        endRadius: size * 0.38
                    )
                )

            PouchFrontLipShape(mouthOpen: isDropTargeted ? 0.03 : 0.0)
                .stroke(
                    Color(red: 0.85, green: 1.0, blue: 0.92).opacity(0.85),
                    style: StrokeStyle(lineWidth: max(1.2, size * 0.018), lineCap: .round)
                )
        }
        .frame(width: size * 0.86, height: size * 0.64)
        .offset(y: size * 0.145)
    }

    private var eyesLayer: some View {
        let eyeW = max(2.6, size * 0.072)
        let eyeH = max(3.6, size * 0.105)
        let spacing = size * 0.155
        let eyeColor = Color(red: 0.085, green: 0.165, blue: 0.225)

        return HStack(spacing: spacing) {
            if isHappySmiling {
                HappyEyeArc()
                    .stroke(eyeColor, style: StrokeStyle(lineWidth: max(1.8, size * 0.032), lineCap: .round))
                    .frame(width: eyeW * 1.45, height: eyeH * 0.72)
                HappyEyeArc()
                    .stroke(eyeColor, style: StrokeStyle(lineWidth: max(1.8, size * 0.032), lineCap: .round))
                    .frame(width: eyeW * 1.45, height: eyeH * 0.72)
            } else {
                singleEye(width: eyeW, height: eyeH, color: eyeColor)
                singleEye(width: eyeW, height: eyeH, color: eyeColor)
            }
        }
        .offset(y: size * 0.16)
    }

    private func singleEye(width: CGFloat, height: CGFloat, color: Color) -> some View {
        ZStack(alignment: .topTrailing) {
            Capsule()
                .fill(color)
                .frame(width: width, height: height)

            if isDropTargeted && !isBlinking && size >= 44 {
                Circle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: max(1.8, width * 0.34), height: max(1.8, width * 0.34))
                    .offset(x: -width * 0.16, y: height * 0.18)
            }
        }
        .scaleEffect(x: effectiveEyeScaleX, y: effectiveEyeScaleY)
    }

    private var sweatDropView: some View {
        let dropSize = max(7, size * 0.125)
        return ZStack(alignment: .topLeading) {
            SweatDropShape()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.65, green: 0.90, blue: 1.0),
                            Color(red: 0.28, green: 0.70, blue: 0.98)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: Color.black.opacity(0.15), radius: 2, y: 1)

            Circle()
                .fill(Color.white.opacity(0.85))
                .frame(width: dropSize * 0.24, height: dropSize * 0.24)
                .offset(x: dropSize * 0.28, y: dropSize * 0.48)
        }
        .frame(width: dropSize * 0.75, height: dropSize)
    }

    // MARK: - Motion Choreography

    private func handleReactionChange() {
        guard animationsAllowed else {
            bounceScaleX = 1.0
            bounceScaleY = 1.0
            paperOffsetY = 0
            shakeOffsetX = 0
            bodyTiltDegrees = 0
            isHappySmiling = (reaction == .exportHappy)
            return
        }

        switch reaction {
        case .dropBounce:
            paperOffsetY = -size * 0.14
            withAnimation(.easeOut(duration: 0.085)) {
                bounceScaleX = isNearCapacity ? 1.13 : 1.10
                bounceScaleY = 0.89
                paperOffsetY = size * 0.04
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 85_000_000)
                withAnimation(.spring(response: 0.34, dampingFraction: 0.50)) {
                    bounceScaleX = 1.0
                    bounceScaleY = 1.0
                    paperOffsetY = 0
                }
                if isNearCapacity {
                    await performStrainedShimmy()
                }
            }

        case .draggingOut:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.68)) {
                bodyTiltDegrees = 3.5
                bounceScaleX = 0.97
                bounceScaleY = 1.04
            }

        case .exportHappy:
            isHappySmiling = true
            withAnimation(.spring(response: 0.24, dampingFraction: 0.48)) {
                bodyTiltDegrees = 0
                bounceScaleX = 1.07
                bounceScaleY = 0.94
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 110_000_000)
                withAnimation(.spring(response: 0.32, dampingFraction: 0.52)) {
                    bounceScaleX = 0.97
                    bounceScaleY = 1.06
                }
                try? await Task.sleep(nanoseconds: 140_000_000)
                withAnimation(.spring(response: 0.30, dampingFraction: 0.70)) {
                    bounceScaleX = 1.0
                    bounceScaleY = 1.0
                }
                try? await Task.sleep(nanoseconds: 480_000_000)
                withAnimation(.easeOut(duration: 0.15)) {
                    isHappySmiling = false
                }
            }

        case .undoInhale:
            paperOffsetY = -size * 0.22
            withAnimation(.easeOut(duration: 0.11)) {
                bounceScaleX = 0.92
                bounceScaleY = 1.10
                paperOffsetY = size * 0.03
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 110_000_000)
                withAnimation(.spring(response: 0.34, dampingFraction: 0.54)) {
                    bounceScaleX = 1.0
                    bounceScaleY = 1.0
                    paperOffsetY = 0
                }
            }

        case .squishyTap:
            withAnimation(.easeOut(duration: 0.08)) {
                bounceScaleX = 1.14
                bounceScaleY = 0.84
            }
            Task { @MainActor in
                await performSingleBlink()
                withAnimation(.spring(response: 0.36, dampingFraction: 0.44)) {
                    bounceScaleX = 1.0
                    bounceScaleY = 1.0
                }
            }

        case .duplicateBlink:
            Task { @MainActor in
                await performSingleBlink()
                await performStrainedShimmy()
            }

        case .cleared:
            withAnimation(.spring(response: 0.28, dampingFraction: 0.62)) {
                bodyTiltDegrees = 0
                bounceScaleX = 0.95
                bounceScaleY = 1.05
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 90_000_000)
                withAnimation(.spring(response: 0.30, dampingFraction: 0.72)) {
                    bounceScaleX = 1.0
                    bounceScaleY = 1.0
                }
            }

        case .idle, .dragHover, .error:
            withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                bodyTiltDegrees = 0
                bounceScaleX = 1.0
                bounceScaleY = 1.0
            }
        }
    }

    @MainActor
    private func performStrainedShimmy() async {
        withAnimation(.easeInOut(duration: 0.055)) { shakeOffsetX = -size * 0.045 }
        try? await Task.sleep(nanoseconds: 55_000_000)
        withAnimation(.easeInOut(duration: 0.055)) { shakeOffsetX = size * 0.045 }
        try? await Task.sleep(nanoseconds: 55_000_000)
        withAnimation(.spring(response: 0.20, dampingFraction: 0.65)) { shakeOffsetX = 0 }
    }

    private func runIdleBlinkLoop() async {
        guard isVisible, itemCount == 0, idleBlinkEnabled, animationsAllowed else {
            isBlinking = false
            return
        }

        while !Task.isCancelled {
            let interval = Double.random(in: 4.2...7.2)
            try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            guard !Task.isCancelled else { break }
            guard !isDropTargeted && !isHappySmiling else { continue }

            await performSingleBlink()

            if Double.random(in: 0...1) < 0.25 && !Task.isCancelled && !isDropTargeted {
                try? await Task.sleep(nanoseconds: 110_000_000)
                guard !Task.isCancelled else { break }
                await performSingleBlink()
            }
        }
    }

    private func runSweatDropLoop() async {
        guard isVisible, isNearCapacity, animationsAllowed else {
            sweatBob = false
            return
        }
        while !Task.isCancelled {
            withAnimation(.easeInOut(duration: 0.9)) {
                sweatBob.toggle()
            }
            try? await Task.sleep(nanoseconds: 900_000_000)
        }
    }

    @MainActor
    private func performSingleBlink() async {
        withAnimation(.easeIn(duration: 0.07)) {
            isBlinking = true
        }
        try? await Task.sleep(nanoseconds: 85_000_000)
        guard !Task.isCancelled else {
            isBlinking = false
            return
        }
        withAnimation(.easeOut(duration: 0.11)) {
            isBlinking = false
        }
    }
}

// MARK: - Content-Aware Card Views (Document, Polaroid Image, Link, ZIP Archive)

private struct BuddyCardView: View {
    let size: CGFloat
    let style: BuddyPaperStyle
    let depth: Int

    private var baseTint: Color {
        let dim = Double(depth) * 0.025
        switch style {
        case .document:
            return Color(red: 1.0 - dim, green: 0.995 - dim, blue: 0.98 - dim)
        case .image:
            return Color(red: 0.94 - dim, green: 0.985 - dim, blue: 1.0 - dim)
        case .link:
            return Color(red: 0.95 - dim, green: 0.955 - dim, blue: 1.0 - dim)
        case .archive:
            return Color(red: 1.0 - dim, green: 0.975 - dim, blue: 0.91 - dim)
        }
    }

    var body: some View {
        let width = size
        let height = size * 0.88
        let fold = width * 0.27
        let corner = width * 0.11

        ZStack(alignment: .topTrailing) {
            PaperBodyShape(foldSize: style == .document ? fold : 0, cornerRadius: corner)
                .fill(baseTint)
                .shadow(color: Color.black.opacity(0.14), radius: size * 0.06, y: size * 0.02)

            switch style {
            case .document:
                PaperFoldFlapShape(foldSize: fold)
                    .fill(Color.black.opacity(0.065))

            case .image:
                // Mini polaroid frame with sky + soft mountain + sun accent
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: corner * 0.6, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.58, green: 0.85, blue: 0.98), Color(red: 0.78, green: 0.94, blue: 0.99)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    Circle()
                        .fill(Color(red: 1.0, green: 0.86, blue: 0.42))
                        .frame(width: width * 0.16, height: width * 0.16)
                        .offset(x: width * 0.16, y: -height * 0.30)
                    MiniMountainShape()
                        .fill(Color(red: 0.35, green: 0.74, blue: 0.59))
                        .frame(height: height * 0.28)
                }
                .clipShape(RoundedRectangle(cornerRadius: corner * 0.6, style: .continuous))
                .padding(.top, width * 0.10)
                .padding(.horizontal, width * 0.10)
                .padding(.bottom, height * 0.26)

            case .link:
                VStack(alignment: .leading, spacing: max(2, width * 0.07)) {
                    Capsule()
                        .fill(Color(red: 0.38, green: 0.48, blue: 0.96))
                        .frame(width: width * 0.56, height: max(2.2, width * 0.085))
                    Capsule()
                        .fill(Color(red: 0.38, green: 0.48, blue: 0.96).opacity(0.35))
                        .frame(width: width * 0.38, height: max(1.8, width * 0.065))
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, width * 0.16)
                .padding(.horizontal, width * 0.14)

            case .archive:
                // Warm archive ribbon with subtle zipper dots
                VStack(spacing: max(1.5, width * 0.055)) {
                    ForEach(0..<3, id: \.self) { idx in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color(red: 0.86, green: 0.60, blue: 0.18))
                            .frame(width: width * 0.14, height: max(1.6, width * 0.055))
                            .offset(x: idx.isMultiple(of: 2) ? -width * 0.04 : width * 0.04)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, width * 0.12)
            }
        }
        .frame(width: width, height: height)
    }
}

// MARK: - Custom Parametric Shapes

private struct HappyEyeArc: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.35)
        )
        return p
    }
}

private struct SweatDropShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.height * 0.65),
            control1: CGPoint(x: rect.midX + rect.width * 0.18, y: rect.height * 0.28),
            control2: CGPoint(x: rect.maxX, y: rect.height * 0.45)
        )
        p.addArc(
            center: CGPoint(x: rect.midX, y: rect.height * 0.65),
            radius: rect.width * 0.5,
            startAngle: .degrees(0),
            endAngle: .degrees(180),
            clockwise: false
        )
        p.addCurve(
            to: CGPoint(x: rect.midX, y: rect.minY),
            control1: CGPoint(x: rect.minX, y: rect.height * 0.45),
            control2: CGPoint(x: rect.midX - rect.width * 0.18, y: rect.height * 0.28)
        )
        p.closeSubpath()
        return p
    }
}

private struct MiniMountainShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.width * 0.35, y: rect.height * 0.15))
        p.addLine(to: CGPoint(x: rect.width * 0.62, y: rect.height * 0.62))
        p.addLine(to: CGPoint(x: rect.width * 0.80, y: rect.height * 0.32))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

private struct PouchSilhouetteShape: Shape {
    var bellyRoundness: CGFloat
    var mouthOpen: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(bellyRoundness, mouthOpen) }
        set {
            bellyRoundness = newValue.first
            mouthOpen = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let topY = h * 0.14
        let dipY = h * (0.28 + mouthOpen)
        let leftRimX = w * 0.11
        let rightRimX = w * 0.89
        let cheekExtend = w * bellyRoundness

        var p = Path()
        p.move(to: CGPoint(x: leftRimX, y: topY))
        p.addCurve(
            to: CGPoint(x: rightRimX, y: topY),
            control1: CGPoint(x: w * 0.34, y: dipY),
            control2: CGPoint(x: w * 0.66, y: dipY)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.96 + cheekExtend, y: h * 0.66),
            control1: CGPoint(x: rightRimX + w * 0.07 + cheekExtend, y: h * 0.32),
            control2: CGPoint(x: w * 0.99 + cheekExtend, y: h * 0.48)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.50, y: h * 0.98),
            control1: CGPoint(x: w * 0.93 + cheekExtend * 0.5, y: h * 0.92),
            control2: CGPoint(x: w * 0.74, y: h * 0.98)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.04 - cheekExtend, y: h * 0.66),
            control1: CGPoint(x: w * 0.26, y: h * 0.98),
            control2: CGPoint(x: w * 0.07 - cheekExtend * 0.5, y: h * 0.92)
        )
        p.addCurve(
            to: CGPoint(x: leftRimX, y: topY),
            control1: CGPoint(x: w * 0.01 - cheekExtend, y: h * 0.48),
            control2: CGPoint(x: leftRimX - w * 0.07 - cheekExtend, y: h * 0.32)
        )
        p.closeSubpath()
        return p
    }
}

private struct PouchFrontLipShape: Shape {
    var mouthOpen: CGFloat

    var animatableData: CGFloat {
        get { mouthOpen }
        set { mouthOpen = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let topY = h * 0.145
        let dipY = h * (0.285 + mouthOpen)
        var p = Path()
        p.move(to: CGPoint(x: w * 0.125, y: topY))
        p.addCurve(
            to: CGPoint(x: w * 0.875, y: topY),
            control1: CGPoint(x: w * 0.34, y: dipY),
            control2: CGPoint(x: w * 0.66, y: dipY)
        )
        return p
    }
}

private struct PaperBodyShape: Shape {
    let foldSize: CGFloat
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        if foldSize <= 0 {
            p.addRoundedRect(in: rect, cornerSize: CGSize(width: cornerRadius, height: cornerRadius))
            return p
        }
        p.move(to: CGPoint(x: 0, y: rect.height))
        p.addLine(to: CGPoint(x: 0, y: cornerRadius))
        p.addQuadCurve(to: CGPoint(x: cornerRadius, y: 0), control: .zero)
        p.addLine(to: CGPoint(x: rect.width - foldSize, y: 0))
        p.addLine(to: CGPoint(x: rect.width, y: foldSize))
        p.addLine(to: CGPoint(x: rect.width, y: rect.height))
        p.closeSubpath()
        return p
    }
}

private struct PaperFoldFlapShape: Shape {
    let foldSize: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = foldSize * 0.25
        var p = Path()
        p.move(to: CGPoint(x: rect.width - foldSize, y: 0))
        p.addLine(to: CGPoint(x: rect.width - foldSize, y: foldSize - r))
        p.addQuadCurve(
            to: CGPoint(x: rect.width - foldSize + r, y: foldSize),
            control: CGPoint(x: rect.width - foldSize, y: foldSize)
        )
        p.addLine(to: CGPoint(x: rect.width, y: foldSize))
        p.closeSubpath()
        return p
    }
}
