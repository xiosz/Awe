// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

/// 工具条上的一格
struct ToolItem: Identifiable {
    enum Action {
        case run(() -> Void)
        /// 每次弹出时现取，勾选的总是最新的
        case menu(() -> [UIMenuElement])
    }
    let title: String
    let symbol: String
    /// 有字就写字，不画图标
    var text: String?
    /// 角上点一颗小红点
    var hasNews = false
    let action: Action
    var id: String { title }
}

/// 按在工具按钮上的手指。按钮在系统工具栏里，由 BarPress 接了触摸，从这里告诉工具条
@MainActor
@Observable
final class ToolPress {
    /// 按钮的中心，从屏幕左上角算起。每次按下去现取
    var center = CGPoint.zero
    /// 长按够了，正在拖工具栏（只拖位置，不选功能）
    var isHolding = false
    /// 长按成立那一刻手指已经挪了多少，拖动量从这里算，免得工具栏跳一下
    fileprivate var dragBase = CGSize.zero
    /// 这次拖动挪了多少；松手后留在 droppedDrag 里给外面落位
    var drag: CGSize { isHolding ? CGSize(width: moved.width - dragBase.width, height: moved.height - dragBase.height) : .zero }
    fileprivate(set) var droppedDrag = CGSize.zero
    /// 右下角那颗在哪。空着就是按钮在侧栏里，或者现在不让按
    @ObservationIgnored var corner: CGRect?
    /// 写在画面顶上的字放在这条线上
    var barY: CGFloat = 48
    fileprivate var moved = CGSize.zero
    fileprivate var taps = 0
    fileprivate var drops = 0
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored var locate: () -> CGRect? = { nil }
    /// 上一次按到的工具栏按钮在哪。系统说不出按钮位置时用它
    @ObservationIgnored var touched: CGPoint?

    /// 旁白、键盘直接点了按钮，没有手指
    func tap() {
        if let f = locate(), !f.isEmpty { center = CGPoint(x: f.midX, y: f.midY) } else if let touched { center = touched }
        taps += 1
    }

    func changed(_ state: UIGestureRecognizer.State, _ moved: CGSize) {
        self.moved = moved
        switch state {
        case .began:
            timer = Task { try? await Task.sleep(for: .milliseconds(350)); if !Task.isCancelled { dragBase = self.moved; isHolding = true } }
            return
        case .changed:
            return
        case .ended:
            if isHolding { droppedDrag = drag; drops += 1 } else { taps += 1 }
        default: isHolding = false
        }
        timer?.cancel()
    }
}

/// 气泡弹窗工具条：3 列九宫格，图标在上、标题在下。点工具按钮弹出，点一格进功能；
/// 弹出 3 秒没操作自动收缩。长按工具按钮只拖工具栏位置，不在这里选
struct ToolStrip: View {
    let items: [ToolItem]
    let press: ToolPress
    /// 按钮靠左边时，名字写在右边（九宫格自带标题，这个不再用）
    var namesOnRight = false
    /// 从按钮中心到展开那头的屏幕边有多高（九宫格高度固定，这个不再用）
    var room: CGFloat = .infinity
    /// 按钮在右下角时往上展开
    var opensUp = false
    /// 气泡中心横向挪多少，免得贴边时探出屏幕
    var edgeShift: CGFloat = 0
    @Binding var isOpen: Bool
    /// 放下来和收起
    var onShow: (Bool) -> Void = { _ in }
    /// 按住选中的是菜单，松手后由它自己弹出来
    @State private var menu: String?
    @State private var collapse: Task<Void, Never>?

    private static let width: CGFloat = 228
    private static let cellHeight: CGFloat = 64
    private var rows: Int { max((items.count + 2) / 3, 1) }
    private var height: CGFloat { CGFloat(rows) * Self.cellHeight + 16 }
    /// 从按钮中心到气泡近边
    private static let drop: CGFloat = 36

    var body: some View {
        ZStack {
            if isOpen { bubble.transition(.scale(scale: 0.7, anchor: opensUp ? .bottom : .top).combined(with: .opacity)) }
        }
        .frame(width: Self.width, height: height)
        .offset(x: edgeShift, y: (opensUp ? -1 : 1) * (Self.drop + height / 2))
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: isOpen)
        .sensoryFeedback(.impact(weight: .light), trigger: isOpen)
        .onChange(of: isOpen) { _, on in
            onShow(on)
            if on { scheduleCollapse() } else { collapse?.cancel() }
        }
        .onChange(of: menu) { _, m in if m == nil, isOpen { scheduleCollapse() } else { collapse?.cancel() } }
        .onChange(of: press.taps) { isOpen.toggle() }
        .onChange(of: press.drops) { press.isHolding = false }
        .onDisappear { collapse?.cancel() }
    }

    /// 3 秒没操作自动收缩；菜单开着时不收
    private func scheduleCollapse() {
        collapse?.cancel()
        collapse = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled, menu == nil { isOpen = false }
        }
    }

    private var bubble: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
            ForEach(items) { item in cell(item) }
        }
        .padding(8)
        .frame(width: Self.width, height: height)
        .glassEffect(.clear, in: .rect(cornerRadius: 24))
    }

    @ViewBuilder private func cell(_ item: ToolItem) -> some View {
        Group {
            switch item.action {
            case .run(let run): Button { isOpen = false; run() } label: { glyph(item) }.buttonStyle(.plain)
            case .menu(let make):
                glyph(item).overlay { MenuButton(name: item.title, make: make, opens: Binding(get: { menu == item.id }, set: { if !$0 { menu = nil } })) { isOpen = false } }
            }
        }
        .accessibilityLabel(item.title)
    }

    private func glyph(_ item: ToolItem) -> some View {
        VStack(spacing: 5) {
            Group {
                if let text = item.text { Text(text).font(.system(size: 15, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7) }
                else { Image(systemName: item.symbol).font(.system(size: 20, weight: .medium)) }
            }
            .frame(height: 24)
            .overlay(alignment: .topTrailing) { if item.hasNews { NewsDot().offset(x: 8, y: -5) } }
            Text(item.title).font(.caption2).lineLimit(1)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .frame(height: Self.cellHeight - 4)
        .background(.white.opacity(0.12), in: .rect(cornerRadius: 16))
        .contentShape(.rect)
    }
}

/// 系统工具栏里的按钮只认一张图，红点要画进图里
enum ToolIcon {
    @MainActor static let withNews: UIImage = {
        let symbol = UIImage(systemName: "slider.horizontal.3", withConfiguration: UIImage.SymbolConfiguration(textStyle: .body, scale: .large))!.withTintColor(.white, renderingMode: .alwaysOriginal)
        let gap: CGFloat = 3, d = NewsDot.size, box = CGSize(width: symbol.size.width + gap * 2, height: symbol.size.height + gap * 2)
        return UIGraphicsImageRenderer(size: box).image { c in
            symbol.draw(at: CGPoint(x: gap, y: gap))
            UIColor(Color.brand).setFill()
            c.cgContext.fillEllipse(in: CGRect(x: box.width - d, y: 0, width: d, height: d))
        }.withRenderingMode(.alwaysOriginal)
    }()
}

/// 盖在图标上的透明按钮，点了弹系统菜单。SwiftUI 的 Menu 不能从代码里弹开，按住松手的时候用不了
private struct MenuButton: UIViewRepresentable {
    let name: String
    let make: () -> [UIMenuElement]
    @Binding var opens: Bool
    /// 选了，或者没选就关了
    let closed: () -> Void

    final class Button: UIButton {
        var closed: () -> Void = {}
        override func contextMenuInteraction(_ i: UIContextMenuInteraction, willEndFor c: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
            super.contextMenuInteraction(i, willEndFor: c, animator: animator)
            closed()
        }
    }
    final class Coordinator { var make: () -> [UIMenuElement] = { [] } }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Button {
        let b = Button(type: .custom), c = context.coordinator
        b.showsMenuAsPrimaryAction = true
        b.overrideUserInterfaceStyle = .dark
        b.menu = UIMenu(children: [UIDeferredMenuElement.uncached { $0(c.make()) }])
        return b
    }

    func updateUIView(_ b: Button, context: Context) {
        context.coordinator.make = make
        b.closed = closed
        b.accessibilityLabel = name
        guard opens else { return }
        DispatchQueue.main.async {
            opens = false
            // 不在窗口里时弹菜单，系统会直接崩
            if b.window != nil { b.performPrimaryAction() }
        }
    }
}
