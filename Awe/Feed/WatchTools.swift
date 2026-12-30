// SPDX-License-Identifier: GPL-3.0-only
import AweCore
import SwiftUI

/// 看视频时角上那颗按钮里的工具：搜索，和这条作品的播放设置
struct WatchTools: View {
    let model: FeedModel
    /// 四条主要的流：没有返回键，回首页和「我」放在这里
    let isMain: Bool
    let press: ToolPress
    let namesOnRight: Bool
    let room: CGFloat
    let opensUp: Bool
    var edgeShift: CGFloat = 0
    @Binding var isOpen: Bool
    let onShow: (Bool) -> Void
    @Environment(AweClient.self) private var client
    @Environment(Router.self) private var router

    var body: some View { ToolStrip(items: items, press: press, namesOnRight: namesOnRight, room: room, opensUp: opensUp, edgeShift: edgeShift, isOpen: $isOpen, onShow: onShow) }

    private var items: [ToolItem] {
        // 私信移进工具条，替换原来的搜索（搜索在顶部频道栏）
        let messages = ToolItem(title: "私信", symbol: "bubble.left.and.bubble.right", hasNews: router.allUnread > 0, action: .run { router.open(.messages) })
        let home = ToolItem(title: "首页", symbol: "square.grid.2x2", action: .run(router.back))
        let back = ToolItem(title: "返回", symbol: "chevron.backward", action: .run(router.back))
        let settings = ToolItem(title: "设置", symbol: "gearshape", action: .run { router.open(.settings) })
        let me = ToolItem(title: "我", symbol: "person", action: .run { router.open(.me) })
        // 数据流没有下拉刷新，换一批放这里
        let refresh = ToolItem(title: "刷新", symbol: "arrow.clockwise", action: .run { Task { await model.reload() } })
        let head = isMain ? [refresh, home, me, messages] : [back, messages]
        guard let post = model.current, post.live == nil else { return head + [settings] }

        // 评论区原来的「更多」移进工具条：清晰度、倍速、保存、不感兴趣
        let tools = PostTools(post: post, model: model, client: client, router: router)
        let more = ToolItem(title: "更多", symbol: "ellipsis", action: .menu { moreMenu(post, tools) })
        return head + [more, settings]
    }

    private func moreMenu(_ post: Post, _ tools: PostTools) -> [UIMenuElement] {
        var out: [UIMenuElement] = []
        if !post.isGallery {
            if !post.qualities.isEmpty {
                let current = model.pool.clock.pendingQuality ?? model.pool.clock.quality
                out.append(UIMenu(title: "清晰度", image: UIImage(systemName: "sparkles.tv"), options: .singleSelection, children: ([.auto] + post.qualities).map { q in
                    UIAction(title: q.title, state: q == current ? .on : .off) { [model] _ in model.pool.setQuality(q) }
                }))
            }
            out.append(UIMenu(title: "倍速", image: UIImage(systemName: "gauge.with.dots.needle.67percent"), options: .singleSelection, children: tools.rates.map { r in
                UIAction(title: r == 1 ? "正常" : r.speed, state: r == model.pool.rate ? .on : .off) { [model] _ in model.pool.rate = r }
            }))
        }
        out.append(UIAction(title: "保存到相册", image: UIImage(systemName: "square.and.arrow.down")) { _ in tools.save() })
        out.append(UIAction(title: "不感兴趣", image: UIImage(systemName: "hand.thumbsdown")) { _ in tools.dislike() })
        return out
    }
}

/// 对一条作品能做的事，工具条和面板里的「更多」共用
@MainActor
struct PostTools {
    let post: Post
    let model: FeedModel
    let client: AweClient
    let router: Router

    /// 长按锁定的速度不一定在这几档里，也要列出来
    var rates: [Float] { Set([0.5, 0.75, 1, 1.25, 1.5, 2, 3, model.pool.rate]).sorted() }

    func save() {
        router.say("正在保存")
        Task {
            do { try await PhotoSaver.save(post); router.say("已保存到相册") } catch { router.handle(error) }
        }
    }

    func dislike() {
        guard client.session == .signedIn else { router.showsLogin = true; return }
        model.remove(post)
        Task { do { try await client.notInterested(post); router.say("将减少推荐此类内容") } catch { router.handle(error) } }
    }
}
