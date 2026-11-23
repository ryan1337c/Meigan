import SwiftUI

/// Identify's on-screen layer: the tracked boxes plus, in debug builds, a toggle that also
/// draws the detector's raw boxes so filter behaviour can be compared against YOLO on device.
struct IdentifyOverlay: View {
    let detections: [IdentifyDetection]

    @AppStorage("identify.debug.showRawBoxes") private var showsRawBoxes = false

    var body: some View {
        ZStack(alignment: .trailing) {
            IdentifyAnnotationOverlay(detections: detections, showsRawBoxes: isDebugBuild && showsRawBoxes)

            if isDebugBuild {
                IdentifyRawBoxesToggle(isOn: $showsRawBoxes)
                    .padding(.trailing, 12)
            }
        }
    }

    private var isDebugBuild: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }
}

/// Small pill that switches the raw-box debug outlines on and off.
private struct IdentifyRawBoxesToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Label("Raw", systemImage: isOn ? "ladybug.fill" : "ladybug")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isOn ? Color.red : Color.black.opacity(0.55), in: Capsule())
                .foregroundStyle(.white)
        }
        .accessibilityLabel(isOn ? "Hide raw detector boxes" : "Show raw detector boxes")
    }
}
