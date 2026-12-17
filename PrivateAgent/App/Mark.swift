import SwiftUI

// 复刻 Android res/drawable/assistant_mark.xml 的三段渐变曲线
struct Mark: View {
    let size: CGFloat
    init(_ size: CGFloat = 32) { self.size = size }

    var body: some View {
        Canvas { context, canvasSize in
            let s = canvasSize.width / 100
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }
            func gradient(_ colors: [Color], _ start: CGPoint, _ end: CGPoint) -> GraphicsContext.Shading {
                .linearGradient(Gradient(colors: colors),
                                startPoint: CGPoint(x: start.x * s, y: start.y * s),
                                endPoint: CGPoint(x: end.x * s, y: end.y * s))
            }

            // path 1
            var p1 = Path()
            p1.move(to: p(6, 63))
            p1.addCurve(to: p(39, 6), control1: p(-1, 42), control2: p(13, 14))
            p1.addCurve(to: p(81, 22), control1: p(58, 0), control2: p(73, 8))
            p1.addCurve(to: p(50, 46), control1: p(67, 20), control2: p(56, 31))
            p1.addCurve(to: p(6, 63), control1: p(36, 78), control2: p(15, 86))
            p1.closeSubpath()
            context.fill(p1, with: gradient(
                [Color(hex: 0xFF2245ED), Color(hex: 0xFF1688FF), Color(hex: 0xFF58E9FD)],
                p(13, 75), p(59, 3)))

            // path 2
            var p2 = Path()
            p2.move(to: p(20, 83))
            p2.addCurve(to: p(52, 52), control1: p(35, 84), control2: p(45, 69))
            p2.addCurve(to: p(94, 37), control1: p(66, 19), control2: p(86, 14))
            p2.addCurve(to: p(60, 95), control1: p(102, 60), control2: p(85, 88))
            p2.addCurve(to: p(20, 83), control1: p(44, 100), control2: p(28, 96))
            p2.closeSubpath()
            context.fill(p2, with: gradient(
                [Color(hex: 0xFF713EFF), Color(hex: 0xFF3657FC), Color(hex: 0xFF25BFFF)],
                p(28, 92), p(86, 27)))

            // path 3
            var p3 = Path()
            p3.move(to: p(8, 68))
            p3.addCurve(to: p(42, 46), control1: p(18, 81), control2: p(36, 64))
            p3.addCurve(to: p(81, 22), control1: p(49, 19), control2: p(66, 10))
            p3.addCurve(to: p(51, 53), control1: p(64, 19), control2: p(58, 39))
            p3.addCurve(to: p(8, 68), control1: p(40, 78), control2: p(22, 91))
            p3.closeSubpath()
            context.fill(p3, with: gradient(
                [Color(hex: 0xFF2CC7FF), Color(hex: 0xFFA9F7FF), Color(hex: 0xFFE5FFFF)],
                p(15, 79), p(68, 14)))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - 图标（Material Icons Outlined → SF Symbols 语义映射）

enum AppIcon {
    // 导航
    static let back = "chevron.left"
    static let shortText = "list.bullet"
    static let expandMore = "chevron.down"
    static let expandLess = "chevron.up"
    static let chevronRight = "chevron.right"
    // 菜单/侧栏
    static let add = "plus"
    static let search = "magnifyingglass"
    static let close = "xmark"
    static let hub = "circle.grid.2x2"
    static let language = "globe"
    static let folderOpen = "folder"
    static let layers = "square.stack"
    static let notificationsNone = "bell"
    static let tune = "slider.horizontal.3"
    static let vibration = "iphone.radiowaves.left.and.right"
    static let settings = "gearshape"
    static let chatBubbleOutline = "bubble.left"
    // 聊天
    static let editNote = "square.and.pencil"
    static let arrowDownward = "arrow.down"
    static let arrowUpward = "arrow.up"
    static let contentCopy = "doc.on.doc"
    static let reply = "arrowshape.turn.up.left"
    static let share = "square.and.arrow.up"
    static let calendarToday = "calendar"
    static let dns = "server.rack"
    static let lightbulb = "lightbulb"
    static let locationOn = "location.fill"
    static let addLocationAlt = "location"
    static let wrongLocation = "mappin.slash"
    static let formatQuote = "quote.opening"
    static let micNone = "mic"
    static let stopCircle = "stop.circle"
    // 子助手
    static let inbox = "tray"
    static let checkCircle = "checkmark.circle"
    static let schedule = "clock"
    static let errorOutline = "exclamationmark.circle"
    static let stopCircleOutline = "stop.circle"
    static let callSplit = "arrow.triangle.branch"
    static let send = "paperplane"
    static let refresh = "arrow.clockwise"
    // 连接/模型
    static let key = "key"
    static let lock = "lock"
    static let visibility = "eye"
    static let visibilityOff = "eye.slash"
    static let addCircleOutline = "plus.circle"
    static let check = "checkmark"
    static let starOutline = "star"
    // 运行过程
    static let build = "wrench.and.screwdriver"
    static let edit = "pencil"
    // 浏览器/文档
    static let arrowBack = "arrow.left"
    static let arrowForward = "arrow.right"
    static let openInNew = "arrow.up.right.square"
    static let chevronLeft = "chevron.left"
    static let chevronRightNav = "chevron.right"
    static let remove = "minus"
}
