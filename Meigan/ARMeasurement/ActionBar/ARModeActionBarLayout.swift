//
//  ARModeActionBarLayout.swift
//  Meigan
//
//  Custom layout for the shared action bar. Hidden slots stay mounted (zero footprint, centered,
//  not hit-testable) so showing or hiding a button slides its neighbours instead of remounting.
//

import SwiftUI

struct ARModeActionSlotVisibleKey: LayoutValueKey {
    static let defaultValue = true
}

struct ARModeActionSlotFlexibleKey: LayoutValueKey {
    static let defaultValue = false
}

/// Marks the slot that must sit at the exact centre of a row; siblings spread evenly on each side.
struct ARModeActionSlotCenteredKey: LayoutValueKey {
    static let defaultValue = false
}

struct ARModeActionBarLayout: Layout {
    enum Axis {
        /// Bottom row: equal gaps before, between and after the visible buttons (centers a lone button).
        case row
        /// Side column: visible buttons stacked and centered vertically.
        case column
    }

    var axis: Axis
    var rowHeight: CGFloat = ARModeActionBarMetrics.placeFrame
    var columnSpacing: CGFloat = ARModeActionBarMetrics.sideColumnSpacing

    private func visibleIndices(_ subviews: Subviews) -> [Int] {
        subviews.indices.filter { subviews[$0][ARModeActionSlotVisibleKey.self] }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let visible = visibleIndices(subviews)
        let sizes = visible.map { subviews[$0].sizeThatFits(.unspecified) }
        switch axis {
        case .row:
            let ideal = sizes.reduce(0) { $0 + $1.width }
            return CGSize(width: proposal.width ?? ideal, height: rowHeight)
        case .column:
            // Width covers hidden slots too, so the column's axis never moves between modes.
            let width = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
            let contentHeight = sizes.reduce(0) { $0 + $1.height }
                + columnSpacing * CGFloat(max(0, sizes.count - 1))
            return CGSize(width: width, height: proposal.height ?? contentHeight)
        }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let visible = visibleIndices(subviews)
        for index in subviews.indices where !visible.contains(index) {
            subviews[index].place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified)
        }
        switch axis {
        case .row: placeRow(in: bounds, subviews: subviews, visible: visible)
        case .column: placeColumn(in: bounds, subviews: subviews, visible: visible)
        }
    }

    private func placeRow(in bounds: CGRect, subviews: Subviews, visible: [Int]) {
        guard !visible.isEmpty else { return }
        // A centred plus (Ruler, Flatten, Design) stays pinned even when Start Scan is visible.
        if let anchor = visible.first(where: { subviews[$0][ARModeActionSlotCenteredKey.self] }) {
            placeCenteredRow(in: bounds, subviews: subviews, visible: visible, anchor: anchor)
            return
        }
        let flexible = visible.filter { subviews[$0][ARModeActionSlotFlexibleKey.self] }
        let fixed = visible.filter { !flexible.contains($0) }
        let fixedWidth = fixed.reduce(CGFloat(0)) { $0 + subviews[$1].sizeThatFits(.unspecified).width }
        let flexIdeal = flexible.map { subviews[$0].sizeThatFits(.unspecified).width }
        let gapCount = CGFloat(visible.count + 1)
        let share = max(0, (bounds.width - fixedWidth) / (gapCount + CGFloat(flexible.count)))
        let flexWidths = flexIdeal.map { max($0, share) }
        let gap = max(0, (bounds.width - fixedWidth - flexWidths.reduce(0, +)) / gapCount)

        var x = bounds.minX + gap
        for index in visible {
            let width: CGFloat
            if let slot = flexible.firstIndex(of: index) {
                width = flexWidths[slot]
            } else {
                width = subviews[index].sizeThatFits(.unspecified).width
            }
            subviews[index].place(
                at: CGPoint(x: x, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: width, height: nil)
            )
            x += width + gap
        }
    }

    /// Anchor at the row's midpoint; slots before it share the space to its left evenly, slots
    /// after it share the space to its right, so a lone Camera or Delete never crowds the centre.
    private func placeCenteredRow(in bounds: CGRect, subviews: Subviews, visible: [Int], anchor: Int) {
        let anchorWidth = subviews[anchor].sizeThatFits(.unspecified).width
        let anchorLeading = bounds.midX - anchorWidth / 2
        subviews[anchor].place(
            at: CGPoint(x: anchorLeading, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: anchorWidth, height: nil)
        )
        guard let split = visible.firstIndex(of: anchor) else { return }
        placeEvenly(Array(visible[..<split]), from: bounds.minX, to: anchorLeading, y: bounds.midY, subviews: subviews)
        placeEvenly(
            Array(visible[(split + 1)...]),
            from: anchorLeading + anchorWidth,
            to: bounds.maxX,
            y: bounds.midY,
            subviews: subviews
        )
    }

    private func placeEvenly(_ indices: [Int], from start: CGFloat, to end: CGFloat, y: CGFloat, subviews: Subviews) {
        guard !indices.isEmpty else { return }
        let flexible = indices.filter { subviews[$0][ARModeActionSlotFlexibleKey.self] }
        let fixed = indices.filter { !flexible.contains($0) }
        let fixedWidth = fixed.reduce(CGFloat(0)) { $0 + subviews[$1].sizeThatFits(.unspecified).width }
        let flexIdeal = flexible.map { subviews[$0].sizeThatFits(.unspecified).width }
        let gapCount = CGFloat(indices.count + 1)
        let share = max(0, (end - start - fixedWidth) / (gapCount + CGFloat(flexible.count)))
        let flexWidths = flexIdeal.map { max($0, share) }
        let gap = max(0, (end - start - fixedWidth - flexWidths.reduce(0, +)) / gapCount)
        var x = start + gap
        for index in indices {
            let width: CGFloat
            if let slot = flexible.firstIndex(of: index) {
                width = flexWidths[slot]
            } else {
                width = subviews[index].sizeThatFits(.unspecified).width
            }
            subviews[index].place(
                at: CGPoint(x: x, y: y),
                anchor: .leading,
                proposal: ProposedViewSize(width: width, height: nil)
            )
            x += width + gap
        }
    }

    private func placeColumn(in bounds: CGRect, subviews: Subviews, visible: [Int]) {
        guard !visible.isEmpty else { return }
        let sizes = visible.map { subviews[$0].sizeThatFits(.unspecified) }
        let total = sizes.reduce(0) { $0 + $1.height } + columnSpacing * CGFloat(visible.count - 1)
        var y = bounds.midY - total / 2
        for (index, size) in zip(visible, sizes) {
            subviews[index].place(
                at: CGPoint(x: bounds.midX, y: y),
                anchor: .top,
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            y += size.height + columnSpacing
        }
    }
}
