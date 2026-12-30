// SPDX-License-Identifier: GPL-3.0-only
import AweCore
import SwiftUI

/// 画面上唯一的一条玻璃。
/// 从左往右填的亮色就是播放进度，横着拖是快进，点一下或往上拉是打开作品面板。
/// 清屏时还是这一条，原地缩短，只留退出、时间、暂停和倍速；画面放大停住以后只有还原
struct GlassBar: View {
    struct Clean {
        let isZoomed: Bool
        let exit: () -> Void
        let restore: () -> Void
        /// 宽度写死，拖进度、按倍速时换了字也不跳
        func width(_ post: Post) -> CGFloat { isZoomed ? 96 : post.live != nil ? 44 : post.isGallery ? 132 : 256 }
    }
    let post: Post
    let model: FeedModel
    /// 面板停在旁边时，作者和文案都在面板里，这里只留时间
    var isCompact = false
    var clean: Clean?
    /// 外面已经有玻璃了（宽屏上和面板共用一块），自己就不再垫
    var hasGlass = true
    /// 按住倍速时已经滑到锁定的位置
    var locksSpeed = false
    @Binding var scrub: Double?
    /// 点赞键上冒爱心，给的是「watch」里的位置
    var burst: (CGPoint) -> Void = { _ in }
    let open: () -> Void
    @Environment(AweClient.self) private var client
    @Environment(Router.self) private var router
    @State private var from: Double = 0
    @State private var heart = CGRect.zero
    @State private var axis: Axis?
    @State private var width: CGFloat = 1
    @State private var shares = false

    private var canScrub: Bool { post.live == nil && !post.isGallery }
    /// 正在横着拖，一张张翻图
    @State private var flips = false
    private var canFlip: Bool { post.live == nil && post.isGallery && model.pool.clock.pageCount > 1 }

    var body: some View {
        let r = Reactions.of(post)
        ZStack {
            if let boost = model.pool.boost {
                SpeedLabel(speed: boost, locks: locksSpeed).frame(maxWidth: .infinity).transition(.scale(scale: 0.5).combined(with: .opacity))
            } else if let scrub {
                ScrubTime(clock: model.pool.clock, time: scrub).transition(.blurReplace)
            } else if let clean {
                cleanKeys(clean).transition(.blurReplace)
            } else if flips || (isCompact && canFlip) {
                PageCount(clock: model.pool.clock, isLarge: true).frame(maxWidth: .infinity).transition(.blurReplace)
            } else if isCompact, !post.isGallery {
                HStack(spacing: 2) {
                    if post.live == nil { actions(r) }
                    Spacer(minLength: 0)
                    if canScrub { PlayedTime(clock: model.pool.clock) }
                }
                .padding(.horizontal, 10)
                .transition(.blurReplace)
            } else {
                HStack(spacing: 6) {
                    Button { router.open(.author(post.author)) } label: { Avatar(url: post.author.avatar, size: 36) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(post.author.name)的主页")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(post.author.name).font(.callout.weight(.semibold))
                        PostMeta(post: post).font(.caption).foregroundStyle(.white.opacity(0.65))
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if model.pool.rate != 1 {
                        Button { model.pool.rate = 1 } label: {
                            Text(model.pool.rate.speed).font(.footnote.weight(.semibold)).monospacedDigit()
                                .padding(.horizontal, 9).frame(height: 26).background(.white.opacity(0.18), in: .capsule)
                                .frame(height: 48).contentShape(.rect)
                        }
                        .buttonStyle(.plain).padding(.trailing, -8)
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityLabel("倍速 \(model.pool.rate.speed)").accessibilityHint("恢复正常速度")
                    }
                    // 点赞/收藏/分享在底部进度条右侧，数据写在图标下方
                    if post.live == nil { actions(r) }
                    // 进度时间固定宽度，贴在最右侧
                    if canScrub { PlayedTime(clock: model.pool.clock) }
                    if canFlip { PageCount(clock: model.pool.clock).frame(width: 56, alignment: .trailing) }
                }
                .id(post.id)
                .transition(.blurReplace)
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, clean == nil ? 9 : 0).padding(.trailing, clean == nil ? 4 : 0)
        .frame(height: clean != nil ? 44 : isCompact ? 52 : 62)
        .background { if canScrub, clean?.isZoomed != true { BarFill(clock: model.pool.clock, scrub: scrub) } }
        .clipShape(.capsule)
        .contentShape(.capsule)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max($0, 1) }
        .onTapGesture { if clean == nil { open() } }
        .highPriorityGesture(drag, isEnabled: clean?.isZoomed != true)
        .glassEffect(hasGlass ? .clear : .identity, in: .capsule)
        .animation(.smooth(duration: 0.28), value: post.id)
        .animation(.smooth(duration: 0.2), value: scrub == nil)
        .animation(.smooth(duration: 0.2), value: flips)
        .animation(.bouncy(duration: 0.34, extraBounce: 0.12), value: model.pool.boost == nil)
        .animation(.smooth(duration: 0.2), value: model.pool.rate)
        .sensoryFeedback(.selection, trigger: scrub == nil)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "打开详情", open)
    }

    /// 点赞/收藏/分享：图标在上、数据在下，固定在条的右侧
    @ViewBuilder private func actions(_ r: Reaction) -> some View {
        HStack(spacing: 0) {
            Button { if r.pokeLike(post, client: client, router: router) { burst(CGPoint(x: heart.midX, y: heart.minY - 14)) } } label: {
                data(r.isLiked ? "heart.fill" : "heart", r.likes.short, tint: r.isLiked ? .brand : .white, bounce: r.pokes)
            }
            .buttonStyle(.plain)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("watch")) } action: { heart = $0 }
            .accessibilityLabel("赞").accessibilityValue(r.likes.short)
            .accessibilityAddTraits(r.isLiked ? .isSelected : [])
            Button { r.toggleCollect(post, client: client, router: router) } label: {
                data(r.isCollected ? "star.fill" : "star", r.collects.short, tint: r.isCollected ? .yellow : .white)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("收藏").accessibilityValue(r.collects.short)
            .accessibilityAddTraits(r.isCollected ? .isSelected : [])
            Button { shares = true } label: { data("square.and.arrow.up", post.shares.short, tint: .white) }
                .buttonStyle(.plain)
                .accessibilityLabel("分享").accessibilityValue(post.shares.short)
                .background(Color.clear.sheet(isPresented: $shares) { ShareSheet(post: post) })
        }
    }

    private func data(_ symbol: String, _ count: String, tint: Color, bounce: Int = 0) -> some View {
        VStack(spacing: 1) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, options: .speed(1.6), value: bounce)
                .frame(height: 24)
            Text(count).font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.85))
                .lineLimit(1).minimumScaleFactor(0.7).contentTransition(.numericText())
        }
        .frame(width: 40, height: 48)
        .contentShape(.rect)
    }

    @ViewBuilder private func cleanKeys(_ clean: Clean) -> some View {
        let pool = model.pool
        if clean.isZoomed {
            Button(action: clean.restore) { Text("还原").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect) }.buttonStyle(.plain)
        } else {
            HStack(spacing: 0) {
                Button("退出清屏", systemImage: "xmark", action: clean.exit).buttonStyle(CleanKey())
                if canFlip { PageCount(clock: pool.clock).frame(maxWidth: .infinity).padding(.trailing, 14) }
                if canScrub {
                    PlayedTime(clock: pool.clock).frame(maxWidth: .infinity)
                    Button(pool.clock.isPaused ? "播放" : "暂停", systemImage: pool.clock.isPaused ? "play.fill" : "pause.fill") { pool.togglePause() }.buttonStyle(CleanKey())
                    Menu {
                        Picker("倍速", selection: Binding(get: { pool.rate }, set: { pool.rate = $0 })) {
                            ForEach(Set([0.5, 0.75, 1, 1.25, 1.5, 2, 3, pool.rate] as [Float]).sorted(), id: \.self) { Text($0 == 1 ? "正常" : $0.speed).tag($0) }
                        }
                    } label: {
                        Text(pool.rate.speed).font(.footnote.weight(.semibold)).monospacedDigit().frame(width: 46, height: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain).padding(.trailing, 4).accessibilityLabel("倍速")
                }
            }
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { g in
                if axis == nil {
                    axis = abs(g.translation.width) > abs(g.translation.height) ? .horizontal : .vertical
                    from = canFlip ? Double(model.pool.clock.page) : model.pool.clock.time
                }
                if axis == .horizontal, canFlip {
                    flips = true
                    // 张数少时拖四分之一条就是一张，不用横跨整条
                    let one = min(width / Double(model.pool.clock.pageCount), width / 4)
                    model.pool.show(page: Int((from + g.translation.width / one).rounded()))
                    return
                }
                guard axis == .horizontal, canScrub else { return }
                let total = max(model.pool.clock.duration, 0.1)
                let t = min(max(from + g.translation.width / width * total, 0), total)
                scrub = t
                model.pool.scrub(to: t, final: false)
            }
            .onEnded { g in
                if axis == .vertical, clean == nil, g.translation.height < -20 { open() }
                if let t = scrub { model.pool.scrub(to: t, final: true) }
                scrub = nil
                flips = false
                axis = nil
            }
    }
}

/// 清屏那条里的一颗
private struct CleanKey: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.labelStyle(.iconOnly).font(.system(size: 15, weight: .semibold)).contentTransition(.symbolEffect(.replace))
            .opacity(configuration.isPressed ? 0.5 : 1).frame(width: 44, height: 44).contentShape(.rect)
    }
}

/// 作者名字下面那行小字：杭州 · 2026-12-31 02:30。直播显示人数
struct PostMeta: View {
    let post: Post
    var declares = false
    @State private var place: String?
    var body: some View {
        Text(parts.joined(separator: " · "))
            .contentTransition(.opacity)
            .task(id: post.id) {
                guard post.live == nil, Places.known(post) == nil else { return }
                let found = await Places.find(post)
                if !Task.isCancelled { withAnimation(.smooth(duration: 0.25)) { place = found } }
            }
    }

    private var parts: [String] {
        if let live = post.live { return [live.viewers.isEmpty ? "直播中" : "\(live.viewers)人在看"] }
        // 属地在前，后面是具体日期
        return [Places.known(post) ?? place, post.published?.exact, declares ? post.declaration : nil].compactMap { $0 }
    }
}

/// 进度单独一个视图：每次走字只重画这一块
private struct BarFill: View {
    let clock: PlaybackClock
    let scrub: Double?
    var body: some View {
        let total = max(clock.duration, 0.1), t = min(scrub ?? clock.time, total)
        Rectangle()
            .fill(.white.opacity(scrub == nil ? 0.16 : 0.3))
            .scaleEffect(x: t / total, anchor: .leading)
            .animation(scrub == nil && t > 0.3 ? .linear(duration: 0.25) : nil, value: t)
            .accessibilityHidden(true)
    }
}

/// 已播 / 总时长。只有它自己跟着走字刷新
private struct PlayedTime: View {
    let clock: PlaybackClock
    var body: some View {
        let total = clock.duration
        if total > 0 {
            HStack(spacing: 0) {
                Text(min(clock.time, total).clock).fontWeight(.semibold)
                Text("/" + total.clock).foregroundStyle(.white.opacity(0.6))
            }
            .font(.footnote).monospacedDigit().lineLimit(1).frame(width: 84, alignment: .trailing)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("已播 \(min(clock.time, total).clock)，共 \(total.clock)")
        }
    }
}

private struct ScrubTime: View {
    let clock: PlaybackClock
    /// 空着就跟着播放走
    let time: Double?
    var body: some View {
        HStack(spacing: 0) {
            Text((time ?? clock.time).clock).fontWeight(.semibold)
            Text("/" + clock.duration.clock).foregroundStyle(.white.opacity(0.6))
        }
        .font(time == nil ? .subheadline : .title3)
        .monospacedDigit()
        .frame(width: 150)
        .frame(maxWidth: .infinity)
    }
}

/// 直接写在画面上的白字，靠两层阴影在亮画面上也看得清
struct OverlayText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        RichText(text, size: 20)
            .font(.callout)
            .lineSpacing(3)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.45), radius: 1.5)
            .shadow(color: .black.opacity(0.4), radius: 8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 胶囊上方的文案。四行以内全部显示，更长的点一下展开。图上常有字，图集只留两行。
/// 自己不接触摸，不然手指从文案上往上划翻不了页；点击由画面按 hit 的位置转过来
struct CaptionText: View {
    let post: Post
    let isOpen: Bool
    /// 能点的范围，从画面左上角算起。没有被截断就是空的，点上去和点画面一样
    @Binding var hit: CGRect
    @State private var shown: CGRect = .zero
    @State private var whole: CGFloat = 0

    var body: some View {
        OverlayText(post.words)
            .lineLimit(isOpen ? 14 : post.isGallery ? 2 : 4)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("watch")) } action: { shown = $0; update() }
            .background(alignment: .top) {
                OverlayText(post.words).fixedSize(horizontal: false, vertical: true).hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { whole = $0; update() }
            }
            .allowsHitTesting(false)
            .onChange(of: isOpen) { update() }
            .onDisappear { hit = .zero }
    }

    private func update() { hit = isOpen || whole > shown.height + 2 ? shown : .zero }
}
