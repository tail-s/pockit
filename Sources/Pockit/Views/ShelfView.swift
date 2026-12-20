import AppKit
import PockitCore
import SwiftUI

struct ShelfViewActions {
    let onHide: () -> Void
    let onPasteClipboard: () -> Void
    let onCopyItems: ([ShelfItem]) -> Void
    let onCopyStagedItem: (ShelfItem) -> Void
    let onRevealInFinder: (ShelfItem) -> Void
    let onQuickLook: (ShelfItem) -> Void
    let onBeginExternalDrag: ([ShelfItem], NSEvent, NSView) -> Void
    let onShareItems: ([ShelfItem], NSView) -> Void
    let onCompressToZip: ([ShelfItem]) -> Void
    let onOpenSettings: () -> Void
}

struct ShelfView: View {
    @Bindable var store: ShelfStore
    let isPanelVisible: Bool
    let actions: ShelfViewActions

    @State private var hoveredRowID: UUID?

    private var strings: PockitStrings { store.strings }
    private var mintAccent: Color { Color(red: 0.39, green: 0.90, blue: 0.68) }
    private var deepMintText: Color { Color(red: 0.06, green: 0.24, blue: 0.17) }

    var body: some View {
        ZStack {
            VisualEffectBackdrop(material: .hudWindow, blendingMode: .behindWindow)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

            VStack(spacing: 0) {
                headerBar
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 10)

                Divider()
                    .opacity(0.35)

                if store.isEmpty {
                    emptyStateView
                } else {
                    filterTabBar
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                        .padding(.bottom, 4)

                    if store.filteredItems.isEmpty {
                        filteredEmptyStateView
                    } else {
                        itemListView
                    }
                }

                if let toast = store.toast {
                    toastBanner(toast)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                Divider()
                    .opacity(0.35)

                footerBar
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
            }

            // Full-surface drop target highlight overlay
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    store.isDropTargeted ? mintAccent : Color.primary.opacity(0.11),
                    lineWidth: store.isDropTargeted ? 2.5 : 0.75
                )
                .allowsHitTesting(false)

            if store.isDropTargeted && !store.isEmpty {
                VStack {
                    Spacer()
                    Label(strings.dropHerePrompt, systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(deepMintText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(mintAccent.opacity(0.95), in: Capsule())
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                        .padding(.bottom, 64)
                }
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .animation(.spring(response: 0.28, dampingFraction: 0.78), value: store.toast?.id)
        .animation(.easeOut(duration: 0.16), value: store.isDropTargeted)
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 10) {
            PocketBuddyView(
                itemCount: store.items.count,
                paperStyles: store.buddyPaperStyles,
                reaction: store.buddyReaction,
                reactionSequence: store.reactionSequence,
                isDropTargeted: store.isDropTargeted,
                hoverNormalizedPoint: store.hoverNormalizedPoint,
                isVisible: isPanelVisible && !store.isEmpty,
                motionEnabled: store.preferences.buddyMotionEnabled,
                idleBlinkEnabled: false,
                size: 32
            )

            HStack(spacing: 6) {
                Text(strings.appName)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)

                if !store.isEmpty {
                    Text("\(store.items.count)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(deepMintText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(mintAccent.opacity(0.9), in: Capsule())
                }
            }

            Spacer()

            Button {
                actions.onPasteClipboard()
            } label: {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("\(strings.pasteFromClipboard) (⌘V)")
            .accessibilityLabel(strings.pasteFromClipboard)

            Button {
                actions.onOpenSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(strings.settings)
            .accessibilityLabel(strings.settings)

            Button {
                actions.onHide()
            } label: {
                Image(systemName: store.preferences.drawerEdge == .right ? "chevron.right" : "chevron.left")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 26, height: 26)
                    .background(Color.primary.opacity(0.07), in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("\(strings.hideDrawer) (Esc)")
            .accessibilityLabel(strings.hideDrawer)
        }
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 8)

            PocketBuddyView(
                itemCount: 0,
                paperStyles: [],
                reaction: store.buddyReaction,
                reactionSequence: store.reactionSequence,
                isDropTargeted: store.isDropTargeted,
                hoverNormalizedPoint: store.hoverNormalizedPoint,
                isVisible: isPanelVisible,
                motionEnabled: store.preferences.buddyMotionEnabled,
                idleBlinkEnabled: store.preferences.idleBlinkEnabled,
                size: 96,
                allowInteractiveTap: true,
                onTap: {
                    store.triggerReaction(.squishyTap)
                }
            )

            VStack(spacing: 5) {
                Text(store.isDropTargeted ? strings.dropHerePrompt : strings.emptyTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(store.isDropTargeted ? mintAccent : .primary)

                Text(strings.emptySubtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 20)

            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Filter Tab Bar (All / Files / Clipboard)

    private var filterTabBar: some View {
        HStack(spacing: 4) {
            ForEach(ShelfFilter.allCases) { filter in
                let isActive = store.activeFilter == filter
                let count = store.count(for: filter)

                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.80)) {
                        store.setFilter(filter)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(strings.filterLabel(filter))
                            .font(.system(size: 11, weight: isActive ? .semibold : .medium))
                            .lineLimit(1)
                        Text("\(count)")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(isActive ? deepMintText : .secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                isActive ? mintAccent.opacity(0.85) : Color.primary.opacity(0.08),
                                in: Capsule()
                            )
                    }
                    .foregroundStyle(isActive ? .primary : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .padding(.horizontal, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(isActive ? mintAccent.opacity(0.18) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(isActive ? mintAccent.opacity(0.55) : Color.clear, lineWidth: 1)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(strings.filterLabel(filter)), \(count)")
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var filteredEmptyStateView: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: store.activeFilter == .files ? "folder" : "doc.on.clipboard")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.secondary.opacity(0.75))

            Text(
                store.activeFilter == .files
                    ? strings.emptyFilesFilterTitle
                    : strings.emptyClipboardFilterTitle
            )
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(.secondary)

            Button(strings.filterAll) {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.80)) {
                    store.setFilter(.all)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Item List

    private var itemListView: some View {
        let nameCounts = store.duplicateNameCounts
        return ScrollView {
            LazyVStack(spacing: 4) {
                ForEach(store.filteredItems) { item in
                    ShelfItemRow(
                        item: item,
                        showParentFolder: (nameCounts[item.displayName] ?? 0) > 1,
                        isSelected: store.selectedIDs.contains(item.id),
                        isHovered: hoveredRowID == item.id,
                        strings: strings,
                        onSelect: { modifiers in
                            if modifiers.contains(.shift) {
                                store.selectRange(to: item.id)
                            } else if modifiers.contains(.command) {
                                store.toggleSelection(item.id)
                            } else {
                                store.selectOnly(item.id)
                            }
                        },
                        onDoubleClick: {
                            actions.onQuickLook(item)
                        },
                        onRemove: {
                            store.removeItem(id: item.id)
                        },
                        onRevealInFinder: {
                            actions.onRevealInFinder(item)
                        },
                        onQuickLook: {
                            actions.onQuickLook(item)
                        },
                        onCopyItem: {
                            actions.onCopyItems([item])
                        },
                        onCopyStagedItem: {
                            actions.onCopyStagedItem(item)
                        },
                        onRecheck: {
                            store.refreshAvailability(for: item.id)
                        },
                        onBeginDrag: { event, sourceView in
                            let dragItems = store.itemsForRowDrag(itemID: item.id)
                            actions.onBeginExternalDrag(dragItems, event, sourceView)
                        }
                    )
                    .onHover { hovering in
                        hoveredRowID = hovering ? item.id : (hoveredRowID == item.id ? nil : hoveredRowID)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Toast Banner

    private func toastBanner(_ toast: ShelfToast) -> some View {
        HStack(spacing: 8) {
            Image(systemName: iconName(for: toast.kind))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color(for: toast.kind))

            VStack(alignment: .leading, spacing: 1) {
                Text(toast.message)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                if let detail = toast.detail {
                    Text(detail)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 4)

            if toast.canUndo && store.undoRecord != nil {
                Button(strings.undo) {
                    _ = store.performUndo()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func iconName(for kind: ToastKind) -> String {
        switch kind {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    private func color(for kind: ToastKind) -> Color {
        switch kind {
        case .info: return .accentColor
        case .success: return mintAccent
        case .warning: return .orange
        case .error: return .red
        }
    }

    // MARK: - Footer

    private var footerBar: some View {
        Group {
            if store.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: store.preferences.persistShelfAcrossLaunches ? "pin.fill" : "sparkles")
                        .font(.system(size: 11))
                        .foregroundStyle(mintAccent)
                    Text(
                        store.preferences.persistShelfAcrossLaunches
                            ? strings.persistedSessionHint
                            : strings.sessionHint
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            } else {
                let exportItems = store.primaryExportItems
                let isSubset = store.selectedItems.count > 1
                let label = isSubset
                    ? strings.dragSelectedLabel(count: exportItems.count)
                    : strings.dragAllLabel(count: exportItems.count)
                let hasExportable = !exportItems.isEmpty

                HStack(spacing: 6) {
                    DragHandleBridgeView(
                        onClickOnly: {
                            guard hasExportable else { return }
                            store.showToast(ShelfToast(message: strings.dragHandleClickHint, kind: .info), autoHideAfter: 2.2)
                        },
                        onBeginDrag: { event, sourceView in
                            guard hasExportable else { return }
                            actions.onBeginExternalDrag(exportItems, event, sourceView)
                        }
                    ) {
                        HStack(spacing: 7) {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 11, weight: .bold))
                            Text(label)
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(hasExportable ? deepMintText : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 10)
                        .background(
                            LinearGradient(
                                colors: hasExportable
                                    ? [
                                        Color(red: 0.45, green: 0.93, blue: 0.72),
                                        Color(red: 0.34, green: 0.85, blue: 0.63)
                                    ]
                                    : [
                                        Color.primary.opacity(0.08),
                                        Color.primary.opacity(0.06)
                                    ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                    .frame(height: 34)
                    .allowsHitTesting(hasExportable)
                    .accessibilityLabel(label)

                    ShareButtonBridgeView(
                        helpText: strings.shareItems,
                        onTrigger: { anchorView in
                            guard hasExportable else { return }
                            actions.onShareItems(exportItems, anchorView)
                        }
                    )
                    .frame(width: 32, height: 34)
                    .opacity(hasExportable ? 1.0 : 0.4)
                    .allowsHitTesting(hasExportable)

                    Button {
                        actions.onCompressToZip(exportItems)
                    } label: {
                        Image(systemName: "doc.zipper")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 32, height: 34)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .disabled(!hasExportable)
                    .opacity(hasExportable ? 1.0 : 0.4)
                    .help(strings.compressToZip)
                    .accessibilityLabel(strings.compressToZip)

                    Button {
                        store.clearActiveFilter()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 32, height: 34)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .disabled(!hasExportable)
                    .opacity(hasExportable ? 1.0 : 0.4)
                    .help(strings.clearFilteredTooltip(store.activeFilter))
                    .accessibilityLabel(strings.clearFilteredTooltip(store.activeFilter))
                }
            }
        }
    }
}

// MARK: - Shelf Item Row

private struct ShelfItemRow: View {
    let item: ShelfItem
    let showParentFolder: Bool
    let isSelected: Bool
    let isHovered: Bool
    let strings: PockitStrings
    let onSelect: (NSEvent.ModifierFlags) -> Void
    let onDoubleClick: () -> Void
    let onRemove: () -> Void
    let onRevealInFinder: () -> Void
    let onQuickLook: () -> Void
    let onCopyItem: () -> Void
    let onCopyStagedItem: () -> Void
    let onRecheck: () -> Void
    let onBeginDrag: (NSEvent, NSView) -> Void

    @State private var didCopyPulse = false

    private var subtitleText: String {
        if !item.availability.isUsable {
            switch item.availability {
            case .missing: return strings.statusMissing
            case .denied: return strings.statusDenied
            case .offline: return strings.statusOffline
            default: return strings.statusNeedsAttention
            }
        }

        switch item.source {
        case .stagedImage:
            let origin = item.parentDirectoryName == "Clipboard" ? strings.badgeClipboardImage : strings.badgeWebImage
            if let size = item.formattedFileSize {
                return "\(origin) · \(size)"
            }
            return origin
        case .stagedSnippet(let kind, let preview, _):
            let badge = kind == .webURL ? strings.badgeWebLink : strings.badgeTextSnippet
            return "\(badge) · \(preview)"
        case .localFile:
            var parts: [String] = []
            if showParentFolder && !item.parentDirectoryName.isEmpty {
                parts.append(item.parentDirectoryName)
            }
            if item.kind == .folder {
                parts.append(strings.badgeFolder)
            } else if let size = item.formattedFileSize {
                parts.append(size)
            }
            return parts.joined(separator: " · ")
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            // Draggable main portion of the row (excludes the remove button so clicking X never drags)
            RowDragBridgeView(
                onClick: { modifiers, clickCount in
                    onSelect(modifiers)
                    if clickCount >= 2 {
                        onDoubleClick()
                    }
                },
                onBeginDrag: { event, sourceView in
                    onBeginDrag(event, sourceView)
                }
            ) {
                HStack(spacing: 10) {
                    ZStack(alignment: .bottomTrailing) {
                        FileThumbnailView(url: item.url, availability: item.availability.isUsable)

                        if !item.availability.isUsable {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.white, .orange)
                                .offset(x: 3, y: 3)
                        }
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.displayName)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(item.availability.isUsable ? .primary : .secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        if !subtitleText.isEmpty {
                            Text(subtitleText)
                                .font(.system(size: 10.5))
                                .foregroundStyle(item.availability.isUsable ? Color.secondary : Color.orange)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .frame(maxWidth: .infinity, minHeight: 42)

            if !item.availability.isUsable {
                Button {
                    onRecheck()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.orange)
                .help(strings.recheckItem)
            }

            // One-click copy button ONLY for clipboard/web text, links, and images (leave files, folders, and ZIPs clean)
            if item.source.isStagedTemporary && item.kind != .file && item.availability.isUsable {
                Button {
                    onCopyStagedItem()
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.65)) {
                        didCopyPulse = true
                    }
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_200_000_000)
                        withAnimation(.easeOut(duration: 0.18)) {
                            didCopyPulse = false
                        }
                    }
                } label: {
                    Image(systemName: didCopyPulse ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(width: 22, height: 22)
                        .background(
                            didCopyPulse
                                ? Color(red: 0.39, green: 0.90, blue: 0.68).opacity(0.22)
                                : Color.primary.opacity(isHovered ? 0.10 : 0.0),
                            in: Circle()
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(didCopyPulse ? Color(red: 0.20, green: 0.72, blue: 0.50) : Color.secondary)
                .opacity(didCopyPulse || isHovered || isSelected ? 1.0 : 0.45)
                .help(strings.copyTextValue)
                .accessibilityLabel("\(item.displayName), \(strings.copyTextValue)")
            }

            Button {
                onRemove()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 22, height: 22)
                    .background(Color.primary.opacity(isHovered ? 0.10 : 0.0), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(isHovered || isSelected ? 1.0 : 0.35)
            .help(strings.removeFromShelf)
            .accessibilityLabel("\(item.displayName), \(strings.removeFromShelf)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    isSelected
                        ? Color(red: 0.39, green: 0.90, blue: 0.68).opacity(0.20)
                        : (isHovered ? Color.primary.opacity(0.06) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isSelected ? Color(red: 0.39, green: 0.90, blue: 0.68).opacity(0.55) : Color.clear,
                    lineWidth: 1
                )
        )
        .help(item.source == .localFile ? item.url.path(percentEncoded: false) : item.displayName)
        .contextMenu {
            if item.availability.isUsable {
                Button(strings.quickLook) { onQuickLook() }
                Button(strings.copySingleItem) {
                    onCopyItem()
                }
            }
            if item.source.isStagedTemporary && item.availability.isUsable {
                Button(strings.copyTextValue) {
                    onCopyStagedItem()
                }
            }
            if item.source == .localFile && item.availability.isUsable {
                Button(strings.revealInFinder) { onRevealInFinder() }
            }
            if !item.availability.isUsable {
                Button(strings.recheckItem) { onRecheck() }
            }
            Divider()
            Button(strings.removeFromShelf, role: .destructive) { onRemove() }
        }
    }
}

// MARK: - AppKit Anchor Bridge for Native macOS Share Sheet (AirDrop / Mail / Messages)

private struct ShareButtonBridgeView: NSViewRepresentable {
    let helpText: String
    let onTrigger: (NSView) -> Void

    func makeNSView(context: Context) -> ShareAnchorButton {
        let button = ShareAnchorButton()
        button.onTrigger = onTrigger
        button.toolTip = helpText
        button.setAccessibilityLabel(helpText)
        return button
    }

    func updateNSView(_ nsView: ShareAnchorButton, context: Context) {
        nsView.onTrigger = onTrigger
        nsView.toolTip = helpText
        nsView.setAccessibilityLabel(helpText)
    }
}

private final class ShareAnchorButton: NSButton {
    var onTrigger: ((NSView) -> Void)?

    init() {
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        contentTintColor = .secondaryLabelColor
        imagePosition = .imageOnly
        target = self
        action = #selector(handleClick)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor
    }

    @objc private func handleClick() {
        onTrigger?(self)
    }
}
