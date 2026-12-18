import SwiftUI
import UIKit

struct ToolButton: View {
    let icon: String
    let label: String
    var enabled = true
    var size: CGFloat = 19
    var tint: Color = .primary
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressFeedback())
        .opacity(enabled ? 1 : 0.4)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .help(label)
    }
}

struct CloseButton: View {
    let action: () -> Void
    var body: some View {
        Button("关闭", systemImage: "xmark", action: action).labelStyle(.iconOnly)
    }
}

struct NoticeView: View {
    @ObservedObject private var router = ViewerRouter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !router.toast.isEmpty {
            Text(router.toast)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .floatingSurface(RoundedRectangle(cornerRadius: 20))
                .padding(.horizontal, 24).padding(.top, 4)
                .allowsHitTesting(false)
                .onAppear { UIAccessibility.post(notification: .announcement, argument: router.toast) }
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
