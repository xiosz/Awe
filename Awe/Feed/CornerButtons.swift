// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

/// 系统没有侧栏的时候（Duo 展开竖着拿、直板机），工具按钮放右下角，拇指够得着。
/// 点一下弹气泡九宫格；长按只拖它换位置，位置由外面记住。私信、返回都在气泡里
struct CornerButtons: View {
    let press: ToolPress
    let isOpen: Bool
    var badge = 0
    /// 评论盖着、正在写弹幕的时候藏起来，也不收手指
    var isShown = true

    @State private var frame = CGRect.zero

    static let size = CGSize(width: 50, height: 52)

    var body: some View {
        Image(systemName: isOpen ? "xmark" : "slider.horizontal.3")
            .contentTransition(.symbolEffect(.replace))
            .overlay(alignment: .topTrailing) {
                if !isOpen, badge > 0 {
                    Text(badge > 99 ? "99+" : "\(badge)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16).background(Color.brand, in: .capsule).fixedSize().offset(x: 13, y: -11)
                } else if !isOpen, Updater.shared.hasNews { NewsDot().offset(x: 3, y: -4) }
            }
            .frame(width: Self.size.width, height: Self.size.height).contentShape(.rect)
            // 手指由 BarPress 接，和侧栏里那颗一样：点一下展开，长按拖着走
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("watch")) } action: { frame = $0; register() }
            // 从别的页面回来时位置没变，上面那句不会再来，要自己重新登记
            .onAppear(perform: register)
            .onDisappear { press.corner = nil }
            .onChange(of: isShown) { register() }
            .accessibilityElement().accessibilityAddTraits(.isButton)
            .accessibilityLabel(isOpen ? "收起工具" : "工具").accessibilityAction { press.tap() }
            .font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
            .animation(.smooth(duration: 0.2), value: isOpen)
            .glassEffect(.clear, in: .capsule)
            .opacity(isShown ? 1 : 0)
            .animation(.smooth(duration: 0.2), value: isShown)
            .scaleEffect(press.isHolding ? 1.12 : 1)
            .animation(.smooth(duration: 0.18), value: press.isHolding)
    }

    private func register() {
        guard !frame.isEmpty else { return }
        press.corner = isShown ? frame : nil
        press.center = CGPoint(x: frame.midX, y: frame.midY)
    }
}
