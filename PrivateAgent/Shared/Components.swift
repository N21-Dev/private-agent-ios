import SwiftUI
import UIKit

// MARK: - 共享组件（对照 Design.kt / MainActivity.kt / Panels.kt）

/// 圆形工具按钮：48pt 触区、42pt 圆底、按压缩放 spring(0.68, 700)、长按 Tooltip 等效为无障碍标签
struct ToolButton: View {
    @Environment(\.palette) private var c
    let icon: String
    let label: String
    var enabled: Bool = true
    var size: CGFloat = 24
    var tint: Color? = nil
    var filled: Bool = false
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .regular))
                .foregroundStyle((enabled ? (tint ?? c.onSurface) : (tint ?? c.onSurface).opacity(0.35)))
                .frame(width: 48, height: 48)
        }
        .buttonStyle(ToolPressStyle(
            base: filled ? c.surfaceContainer : Color.clear,
            pressed: c.surfaceContainerHighest
        ))
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

struct ToolPressStyle: ButtonStyle {
    let base: Color
    let pressed: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Circle()
                    .fill(configuration.isPressed ? pressed : base)
                    .frame(width: 42, height: 42)
            )
            .scaleEffect(configuration.isPressed ? 0.88 : 1.0)
            .animation(AppMotion.press, value: configuration.isPressed)
    }
}

/// 开关行：49×30 轨道、24 滑块、位移 19、spring(0.8, 600)、轨道颜色动画
struct ToggleRowView: View {
    @Environment(\.palette) private var c
    let icon: String
    let label: String
    let checked: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        Button {
            onChange(!checked)
        } label: {
            HStack(spacing: 0) {
                Image(systemName: icon)
                    .font(.system(size: 19))
                    .foregroundStyle(c.onSurface)
                    .frame(width: 22, height: 22)
                Text(label)
                    .font(AppType.bodyLarge)
                    .foregroundStyle(c.onSurface)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(checked ? c.primary : c.outlineVariant)
                        .frame(width: 49, height: 30)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 24, height: 24)
                        .padding(3)
                        .offset(x: checked ? 19 : 0)
                        .animation(AppMotion.switchKnob, value: checked)
                }
                .animation(.easeInOut(duration: 0.2), value: checked)
            }
            .frame(minHeight: 54)
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(checked ? "已开启" : "已关闭")
    }
}

struct SectionLabelView: View {
    @Environment(\.palette) private var c
    let text: String
    var body: some View {
        Text(text)
            .font(AppType.labelMedium)
            .foregroundStyle(c.onSurfaceVariant)
            .padding(.top, 20)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 菜单行：最小高 48、左右 10 内边距、图标 22、明细文案、右箭头
struct MenuRowView: View {
    @Environment(\.palette) private var c
    let icon: String
    let text: String
    var detail: String = ""
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        let tint = enabled ? c.onSurface : c.onSurface.opacity(0.38)
        Button(action: action) {
            HStack(spacing: 0) {
                Image(systemName: icon)
                    .font(.system(size: 19))
                    .foregroundStyle(tint)
                    .frame(width: 22, height: 22)
                Text(text)
                    .font(AppType.bodyLarge)
                    .foregroundStyle(tint)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !detail.isBlank {
                    Text(detail)
                        .font(AppType.bodySmall)
                        .foregroundStyle(c.onSurfaceVariant)
                }
                Image(systemName: AppIcon.chevronRight)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(c.onSurfaceVariant)
                    .frame(width: 18, height: 18)
            }
            .frame(minHeight: 48)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - 输入框样式

struct FieldStyleModifier: ViewModifier {
    @Environment(\.palette) private var c
    func body(content: Content) -> some View {
        content
            .font(AppType.bodyLarge)
            .foregroundStyle(c.onSurface)
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .background(c.surfaceContainer, in: RoundedRectangle(cornerRadius: AppRadius.field, style: .continuous))
    }
}

extension View {
    func fieldStyle() -> some View { modifier(FieldStyleModifier()) }
}

/// 带标签的输入框（近似 Material TextField 的 label + supporting 文案布局）
struct LabeledField<Leading: View, Trailing: View>: View {
    @Environment(\.palette) private var c
    let label: String
    @Binding var text: String
    var placeholder: String = ""
    var enabled: Bool = true
    var isError: Bool = false
    var supporting: String = ""
    var secure: Bool = false
    var keyboard: UIKeyboardType = .default
    var submitLabel: SubmitLabel = .done
    var onSubmit: (() -> Void)? = nil
    let leading: Leading
    let trailing: Trailing

    init(label: String, text: Binding<String>, placeholder: String = "", enabled: Bool = true,
         isError: Bool = false, supporting: String = "", secure: Bool = false,
         keyboard: UIKeyboardType = .default, submitLabel: SubmitLabel = .done,
         onSubmit: (() -> Void)? = nil,
         @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.label = label
        self._text = text
        self.placeholder = placeholder
        self.enabled = enabled
        self.isError = isError
        self.supporting = supporting
        self.secure = secure
        self.keyboard = keyboard
        self.submitLabel = submitLabel
        self.onSubmit = onSubmit
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(AppType.bodySmall)
                    .foregroundStyle(isError ? c.error : c.onSurfaceVariant)
                HStack(spacing: 8) {
                    leading
                    Group {
                        if secure {
                            SecureField(placeholder, text: $text)
                        } else {
                            TextField(placeholder, text: $text)
                        }
                    }
                    .font(AppType.bodyLarge)
                    .foregroundStyle(c.onSurface)
                    .disabled(!enabled)
                    .keyboardType(keyboard)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(submitLabel)
                    .onSubmit { onSubmit?() }
                    trailing
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 56)
            .background(c.surfaceContainerLow, in: RoundedRectangle(cornerRadius: AppRadius.field, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.field, style: .continuous)
                    .stroke(isError ? c.error : Color.clear, lineWidth: 1)
            )
            if !supporting.isBlank {
                Text(supporting)
                    .font(AppType.bodySmall)
                    .foregroundStyle(isError ? c.error : c.onSurfaceVariant)
                    .padding(.horizontal, 4)
            }
        }
    }
}

extension LabeledField where Leading == EmptyView, Trailing == EmptyView {
    init(label: String, text: Binding<String>, placeholder: String = "", enabled: Bool = true,
         isError: Bool = false, supporting: String = "", secure: Bool = false,
         keyboard: UIKeyboardType = .default, submitLabel: SubmitLabel = .done,
         onSubmit: (() -> Void)? = nil) {
        self.init(label: label, text: text, placeholder: placeholder, enabled: enabled, isError: isError,
                  supporting: supporting, secure: secure, keyboard: keyboard, submitLabel: submitLabel,
                  onSubmit: onSubmit, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

// MARK: - 主按钮 / 文本按钮

struct PrimaryButton: View {
    @Environment(\.palette) private var c
    let title: String
    var icon: String? = nil
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 17, weight: .medium))
                }
                Text(title).font(AppType.labelLarge)
            }
            .foregroundStyle(enabled ? c.onPrimary : c.onSurface.opacity(0.38))
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(enabled ? c.primary : c.surfaceContainerHighest,
                        in: RoundedRectangle(cornerRadius: AppRadius.extraLarge, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

struct TextActionButton: View {
    @Environment(\.palette) private var c
    let title: String
    var color: Color? = nil
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(AppType.labelLarge)
                .foregroundStyle(enabled ? (color ?? c.primary) : (color ?? c.primary).opacity(0.38))
                .padding(.horizontal, 12)
                .frame(minHeight: 40)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - 对话框

/// 对照 Android AlertDialog：圆角 28、背景 surface、按钮右对齐
struct DialogShell<Content: View>: View {
    @Environment(\.palette) private var c
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea().onTapGesture(perform: onDismiss)
            content()
                .padding(24)
                .background(c.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .padding(24)
                .frame(maxWidth: 560)
                .shadow(color: .black.opacity(0.25), radius: 24, y: 8)
        }
    }
}

struct PromptDialog: View {
    @Environment(\.palette) private var c
    let title: String
    let hint: String
    var initial: String = ""
    var limit: Int? = nil
    let onDismiss: () -> Void
    let onSubmit: (String) -> Void

    @State private var value: String = ""

    var body: some View {
        DialogShell(onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 16) {
                Text(title).font(AppType.titleLarge).foregroundStyle(c.onSurface)
                LabeledField(label: hint, text: Binding(
                    get: { value },
                    set: { input in value = limit.map { String(input.prefix($0)) } ?? input }
                ), submitLabel: limit != nil ? .done : .send, onSubmit: {
                    if !value.trimmingCharacters(in: .whitespacesAndNewlines).isBlank {
                        onSubmit(value.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                })
                HStack {
                    Spacer()
                    TextActionButton(title: "取消", color: c.onSurfaceVariant, action: onDismiss)
                    TextActionButton(title: limit != nil ? "保存" : "发送",
                                     enabled: !value.trimmingCharacters(in: .whitespacesAndNewlines).isBlank) {
                        onSubmit(value.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
            }
        }
        .onAppear { value = initial }
    }
}

struct ConfirmDialog: View {
    @Environment(\.palette) private var c
    let title: String
    let text: String
    let action: String
    let dismiss: () -> Void
    let confirm: () -> Void

    var body: some View {
        DialogShell(onDismiss: dismiss) {
            VStack(alignment: .leading, spacing: 16) {
                Text(title).font(AppType.titleLarge).foregroundStyle(c.onSurface)
                Text(text).font(AppType.bodyMedium).foregroundStyle(c.onSurfaceVariant)
                HStack {
                    Spacer()
                    TextActionButton(title: "取消", color: c.onSurfaceVariant, action: dismiss)
                    TextActionButton(title: action, color: c.error, action: confirm)
                }
            }
        }
    }
}

// MARK: - 下拉菜单（自绘，样式接近 Material DropdownMenu）

struct DropdownMenu<Item: View>: View {
    @Environment(\.palette) private var c
    let expanded: Bool
    let dismiss: () -> Void
    let items: () -> Item
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        if expanded {
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(Rectangle()).onTapGesture(perform: dismiss)
                items()
                    .padding(.vertical, 8)
                    .background(c.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(c.outlineVariant.opacity(0.6), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
            }
        }
    }
}

struct DropdownItem: View {
    @Environment(\.palette) private var c
    let text: String
    var leading: String? = nil
    var trailing: String? = nil
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            HStack(spacing: 12) {
                if let leading {
                    Image(systemName: leading).font(.system(size: 18)).foregroundStyle(c.onSurfaceVariant).frame(width: 24)
                }
                Text(text).font(AppType.bodyLarge).foregroundStyle(enabled ? c.onSurface : c.onSurface.opacity(0.38))
                Spacer(minLength: 8)
                if let trailing {
                    Image(systemName: trailing).font(.system(size: 18, weight: .medium)).foregroundStyle(c.primary)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - 底部提示（Snackbar）

struct SnackbarOverlay: View {
    let text: String

    var body: some View {
        Text(text)
            .font(AppType.bodyMedium)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(white: 0.2), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
            .padding(.horizontal, 16)
    }
}

// MARK: - 分享面板

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
