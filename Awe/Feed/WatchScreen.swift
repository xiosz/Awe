// SPDX-License-Identifier: GPL-3.0-only
import AweCore
import SwiftUI

/// 看视频。画面上只有底下一条玻璃，其余都在它里面
struct WatchScreen: View {
    let model: FeedModel
    var isFront = true
    /// 四条主要的流：左右划着换
    var isMain = false

    @Environment(AweClient.self) private var client
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var hearts = Hearts()
    @State private var showsPanel = false
    @State private var sheetHeight: CGFloat = 0
    @State private var isClosing = false
    @State private var scrub: Double?
    /// 正在写弹幕
    @State private var writes = false
    /// 按住倍速时滑到了锁定的位置
    @State private var locksSpeed = false
    /// 长按中间冒出的轮盘：圆心、当前选中的那颗
    @State private var wheelCenter: CGPoint?
    @State private var wheelPostID: String?
    @State private var wheelMain: Int?
    /// 松手落在清晰度上之后，档位条出现在这个高度（nil = 不显示）
    @State private var qualityAt: CGFloat?
    /// 文案展开了，和它能点的范围
    @State private var readsAll = false
    @State private var captionHit = CGRect.zero
    /// 工具条点开了；它正放着，按住的时候也算
    @State private var showsTools = false
    @State private var isToolsUp = false
    @State private var channelMenuOpen = false
    @State private var press = ToolPress()
    /// 工具栏被长按拖到的位置，记住下次还在那儿
    @AppStorage("tools.offset.x") private var toolDX = 0.0
    @AppStorage("tools.offset.y") private var toolDY = 0.0
    /// 横屏时控制条正显示着；单击切换，3 秒自动隐藏
    @State private var theaterControls = false
    @State private var isTheater = false
    @State private var hideControls: Task<Void, Never>?
    /// 系统把工具栏放在侧边（Duo 外屏、内屏横着）。没有侧栏时按钮放右下角
    @State private var hasStrip = Self.windowHasStrip
    private static var windowHasStrip: Bool {
        let safe = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first?.safeAreaInsets }.first ?? .zero
        return isStrip(max(safe.left, safe.right))
    }
    /// 直板机横过来两边也空着一截，那是灵动岛，不是侧栏
    private static func isStrip(_ side: CGFloat) -> Bool { side > 40 && !Orientation.shared.isSlab }
    /// 清屏：双指一放大就进来，只剩画面。里面再放大就停住
    @State private var isClean = false
    @State private var isZoomed = false
    /// 正横着划，在换流
    @State private var isSwiping = false
    /// 这一页在 Orientation 里的名字
    @State private var page = UUID()
    /// 第一次进来给一次手势提示
    @AppStorage("guide.seen") private var guideSeen = false
    @Namespace private var glass

    /// 横屏视频（宽大于高）才给横过来看
    private var isWideVideo: Bool { model.current.map { $0.live == nil && !$0.isGallery && $0.aspect > 1.05 } == true }

    private static let sideWidth: CGFloat = 372
    private static let panelFraction: CGFloat = 0.62
    /// 底下那一条离屏幕底边多远，让开系统的横杠。键盘出来时跟着上去
    private static func barBottom(_ safe: EdgeInsets) -> CGFloat { safe.bottom > 60 ? safe.bottom + 8 : max(safe.bottom - 12, 12) }

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets, full = geo.size.height + safe.top + safe.bottom
            let fold = geo.fold, width = geo.size.width + safe.leading + safe.trailing
            // 直板机横过来就是全屏看：只有画面和弹幕，手势和竖着时一样。直接由屏幕形状算出来，转屏中途不会先闪一下别的布局
            let theater = width > full && Orientation.shared.isSlab
            // 展开的 Duo 和 iPad 够宽，面板停在视频旁边；窄屏从底下长上来
            let isWide = !theater && (geo.size.width >= 744 || (geo.size.width >= 640 && geo.size.width > geo.size.height))
            // 全屏看的时候底下那一条只在暂停、倍速、拖进度时出来，接着放就收走
            let isPaused = model.pool.clock.isPaused, isLive = model.current?.live != nil
            let hidesBarA: Bool = theater && !isClean && !isLive
            let hidesBarB: Bool = !isPaused && !theaterControls && scrub == nil && model.pool.boost == nil
            let hidesBar: Bool = hidesBarA && hidesBarB
            // 已经横着就一直放开，翻到竖屏视频也不会突然转回去
            let turnsInner: Bool = theater || (isWideVideo && !showsPanel && !writes)
            let turns: Bool = isFront && !router.showsLogin && turnsInner
            // 只有右边多出来的才是 Duo 的竖排系统栏，画面要让开；直板机横过来两边一样宽，画面照整块屏居中
            let rail = safe.trailing > safe.leading + 1 ? safe.trailing : 0
            // 半折时面板一直在：立着用在下半屏，当书拿在右半边
            let side = fold.map { $0.isTabletop ? 0 : width - $0.first.maxX } ?? 0
            // 宽屏：胶囊原地长成面板，停在左边
            let docks = fold == nil && isWide && showsPanel
            // 视频页顶部的频道栏：竖屏、没系统侧栏（Duo 外屏不显示，展开/直板机才有）、没折、主流、非沉浸状态
            let channelsA: Bool = isMain && fold == nil && rail == 0
            let channelsB: Bool = geo.size.height > geo.size.width && !isClean && !showsPanel && !writes
            let showsChannels: Bool = channelsA && channelsB
            let below = fold.map { $0.isTabletop ? full - $0.first.maxY : 0 } ?? (isWide ? 0 : sheetHeight)
            let layout = Layout(safe: safe, full: full, width: width, fold: fold, theater: theater, isWide: isWide,
                                isPaused: isPaused, isLive: isLive, hidesBar: hidesBar, rail: rail, side: side,
                                docks: docks, showsChannels: showsChannels, below: below)
            ZStack {
                stage(layout)
                foldLayer(layout)
                topLayer(layout)
                cornerLayer(layout)
                toolsLayer(layout)
            }
            // 转屏、折叠以后按钮换了地方
            .onChange(of: geo.frame(in: .global)) { showsTools = false; channelMenuOpen = false }
            .onChange(of: turns) { _, on in Orientation.shared.allowLandscape(on, for: page) }
            .onChange(of: fold != nil) { _, on in if on { isClean = false } }
            .coordinateSpace(.named("watch"))
            .onChange(of: theater) { _, on in isTheater = on; if !on { theaterControls = false; hideControls?.cancel() } }
            .onChange(of: press.drops) {
                let dragX: CGFloat = CGFloat(toolDX) + press.droppedDrag.width
                let lowX: CGFloat = -width + 70
                let highX: CGFloat = width - 70
                let clampedX: CGFloat = min(max(dragX, lowX), highX)
                toolDX = Double(clampedX)
                let dragY: CGFloat = CGFloat(toolDY) + press.droppedDrag.height
                let lowY: CGFloat = -full + 140
                let highY: CGFloat = full - 140
                let clampedY: CGFloat = min(max(dragY, lowY), highY)
                toolDY = Double(clampedY)
            }
            // 首页推荐左滑进作者主页（频道切换走顶部频道栏，不再靠横滑）
            .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { g in
                let stateOK: Bool = isMain && router.stream == .recommended && !theater
                let overlayOK: Bool = !showsPanel && !writes && !isClean && !showsTools
                let swipeOK: Bool = g.translation.width < -70 && abs(g.translation.height) < 50
                let startOK: Bool = g.startLocation.y < full - 150
                guard stateOK, overlayOK, swipeOK, startOK,
                      let post = model.current, post.live == nil else { return }
                router.open(.author(post.author))
            })
            .ignoresSafeArea()
            // 图文笔记：宽屏上一打开正文和评论就在旁边
            .onAppear { if model.opensDetail, isWide, fold == nil { showsPanel = true }; Orientation.shared.allowLandscape(turns, for: page) }
            .onDisappear { Orientation.shared.allowLandscape(false, for: page) }
            .sheet(isPresented: Binding(get: { showsPanel && !isWide && fold == nil }, set: { if !$0 { showsPanel = false } })) {
                if let post = model.current {
                    PostPanel(post: post, model: model) { showsPanel = false }
                        .id(post.id)
                        // 面板上沿的位置：图集的进度条贴着它
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY - $0.safeAreaInsets.top } action: { top in
                            if showsPanel, !isClosing { sheetHeight = max(full - top, 0) }
                        }
                        // 不用 .large：到了那一档系统会在底下垫实色，就不透了
                        .presentationDetents([.fraction(Self.panelFraction), .fraction(0.98)])
                        .presentationDragIndicator(.visible)
                        .preferredColorScheme(.dark)
                        .quietSheet(dim: 0.28)
                        // 拉到全屏也不让系统在后面加黑，和半屏时一样透
                        .presentationBackgroundInteraction(.enabled)
                        .presentationContentInteraction(.scrolls)
                        .navigationTransition(.zoom(sourceID: "panel", in: glass))
                        .background { SheetClosing { closePanel() } }
                }
            }
        }
        .background(Color(AmbientView.base))
        .overlay {
            let guideOK: Bool = isMain && isFront && !guideSeen && !model.posts.isEmpty && !isClean
            if guideOK {
                GuideOverlay { guideSeen = true }.transition(.opacity)
            }
        }
        .immersive()
        .navigationBarBackButtonHidden()
        .navigationBarTitleDisplayMode(.inline)
        .onGeometryChange(for: Bool.self) { Self.isStrip(max($0.safeAreaInsets.leading, $0.safeAreaInsets.trailing)) } action: { hasStrip = $0; showsTools = false }
        .toolbar {
            // 侧边最多两颗：私信有未读，一直看得见；别的都在工具里
            if hasStrip, !isClean {
                if !isMain {
                    ToolbarItem(placement: .topBarLeading) { Button("返回", systemImage: "chevron.backward", action: router.back) }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: press.tap) {
                        Label {
                            Text(isToolsUp ? "收起工具" : "工具")
                        } icon: {
                            if !isToolsUp, Updater.shared.hasNews { Image(uiImage: ToolIcon.withNews) } else { Image(systemName: isToolsUp ? "xmark" : "slider.horizontal.3") }
                        }
                    }
                }
            }
        }
        .task(id: "\(isFront)|\(ObjectIdentifier(model))|\(Locator.shared.city?.code ?? "")") {
            guard isFront else { return }
            if isMain, router.stream == .nearby { await Locator.shared.locateIfNeeded() }
            await model.loadIfNeeded()
        }
        .background { BarPress(press: press).ignoresSafeArea() }
        .onChange(of: ObjectIdentifier(model)) {
            // 换了一条流
            cancelWheel()
            showsPanel = false; showsTools = false; writes = false; readsAll = false; scrub = nil; isClean = false
        }
        .onChange(of: isFront) { _, front in
            guard !front else { return }
            cancelWheel()
            showsPanel = false; showsTools = false; writes = false; channelMenuOpen = false
        }
        .onChange(of: model.current?.id) {
            cancelWheel()
            writes = false; readsAll = false; showsTools = false; isZoomed = false; channelMenuOpen = false
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { cancelWheel(); channelMenuOpen = false } }
        .onChange(of: showsPanel) { _, on in if on { showsTools = false } else { closePanel() } }
    }

    /// body 里算好的布局量，打包传给各层子视图，避免一个巨型表达式
    private struct Layout {
        let safe: EdgeInsets
        let full: CGFloat
        let width: CGFloat
        let fold: Fold?
        let theater: Bool
        let isWide: Bool
        let isPaused: Bool
        let isLive: Bool
        let hidesBar: Bool
        let rail: CGFloat
        let side: CGFloat
        let docks: Bool
        let showsChannels: Bool
        let below: CGFloat
    }

    /// 画面层：视频页 + 底部玻璃条 + 倍速提示，带长按倍速手势
    private func stage(_ l: Layout) -> some View {
        let width = l.width, full = l.full
        return ZStack {
            pagesLayer(l)
            bottomLayer(l)
            stageBadges(l)
        }
      .animation(.smooth(duration: 0.2), value: model.pool.boost == nil)
      .sensoryFeedback(trigger: model.pool.boost != nil) { was, now in now && !was ? .impact(weight: .medium, intensity: 0.9) : nil }
      .gesture(SpeedHold(pool: model.pool, locks: $locksSpeed, width: width,
                         wheel: WheelHold(began: { wheelBegan($0, width: width, full: full) },
                                          moved: { wheelMoved($0) }, ended: wheelEnded)) {
          model.current.map { !$0.isGallery && $0.live == nil } == true && !writes
      })
      .overlay {
          if let c = wheelCenter, let post = model.current {
              RadialWheel(center: c, petals: wheelPetals(post), selected: wheelMain)
          }
      }
      .overlay {
          if let y = qualityAt, let post = model.current {
              QualityPicker(width: width, y: y, levels: [.auto] + post.qualities,
                            current: model.pool.clock.pendingQuality ?? model.pool.clock.quality,
                            pick: { model.pool.setQuality($0); withAnimation(.smooth(duration: 0.2)) { qualityAt = nil } },
                            dismiss: { withAnimation(.smooth(duration: 0.2)) { qualityAt = nil } })
                  .transition(.opacity)
          }
      }
      .animation(.smooth(duration: 0.2), value: qualityAt)
      .sensoryFeedback(.selection, trigger: wheelMain)
    }

    /// 画面和占位
    @ViewBuilder private func pagesLayer(_ l: Layout) -> some View {
        let safe = l.safe, fold = l.fold, theater = l.theater, isWide = l.isWide
        let rail = l.rail, side = l.side, docks = l.docks, showsChannels = l.showsChannels
        let below = l.below
        Color(AmbientView.base).onTapGesture { showsTools = false }
        pages(isLocked: theater) { m, isCurrent in
            let canZoom: Bool = fold == nil && !showsPanel && !writes
            let rightInset: CGFloat = (fold == nil || side == 0) ? rail : side
            let systemRight: CGFloat = (fold == nil || side == 0) ? rail : 0
            let obstruction: CGFloat = fold == nil ? 0 : below
            let dockInset: CGFloat = docks ? safe.leading + 12 + Self.sideWidth + 12 : 0
            let closesOnTap: Bool = showsTools || (fold == nil && showsPanel)
            let scrollEnabled: Bool = isWide || fold != nil || !showsPanel
            FeedPager(model: m, isFront: isCurrent && isFront, scene: scenePhase, isClean: isClean && isCurrent, canZoom: canZoom,
                      // 键盘也算在 safe.bottom 里，画面不跟着它动
                      safe: UIEdgeInsets(top: safe.top, left: safe.leading, bottom: min(safe.bottom, 40), right: rightInset),
                      // 面板直接盖在画面上，画面不动。只有半折时才分成两半，各占一边
                      systemRight: systemRight, obstruction: obstruction,
                      dock: dockInset, closesOnTap: closesOnTap,
                      isScrollEnabled: scrollEnabled,
                      onDoubleTap: doubleTapped, onTap: tapped,
                      onSpread: { withAnimation(Self.shrink) { isClean = true; showsTools = false; readsAll = false } },
                      onZoom: { on in withAnimation(Self.shrink) { isZoomed = on } },
                      onExitClean: { withAnimation(Self.shrink) { isClean = false; isZoomed = false } },
                      topGap: showsChannels ? 48 : 0)
        }
        if !model.posts.isEmpty {
            HeartLayer(hearts: hearts)
        }
        if isMain, router.stream == .nearby, Locator.shared.city == nil { CityMissing() } else { FeedPlaceholder(model: model) }
    }

    /// 文案、弹幕入口和底部玻璃条
    @ViewBuilder private func bottomLayer(_ l: Layout) -> some View {
        let safe = l.safe, full = l.full, width = l.width, theater = l.theater
        let isWide = l.isWide, isLive = l.isLive, hidesBar = l.hidesBar, rail = l.rail
        let docks = l.docks, fold = l.fold
        if fold == nil, let post = model.current {
            let box = CGSize(width: width, height: full)
            let media = FeedCell.mediaSize(post, in: box, strip: rail).width
            // 画面铺到系统栏底下时，玻璃条也跟着放宽；那一栏只占上半截
            let strip = media > box.width - rail + 1 ? 0 : rail
            VStack(spacing: 12) {
                // 面板开着、正在拖进度时让画面干净
                let hidesText = isClean || theater || docks || scrub != nil || writes || post.live != nil
                if !hidesText, !post.isGallery {
                    DanmakuSwitch(write: write).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6).padding(.bottom, -14).transition(.opacity)
                }
                if !hidesText, !post.words.isEmpty {
                    CaptionText(post: post, isOpen: readsAll, hit: $captionHit).id(post.id).padding(.horizontal, 6)
                        .padding(.trailing, !hasStrip && (width - 460) / 2 <= CornerButtons.size.width + 24 ? CornerButtons.size.width + 4 : 0).transition(.opacity)
                }
                if post.isGallery, !docks, !isClean { PageBar(clock: model.pool.clock).padding(.horizontal, 16).allowsHitTesting(false) }
                if writes {
                    DanmakuBar { try await model.pool.sendDanmaku($0) } close: { withAnimation(.smooth(duration: 0.3)) { writes = false } }
                        .transition(.blurReplace)
                } else if isWide {
                    dock(post, isOpen: docks, height: full - safe.top - 8 - Self.barBottom(safe))
                        .matchedTransitionSource(id: "panel", in: glass)
                        .transition(.blurReplace)
                } else {
                    GlassBar(post: post, model: model, isCompact: theater && !isLive, clean: clean, locksSpeed: locksSpeed, scrub: $scrub, burst: { hearts.pop(at: $0, size: 40) }) {
                        // 横着没有地方放评论
                        guard !theater || isLive else { return }
                        opened(post)
                        // 面板还没长出来，玻璃条就先淡掉
                        if post.live == nil { sheetHeight = full * Self.panelFraction }
                    }
                    .frame(width: clean?.width(post)).frame(maxWidth: .infinity)
                    .matchedTransitionSource(id: "panel", in: glass)
                    .transition(.blurReplace)
                }
            }
            .animation(.smooth(duration: 0.25), value: post.id)
            .animation(.smooth(duration: 0.2), value: scrub == nil)
                // 竖屏视频两边空着的时候，玻璃条收在画面里面
                .frame(maxWidth: barMaxWidth(isWide: isWide, docks: docks, media: media, strip: strip, boxWidth: box.width), alignment: .leading)
                .padding(.horizontal, 12)
                // 系统栏在左边时，面板要让开它；胶囊矮，碰不到
                .padding(.leading, docks ? safe.leading : 0)
                .padding(.trailing, isWide ? 0 : strip)
                .padding(.bottom, Self.barBottom(safe))
                // 宽屏放左下角，中间留给视频自带的字幕
                // 下限写 0，尺寸就只跟屏幕走。不然展开的面板比安全区高，整层会被它撑住，画面铺不到屏幕底
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: isWide ? .bottomLeading : .bottom)
                .opacity(sheetHeight > 40 || isSwiping ? 0 : 1)
                .animation(.smooth(duration: 0.2), value: sheetHeight > 40 || isSwiping)
                .opacity(hidesBar ? 0 : 1)
                .animation(.smooth(duration: 0.35), value: hidesBar)
        }
    }

    private func barMaxWidth(isWide: Bool, docks: Bool, media: CGFloat, strip: CGFloat, boxWidth: CGFloat) -> CGFloat {
        if isWide { return docks ? Self.sideWidth : 340 }
        return barWidth(media, in: boxWidth - strip)
    }

    /// 图集进度和倍速小胶囊
    @ViewBuilder private func stageBadges(_ l: Layout) -> some View {
        let safe = l.safe, fold = l.fold, theater = l.theater, hidesBar = l.hidesBar
        let side = l.side, docks = l.docks, below = l.below
        if fold != nil || below > 40 || docks, model.current?.isGallery == true {
            PageBar(clock: model.pool.clock).frame(maxWidth: 240).padding(.horizontal, 24)
                .padding(.leading, docks ? Self.sideWidth + 12 + safe.leading : 0)
                .padding(.trailing, fold == nil ? safe.trailing : side)
                // 当书拿时底下还有进度条，让到它上面
                .padding(.bottom, badgeBottom(below: below, docks: docks, safe: safe))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
        // 横屏控制条隐藏时，长按倍速只剩一颗小胶囊
        if theater, hidesBar, let b = model.pool.boost {
            SpeedLabel(speed: b, locks: false).padding(.horizontal, 14).frame(height: 36).glassEffect(.clear, in: .capsule)
                .padding(.top, safe.top + 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .transition(.opacity)
        }
        // 玻璃条被面板盖住的时候，倍速提示浮在画面上
        if let b = model.pool.boost, below > 40 || docks {
            SpeedLabel(speed: b, locks: locksSpeed).padding(.horizontal, 18).frame(height: 44).glassEffect(.clear, in: .capsule)
                .padding(.top, safe.top + 12).padding(.trailing, safe.trailing)
                .frame(maxHeight: .infinity, alignment: .top)
                .transition(.opacity)
        }
    }

    private func badgeBottom(below: CGFloat, docks: Bool, safe: EdgeInsets) -> CGFloat {
        if below > 40 { return below + 12 }
        return docks ? Self.barBottom(safe) : Self.barBottom(safe) + 56
    }

    /// 半折时另一半的面板和控制
    @ViewBuilder private func foldLayer(_ l: Layout) -> some View {
        let safe = l.safe, width = l.width, fold = l.fold
        if let fold, let post = model.current {
          let deckBottom: CGFloat = max(min(safe.bottom, 40) - 12, 12)
          deck(post, in: fold.second, trailing: fold.isTabletop ? 0 : safe.trailing, holdsControls: fold.isTabletop,
               bottom: deckBottom)
              // 工具条开着时，点评论这边也是先收起它
              .overlay { if showsTools { Color.clear.contentShape(.rect).onTapGesture { showsTools = false } } }
          if !fold.isTabletop {
              // 当书拿：进度和前后翻放左页底下，和右页的输入框在一条线上。作者和文案右页里有，这里不重复
              controls(post).padding(.horizontal, 16)
                  .padding(.bottom, Self.barBottom(safe))
                  .frame(width: fold.first.width, height: fold.first.height, alignment: .bottom)
                  .position(x: fold.first.midX, y: fold.first.midY)
                  .transition(.opacity)
          }
      }
    }

    /// 顶部频道栏/搜索，或频道切换提示
    @ViewBuilder private func topLayer(_ l: Layout) -> some View {
        let safe = l.safe, width = l.width, theater = l.theater, showsChannels = l.showsChannels
      if showsChannels {
          HStack(alignment: .top, spacing: 10) {
              ChannelBar(expanded: $channelMenuOpen, isSwiping: isSwiping)
                  .background { if channelMenuOpen { channelMenuObserver } }
                  .onDisappear { channelMenuOpen = false }
              Spacer(minLength: 8)
              Button { router.open(.search) } label: {
                  Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                      .frame(width: 40, height: 40).contentShape(.circle)
                      .glassEffect(.clear, in: .circle)
              }
              .buttonStyle(.plain)
              .accessibilityLabel("搜索")
          }
          .padding(.horizontal, 14)
          .padding(.top, safe.top + 2)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      } else if isMain, !theater {
          StreamFlash(stream: router.stream, isSwiping: isSwiping)
              .position(x: (width - safe.trailing + safe.leading) / 2, y: press.barY)
      }
    }

    /// 右下角工具按钮和它上方的横屏按钮
    @ViewBuilder private func cornerLayer(_ l: Layout) -> some View {
        let safe = l.safe, full = l.full, width = l.width, fold = l.fold, theater = l.theater
        if !hasStrip, !isClean, !theater {
          // 胶囊旁边放得下就和它齐平，放不下就在它上面；桌面那样立着时在上半屏的画面角上
          let isBeside = (width - 460) / 2 > CornerButtons.size.width + 24
          let bottom = fold.map { $0.first.maxY - 20 } ?? full - Self.barBottom(safe) - (isBeside ? 0 : 62 + 12)
          // 长按拖到的位置（记住的 + 正在拖的），收在屏幕里
          let baseX: CGFloat = width - (isBeside ? 20 : 12) - CornerButtons.size.width / 2
          let rawX: CGFloat = baseX + CGFloat(toolDX) + press.drag.width
          let cx: CGFloat = min(max(rawX, 35), width - 35)
          let baseY: CGFloat = bottom - CornerButtons.size.height / 2
          let rawY: CGFloat = baseY + CGFloat(toolDY) + press.drag.height
          let cy: CGFloat = min(max(rawY, 70), full - 70)
          CornerButtons(press: press, isOpen: isToolsUp, badge: router.allUnread,
                        isShown: sheetHeight <= 40 && !writes && scrub == nil)
              .position(x: cx, y: cy)
          // 横屏按钮在工具条上方；工具条展开时隐藏
          let entryOK: Bool = isWideVideo && Orientation.shared.isSlab && !isToolsUp
          let entryOK2: Bool = !showsPanel && !writes && sheetHeight <= 40
          if entryOK, entryOK2 {
              theaterEntry.position(x: cx, y: cy - CornerButtons.size.height / 2 - 32)
          }
      }
    }

    /// 气泡工具条、侧栏横屏入口、全屏退出
    @ViewBuilder private func toolsLayer(_ l: Layout) -> some View {
        let safe = l.safe, full = l.full, width = l.width, theater = l.theater
        let isWide = l.isWide, isPaused = l.isPaused, isLive = l.isLive
        let toolsRoom: CGFloat = hasStrip ? full - press.center.y - (isWide ? 0 : Self.barBottom(safe) + 54 - 10) : press.center.y
        let clampedCenterX: CGFloat = min(max(press.center.x, 122), max(width - 122, 122))
        let edgeShift: CGFloat = clampedCenterX - press.center.x
        WatchTools(model: model, isMain: isMain, press: press, namesOnRight: press.center.x < width / 2,
                 room: toolsRoom, opensUp: !hasStrip,
                 edgeShift: edgeShift, isOpen: $showsTools) { up in
          isToolsUp = up
          // 从底下长上来的面板会盖住工具条；停在旁边的不碍事
          if up, !isWide { showsPanel = false }
      }
      .position(x: press.center.x + (hasStrip ? CGFloat(toolDX) + press.drag.width : 0),
                y: press.center.y + (hasStrip ? CGFloat(toolDY) + press.drag.height : 0))
      // 单独进来看的横屏视频：右上角放全屏入口（主流那条在频道栏旁边）
      let stripEntryA: Bool = hasStrip && isWideVideo && Orientation.shared.isSlab && !theater
      let stripEntryB: Bool = !isClean && !isToolsUp && !showsPanel && !writes && sheetHeight <= 40
      if stripEntryA, stripEntryB {
          theaterEntry
              .padding(.trailing, 14).padding(.top, safe.top + 2)
              .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
              .transition(.opacity)
      }
      // 全屏看时的退出，和底下那一条一起进出
      if theater {
          Button { Orientation.shared.turn(landscape: false) } label: {
              Image(systemName: "chevron.down")
                  .font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                  .frame(width: 44, height: 44).contentShape(.circle)
                  .glassEffect(.clear, in: .circle)
          }
          .buttonStyle(.plain).accessibilityLabel("退出全屏")
          .opacity(exitShown(isPaused: isPaused, isLive: isLive) ? 1 : 0)
          .animation(.smooth(duration: 0.35), value: exitShown(isPaused: isPaused, isLive: isLive))
          .position(x: safe.leading + 12 + 22, y: safe.top + 12 + 22)
      }
    }

    private func exitShown(isPaused: Bool, isLive: Bool) -> Bool {
        !isClean && (isPaused || isLive || theaterControls)
    }

    /// 菜单展开时才观察播放和互动变化。键盘、辅助功能也能触发这些操作。
    private var channelMenuObserver: some View {
        let r = model.current.map { Reactions.of($0) }
        let dismiss = { channelMenuOpen = false }
        return ChannelMenuTouchObserver(onDismiss: dismiss)
            .onChange(of: [showsTools, isSwiping, isZoomed, readsAll, router.showsLogin, model.pool.clock.isPaused], dismiss)
            .onChange(of: [r?.isLiked, r?.isCollected, r?.isFollowed], dismiss)
            .onChange(of: r?.pokes, dismiss)
            .onChange(of: [model.pool.rate, model.pool.boost], dismiss)
            .onChange(of: scrub, dismiss)
            .onChange(of: [model.index, router.path.count], dismiss)
            .onChange(of: router.stream, dismiss)
            .onChange(of: Locator.shared.city?.code, dismiss)
            .transition(.identity)
    }

    /// 主要的四条流横着排，一次划一条；别的地方点进来的就这一条
    @ViewBuilder private func pages(isLocked: Bool, @ViewBuilder _ page: @escaping (FeedModel, Bool) -> some View) -> some View {
        if isMain {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(StreamOrder.shared.shown, id: \.self) { s in
                        let m = router.model(s)
                        ZStack {
                            Color(AmbientView.base).onTapGesture { showsTools = false }
                            if !m.posts.isEmpty { page(m, s == router.stream) } else if s != router.stream { ProgressView().controlSize(.large) }
                        }
                        .containerRelativeFrame([.horizontal, .vertical])
                        // 露出来就先拉好。还不知道在哪个城市的不在这里问
                        .task { if s != .nearby || Locator.shared.city != nil { await m.loadIfNeeded() } }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: Binding(get: { router.stream }, set: { if let s = $0, isFront { router.stream = s } }))
            .scrollIndicators(.hidden)
            .scrollDisabled(scrollLocked(isLocked: isLocked))
            .onScrollPhaseChange { old, phase, at in
                isSwiping = phase == .interacting || phase == .decelerating
                // 已经在最前面了还往右拉：回首页
                if old == .interacting, phase != .interacting, at.geometry.contentOffset.x < -44 { router.back() }
            }
        } else if !model.posts.isEmpty {
            page(model, true)
        }
    }

    private func scrollLocked(isLocked: Bool) -> Bool {
        let a: Bool = showsPanel || writes || showsTools
        let b: Bool = isClean || isLocked || router.stream == .recommended
        return a || b
    }

    private static let shrink = Animation.spring(duration: 0.36, bounce: 0.14)
    private var clean: GlassBar.Clean? {
        guard isClean else { return nil }
        return .init(isZoomed: isZoomed) { withAnimation(Self.shrink) { isClean = false } } restore: { model.onUnzoom?() }
    }

    /// 宽屏上的胶囊和评论面板是同一块玻璃：点一下从原地往上长，收起来又缩回胶囊。
    /// 里面的东西贴着上沿走，头像和名字从胶囊里一路升到面板顶上
    private func dock(_ post: Post, isOpen: Bool, height: CGFloat) -> some View {
        let closedWidth: CGFloat = clean?.width(post) ?? 340
        let width: CGFloat = isOpen ? Self.sideWidth : closedWidth
        let shape = RoundedRectangle(cornerRadius: isOpen ? 32 : 27, style: .continuous)
        let dockHeight: CGFloat = isOpen ? height : (isClean ? 44 : 62)
        return ZStack(alignment: .topLeading) {
            if isOpen {
                // 一开始就按最终大小排好，长的过程里不重排
                PostPanel(post: post, model: model, isDocked: true) { withAnimation(.smooth(duration: 0.4)) { showsPanel = false } }
                    .id(post.id)
                    .frame(width: Self.sideWidth, height: height)
                    .transition(.opacity)
            } else {
                GlassBar(post: post, model: model, clean: clean, hasGlass: false, locksSpeed: locksSpeed, scrub: $scrub, burst: { hearts.pop(at: $0, size: 40) }) { opened(post) }
                    .frame(width: width)
                    .transition(.opacity)
            }
        }
        .frame(width: width, height: dockHeight, alignment: .topLeading)
        .clipShape(shape)
        .glassEffect(isOpen ? .regular : .clear, in: shape)
    }

    /// 半折时的另一半：上面一条进度和前后翻，下面是作品详情和评论。直接写在底色上，不再套卡片
    private func deck(_ post: Post, in area: CGRect, trailing: CGFloat, holdsControls: Bool, bottom: CGFloat) -> some View {
        VStack(spacing: 0) {
            if holdsControls { controls(post).padding(.horizontal, 16).padding(.top, 14) }
            PostPanel(post: post, model: model, isDocked: true, bottomGap: bottom) {}
                .id(post.id)
        }
        .padding(.trailing, trailing)
        .frame(width: area.width, height: area.height)
        .position(x: area.midX, y: area.midY)
        .transition(.opacity)
    }

    /// 半折时的进度和前后翻
    private func controls(_ post: Post) -> some View {
        HStack(spacing: 10) {
            if writes {
                DanmakuBar { try await model.pool.sendDanmaku($0) } close: { withAnimation(.smooth(duration: 0.3)) { writes = false } }
            } else {
                if !post.isGallery, post.live == nil { DanmakuSwitch(write: write).padding(.trailing, -20) }
                GlassBar(post: post, model: model, isCompact: true, locksSpeed: locksSpeed, scrub: $scrub) {}
                step("上一条", "chevron.up", -1).disabled(model.index == 0)
                step("下一条", "chevron.down", 1)
            }
        }
    }

    private func step(_ name: String, _ symbol: String, _ by: Int) -> some View {
        Button(name, systemImage: symbol) { model.onStep?(by) }
            .labelStyle(.iconOnly).font(.system(size: 16, weight: .semibold)).buttonStyle(.plain)
            .frame(width: 44, height: 44).contentShape(.circle)
            .glassEffect(.clear, in: .circle)
    }

    /// 画面差不多和屏幕一样宽时，左右边跟画面对齐；画面窄就收在它里面
    private func barWidth(_ media: CGFloat, in stage: CGFloat) -> CGFloat {
        if media > stage - 60 { return 460 }
        let inner: CGFloat = min(max(media - 24, 300), 460)
        return inner
    }

    // MARK: 轮盘

    /// 轮盘上的四颗：清晰度（点一下切下一档）、听抖音、保存、不感兴趣
    private func wheelPetals(_ post: Post) -> [WheelPetal] {
        let tools = PostTools(post: post, model: model, client: client, router: router)
        let q = model.pool.clock.pendingQuality ?? model.pool.clock.quality
        return [
            // 清晰度松手后单独弹档位（见 wheelEnded），这里不直接动作
            WheelPetal(icon: "sparkles.tv", title: "清晰度", value: q.title, run: {}),
            WheelPetal(icon: "headphones", title: "听抖音") { isMain ? router.listen(router.stream) : router.listen(model) },
            WheelPetal(icon: "square.and.arrow.down", title: "保存", run: tools.save),
            WheelPetal(icon: "hand.thumbsdown", title: "不感兴趣", run: tools.dislike),
        ]
    }

    private func wheelBegan(_ p: CGPoint, width: CGFloat, full: CGFloat) {
        let wheelOK: Bool = !isClean && !showsPanel
        guard wheelOK, let post = model.current, !post.isGallery, post.live == nil else { return }
        // 圆心收一收，让四颗都落在屏幕里
        let edge = VideoWheel.radius + 70
        wheelPostID = post.id
        let centerX: CGFloat = min(max(p.x, edge), width - edge)
        let centerY: CGFloat = min(max(p.y, edge), full - edge)
        wheelCenter = CGPoint(x: centerX, y: centerY)
        wheelMain = nil
    }

    private func wheelMoved(_ p: CGPoint) {
        guard let c = wheelCenter else { return }
        wheelMain = VideoWheel.pick(center: c, finger: p)
    }

    private func cancelWheel() {
        wheelCenter = nil
        wheelMain = nil
        wheelPostID = nil
        qualityAt = nil
    }

    private func wheelEnded(_ committed: Bool) {
        let center = wheelCenter, m = wheelMain
        let postID = wheelPostID
        cancelWheel()
        let endOK: Bool = committed && isFront && scenePhase == .active
        guard endOK, let post = model.current, post.id == postID, let m else { return }
        // 清晰度：松手后弹档位条让你选；其余直接执行
        if m == 0, !post.qualities.isEmpty {
            withAnimation(.smooth(duration: 0.2)) { qualityAt = center?.y }
            return
        }
        let petals = wheelPetals(post)
        if petals.indices.contains(m) { petals[m].run() }
    }

    private func closePanel() {
        isClosing = true
        sheetHeight = 0
    }

    private func opened(_ post: Post) {
        isClosing = false
        if let room = post.live { router.open(.live(room, "panel", glass)) } else { withAnimation(.smooth(duration: 0.4)) { showsPanel = true } }
    }

    /// 面板收起来，玻璃条变成输入框
    private func write() {
        guard client.session == .signedIn else { router.showsLogin = true; return }
        DanmakuSettings.shared.isOn = true
        client.composeBegan()
        showsPanel = false
        withAnimation(.smooth(duration: 0.3)) { writes = true }
    }

    private func tapped(_ post: Post, at point: CGPoint) -> Bool {
        if showsTools { showsTools = false; return true }
        // 横屏单击只切换控制条，3 秒自动隐藏，不暂停
        if isTheater {
            withAnimation(.smooth(duration: 0.3)) { theaterControls.toggle() }
            hideControls?.cancel()
            if theaterControls {
                hideControls = Task {
                    try? await Task.sleep(for: .seconds(3))
                    if !Task.isCancelled { withAnimation(.smooth(duration: 0.35)) { theaterControls = false } }
                }
            }
            return true
        }
        if isClean { return false }
        if writes { withAnimation(.smooth(duration: 0.3)) { writes = false }; return true }
        if showsPanel { withAnimation(.smooth(duration: 0.4)) { showsPanel = false }; return true }
        if let room = post.live { router.open(.live(room, "panel", glass)); return true }
        if captionHit.contains(point) { withAnimation(.smooth(duration: 0.3)) { readsAll.toggle() }; return true }
        return false
    }

    /// 双击：竖屏开评论区，横屏暂停/继续
    private func doubleTapped(_ post: Post, at point: CGPoint) {
        if isTheater { model.pool.togglePause(); return }
        if showsTools { showsTools = false }
        opened(post)
        if post.live == nil { sheetHeight = 0 }
    }

    /// 「全屏观看」：频道栏旁边和单独看时共用
    private var theaterEntry: some View {
        Button { showsTools = false; Orientation.shared.turn(landscape: true) } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40).contentShape(.circle)
                .glassEffect(.clear, in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("全屏观看")
    }
}

/// 系统面板开始关的那一刻就通知，SwiftUI 的 isPresented 要等关完才变
private struct SheetClosing: UIViewControllerRepresentable {
    let action: () -> Void
    func makeUIViewController(context: Context) -> Probe { Probe() }
    func updateUIViewController(_ vc: Probe, context: Context) { vc.action = action }

    final class Probe: UIViewController {
        var action: (() -> Void)?
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard let c = transitionCoordinator, c.isInteractive else { fire(); return }
            // 手指还按着时先不算，松手并且确定要关才通知
            c.notifyWhenInteractionChanges { [weak self] ctx in if !ctx.isCancelled { self?.fire() } }
        }
        /// 这个回调里系统关着动画，下一轮再动
        private func fire() { DispatchQueue.main.async { [action] in action?() } }
    }
}
