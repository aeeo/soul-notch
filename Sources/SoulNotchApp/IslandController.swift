import AppKit
import SoulNotchCore

/// 刘海下的灵动岛：鼠标停在刘海上时，从刘海下缘的小尖处向下展开成一块浮动小窗，
/// 用**一行**图标 + 名称列出被藏起来的项；点其中一项就收起并触发它自己的菜单。
/// 没有搜索、没有多列；一行末尾固定一个「设置」入口；放不下的名称会截断。
final class IslandController: NSObject {
    private let demoMode: Bool
    private let demoMany: Bool
    private let demoSlow: Bool
    /// 实时读偏好，不缓存：改悬停参数/最大宽度后下一次轮询或重排就生效。
    private let preferences: Preferences
    private let panel = IslandPanel()
    /// 容器托管岛底与 genie 切片层；命中判定仍只查岛底。
    private let container = NSView()
    private let background = IslandBackground()
    private let scroll = NSScrollView()
    private let rowContainer = NSView()
    private let stack = NSStackView()

    private var chips: [ItemChipView] = []
    private var hiddenItems: [MenuBarItem] = []
    private var scanning = false
    private var expanded = false
    private var animating = false
    private var contentWidth: CGFloat = 0
    private var pendingRelayout = false
    /// 一次展开只允许触发一次条目动作，避免 sendEvent 与全局监听重复发 AXPress。
    private var activatedThisPresentation = false

    /// 点击失败时原位显示的提示；不重扫整行、不重新展开岛，3 秒后自动收起。
    let failureButton = NSButton(title: "", target: nil, action: nil)
    private var failedRaw: RawItem?
    private var failedName = ""
    private var failureRetried = false
    private var failureTimer: Timer?
    /// 注入点只为测试：默认仍是 AXWalker 的一次 AXPress。
    private let press: (RawItem) -> PressOutcome?
    /// nil 表示同步执行（测试）；生产环境用后台队列，避免阻塞主线程。
    private let pressQueue: DispatchQueue?

    private var pointerSeenInside = false
    private var pendingCollapse = false
    private var suppressDwellUntilExit = false

    private var pollTimer: Timer?
    private var dwellTimer: Timer?
    private var collapseTimer: Timer?
    private var outsideMonitor: Any?
    private var globalKeyMonitor: Any?

    private var notchRects: [CGRect] = []

    private let scanQueue = DispatchQueue(label: "io.github.aeeo.SoulNotch.scan", qos: .userInitiated)
    private(set) var layoutSummary = ""

    init(
        demoMode: Bool = false,
        demoMany: Bool = false,
        demoSlow: Bool = false,
        preferences: Preferences = .shared,
        press: @escaping (RawItem) -> PressOutcome? = { AXWalker.press(item: $0) },
        pressQueue: DispatchQueue? = DispatchQueue.global(qos: .userInitiated),
        startBackground: Bool = true
    ) {
        self.demoMode = demoMode
        self.demoMany = demoMany
        self.demoSlow = demoSlow
        self.preferences = preferences
        self.press = press
        self.pressQueue = pressQueue
        super.init()
        buildUI()
        if startBackground {
            startPolling()
            installOutsideClickMonitor()
            installKeyMonitor()
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        // selector 型观察：deinit 里的 removeObserver(self) 一并覆盖，不需要单独注销闭包 token。
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(preferencesChanged),
            name: Preferences.didChangeNotification,
            object: preferences
        )
        if startBackground {
            refreshGeometry()
            refresh()
        }
    }

    deinit {
        pollTimer?.invalidate()
        dwellTimer?.invalidate()
        collapseTimer?.invalidate()
        failureTimer?.invalidate()
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        if let globalKeyMonitor { NSEvent.removeMonitor(globalKeyMonitor) }
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - 对外

    var isExpanded: Bool { expanded }

    func toggle() {
        if expanded { collapse() } else { expand() }
    }

    func expand() {
        guard !expanded, !animating else { return }
        animating = true
        expanded = true
        pointerSeenInside = false
        pendingCollapse = false
        suppressDwellUntilExit = false
        activatedThisPresentation = false
        clearFailure()

        rebuildChips()
        guard let screen = currentScreen() else {
            expanded = false
            animating = false
            return
        }

        let target = expandedFrame(on: screen, contentWidth: contentWidth)
        layoutStackIfNeeded(panelWidth: target.width)
        container.layoutSubtreeIfNeeded()
        panel.setFrame(target, display: false)
        panel.alphaValue = 1
        background.alphaValue = 1
        container.layoutSubtreeIfNeeded()
        background.displayIfNeeded()

        let duration = MainActor.assumeIsolated { MotionPolicy.system.expansionDuration }
        if duration > 0,
           let snapshot = snapshotImage(),
           let slide = GenieSlideView(snapshot: snapshot, size: container.bounds.size) {
            // 切片层先就位、岛底再隐藏，最后才 orderFront：第一帧就是收在锚点的小缝。
            container.addSubview(slide)
            background.alphaValue = 0
            panel.orderFrontRegardless()
            installOutsideClickMonitor()
            GeniePlayer(slideView: slide, appearing: true, duration: duration) { [weak self] in
                guard let self else { return }
                self.background.alphaValue = 1
                self.finishExpand()
            }.start()
        } else {
            panel.orderFrontRegardless()
            installOutsideClickMonitor()
            finishExpand()
        }

        layoutSummary = "expand screen=\(screen.name) target=\(target) chips=\(chips.count) genie"
        refresh()
    }

    /// genie 结束后的收尾：恢复内容、处理动画期间排队的重排与收起。
    private func finishExpand() {
        animating = false
        if pendingRelayout {
            pendingRelayout = false
            relayoutExpanded(animated: true)
        }
        if pendingCollapse {
            pendingCollapse = false
            collapse()
        }
    }

    func collapse() {
        guard expanded else { return }
        if animating {
            pendingCollapse = true
            return
        }
        animating = true
        suppressDwellUntilExit = true
        collapseTimer?.invalidate()
        collapseTimer = nil

        container.layoutSubtreeIfNeeded()
        background.displayIfNeeded()

        let duration = MainActor.assumeIsolated { MotionPolicy.system.collapseDuration }
        if duration > 0,
           let snapshot = snapshotImage(),
           let slide = GenieSlideView(snapshot: snapshot, size: container.bounds.size) {
            container.addSubview(slide)
            background.alphaValue = 0
            GeniePlayer(slideView: slide, appearing: false, duration: duration) { [weak self] in
                self?.finishCollapse()
            }.start()
            layoutSummary = "collapse genie"
        } else {
            finishCollapse()
            layoutSummary = "collapse instant"
        }
    }

    private func finishCollapse() {
        panel.orderOut(nil)
        panel.alphaValue = 1
        background.alphaValue = 0
        expanded = false
        animating = false
        pointerSeenInside = false
        pendingCollapse = false
        pendingRelayout = false
        activatedThisPresentation = false
        clearFailure()
    }

    /// 岛底当前这一帧的截图（含 mask 形状与透明圆角），给 genie 切片用。
    private func snapshotImage() -> NSImage? {
        let bounds = background.bounds
        guard bounds.width > 1, bounds.height > 1,
              let rep = background.bitmapImageRepForCachingDisplay(in: bounds)
        else { return nil }
        background.cacheDisplay(in: bounds, to: rep)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
        return image
    }

    func snapshot(to path: String) {
        container.displayIfNeeded()
        guard let view = panel.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: URL(fileURLWithPath: path))
        print("snapshot \(path) frame=\(panel.frame) chips=\(chips.count) \(layoutSummary)")
    }

    // MARK: - 扫描与内容

    private func refresh() {
        guard !scanning else { return }
        scanning = true
        if hiddenItems.isEmpty { rebuildChips() }

        let screens = ScreenGeometry.current()
        let space = AXSpace.current()
        let demo = demoMode
        let many = demoMany
        let slow = demoSlow
        scanQueue.async { [weak self] in
            if slow { Thread.sleep(forTimeInterval: 0.6) }
            let result: ScanResult
            if demo {
                result = many
                    ? DemoData.manyHidden(screens: screens)
                    : DemoData.scan(screens: screens)
            } else {
                result = Scanner.scan(screens: screens, space: space)
            }
            DispatchQueue.main.async {
                self?.apply(result)
            }
        }
    }

    private func apply(_ result: ScanResult) {
        scanning = false
        hiddenItems = Classifier.displayOrder(result.items.filter { !$0.isReachable && !$0.raw.isPlaceholder })
        rebuildChips()
        if expanded {
            if animating {
                // 展开动画还没结束就换内容：等动画完成后按新宽度重排，别让新的一行被旧窗口裁掉。
                pendingRelayout = true
            } else {
                relayoutExpanded(animated: true)
            }
        }
        DebugLog.write("scan hidden=\(hiddenItems.count) chips=\(chips.count)")
    }

    /// 按当前 chips 重新算内容宽度与展开 frame；展开态会带一个短动画。
    private func relayoutExpanded(animated: Bool) {
        guard expanded, let screen = currentScreen() else { return }
        let target = expandedFrame(on: screen, contentWidth: contentWidth)
        layoutStackIfNeeded(panelWidth: target.width)
        let duration = MainActor.assumeIsolated { MotionPolicy.system.relayoutDuration }
        if animated, duration > 0 {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(target, display: true)
            }
        } else {
            panel.setFrame(target, display: true)
        }
    }

    private func rebuildChips() {
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        chips.removeAll()

        let trusted = demoMode || AXWalker.isTrusted()

        if !trusted {
            addChip(
                title: "点此开启辅助功能",
                image: symbol("lock.shield"),
                tint: .systemOrange
            ) { [weak self] in self?.openAccessibilitySettings() }
        } else if hiddenItems.isEmpty {
            addChip(
                title: scanning ? "正在读取…" : "没有藏起来的图标",
                image: symbol(scanning ? "hourglass" : "checkmark.circle"),
                tint: .secondaryLabelColor
            ) { [weak self] in self?.collapse() }
        } else {
            for item in hiddenItems {
                let tint: NSColor = item.isPressable ? .labelColor : .secondaryLabelColor
                addChip(title: item.displayName, image: ItemIcon.image(for: item), tint: tint) {
                    [weak self] in self?.open(item)
                }
            }
        }

        // 设置入口固定排在最后一项：每次 rebuild 都会清空重加，不随扫描结果消失。
        addChip(
            title: "设置",
            image: symbol("gearshape"),
            tint: .secondaryLabelColor,
            help: "打开设置窗口"
        ) { [weak self] in self?.openSettings() }

        contentWidth = stack.fittingSize.width
        stack.needsLayout = true
        background.layoutSubtreeIfNeeded()
    }

    private func addChip(
        title: String,
        image: NSImage,
        tint: NSColor,
        help: String = "打开它的菜单",
        action: (() -> Void)?
    ) {
        let chip = ItemChipView(title: title, image: image, tint: tint, help: help)
        chip.onOpen = action
        chips.append(chip)
        stack.addArrangedSubview(chip)
    }

    private func symbol(_ name: String) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage()
    }

    private func layoutStackIfNeeded(panelWidth: CGFloat? = nil) {
        let width = max((panelWidth ?? panel.frame.width) - 28, contentWidth + 28)
        rowContainer.frame = NSRect(x: 0, y: 0, width: width, height: IslandLayout.rowHeight)
        stack.needsLayout = true
        rowContainer.layoutSubtreeIfNeeded()
        scroll.documentView = rowContainer
        scroll.contentView.scroll(to: .zero)
    }

    // MARK: - 布局

    private func currentScreen() -> ScreenGeometry? {
        let screens = ScreenGeometry.current()
        let mouse = NSEvent.mouseLocation
        return screens.first { $0.frame.contains(mouse) }
            ?? screens.first(where: \.hasNotch)
            ?? screens.first
    }

    /// 展开态：挂刘海下缘的浮动小窗，宽度按内容算、上限为屏幕宽度的偏好比例（默认 86%）。
    private func expandedFrame(on screen: ScreenGeometry, contentWidth: CGFloat) -> NSRect {
        IslandLayout.expandedFrame(
            on: screen,
            contentWidth: contentWidth,
            maxWidthRatio: preferences.maxWidthRatio
        )
    }

    // MARK: - UI

    private func buildUI() {
        container.wantsLayer = true
        panel.contentView = container
        background.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(background)
        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            background.topAnchor.constraint(equalTo: container.topAnchor),
            background.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(stack)

        // 一行放不下时横向滚动，保证所有被藏项都还在同一行里。
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        // 不显示滚动条：overlay 滚动条会在每次重排/展开时闪一下。
        // 横向滚动仍可用触控板或滚轮，一行放不下时不会换行。
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.horizontalScrollElasticity = .allowed
        scroll.verticalScrollElasticity = .none
        background.addSubview(scroll)

        rowContainer.frame = NSRect(x: 0, y: 0, width: 320, height: IslandLayout.rowHeight)
        stack.translatesAutoresizingMaskIntoConstraints = false
        rowContainer.addSubview(stack)
        scroll.documentView = rowContainer

        let top = scroll.topAnchor.constraint(
            equalTo: background.topAnchor,
            constant: IslandLayout.contentTop
        )
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            scroll.heightAnchor.constraint(equalToConstant: IslandLayout.rowHeight),
            top,
            stack.centerXAnchor.constraint(equalTo: rowContainer.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: rowContainer.centerYAnchor),
            stack.heightAnchor.constraint(equalToConstant: IslandLayout.rowHeight),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: rowContainer.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: rowContainer.trailingAnchor, constant: -14),
        ])

        // 失败提示与图标行同一位置：正常时隐藏，失败时替换整行。
        failureButton.isBordered = false
        failureButton.font = .systemFont(ofSize: 11, weight: .medium)
        failureButton.contentTintColor = .secondaryLabelColor
        failureButton.target = self
        failureButton.action = #selector(retryFailed)
        failureButton.isHidden = true
        failureButton.translatesAutoresizingMaskIntoConstraints = false
        failureButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        failureButton.cell?.lineBreakMode = .byTruncatingTail
        failureButton.cell?.wraps = false
        background.addSubview(failureButton)
        NSLayoutConstraint.activate([
            failureButton.centerXAnchor.constraint(equalTo: background.centerXAnchor),
            failureButton.centerYAnchor.constraint(equalTo: background.centerYAnchor),
            failureButton.leadingAnchor.constraint(greaterThanOrEqualTo: background.leadingAnchor, constant: 10),
            failureButton.trailingAnchor.constraint(lessThanOrEqualTo: background.trailingAnchor, constant: -10),
        ])

        panel.onFirstMouseDown = { [weak self] point in
            guard let self, let target = self.chip(atWindowPoint: point) else { return false }
            if self.animating { return true }
            DispatchQueue.main.async { self.dispatch(target) }
            return true
        }

        panel.title = SoulNotch.displayName
        panel.setContentSize(NSSize(width: IslandLayout.minWidth, height: 80))
    }

    /// 窗口坐标 → 命中的图标条目。
    private func chip(atWindowPoint point: NSPoint) -> ItemChipView? {
        let backgroundPoint = background.convert(point, from: nil)
        guard let hit = background.hitTest(backgroundPoint) else { return nil }
        var view: NSView? = hit
        while let current = view {
            if let chip = current as? ItemChipView { return chip }
            view = current.superview
        }
        return nil
    }

    // MARK: - 事件

    private func startPolling() {
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.poll()
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func refreshGeometry() {
        notchRects = ScreenGeometry.current().compactMap(\.notch)
    }

    private func poll() {
        let mouse = NSEvent.mouseLocation
        let notch = notchRects.first { $0.insetBy(dx: -4, dy: -4).contains(mouse) }

        if !expanded {
            // 离开刘海才解除「本次移出屏幕后不再自动展开」的抑制，照旧。
            if notch == nil { suppressDwellUntilExit = false }
            if preferences.hoverReveal, !suppressDwellUntilExit, notch != nil {
                scheduleDwell()
            } else {
                dwellTimer?.invalidate()
                dwellTimer = nil
            }
            return
        }

        let insidePanel = panel.frame.contains(mouse)
        if insidePanel || notch != nil {
            pointerSeenInside = true
            collapseTimer?.invalidate()
            collapseTimer = nil
        } else if pointerSeenInside, collapseTimer == nil {
            let timer = Timer(timeInterval: self.preferences.hideDelay, repeats: false) { [weak self] _ in
                self?.collapse()
            }
            RunLoop.main.add(timer, forMode: .common)
            collapseTimer = timer
        }
    }

    private func scheduleDwell() {
        guard dwellTimer == nil, !animating else { return }
        // 停留时长实时取偏好；轮询本身仍是 0.1s，改间隔下一次重建就生效。
        let timer = Timer(timeInterval: preferences.hoverDelay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.dwellTimer = nil
            let mouse = NSEvent.mouseLocation
            guard ScreenGeometry.current()
                .compactMap(\.notch)
                .contains(where: { $0.insetBy(dx: -4, dy: -4).contains(mouse) })
            else { return }
            self.expand()
        }
        RunLoop.main.add(timer, forMode: .common)
        dwellTimer = timer
    }

    /// 全局左键：展开时点岛外收起；岛内第一次点击（面板不是 key）直接命中条目。
    private func installOutsideClickMonitor() {
        guard outsideMonitor == nil else { return }
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            guard let self else { return }
            guard self.expanded else { return }
            let location = NSEvent.mouseLocation
            guard self.panel.frame.contains(location) else {
                self.collapse()
                return
            }
            guard !self.panel.isKeyWindow else { return }
            let point = self.panel.convertPoint(fromScreen: location)
            if let chip = self.chip(atWindowPoint: point) {
                self.dispatch(chip)
            }
        }
    }

    private func installKeyMonitor() {
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.expanded, event.keyCode == 53 else { return }
            self.collapse()
        }
    }

    /// 偏好变化：悬停参数只摘掉待触发的展开计时（下次轮询按新值重建），不主动开合；
    /// 最大宽度在展开态重排，动画中则挂起，等展开动画结束后再按新宽度走。
    @objc private func preferencesChanged(_ notification: Notification) {
        let key = notification.userInfo?[Preferences.ChangeKey.key] as? String
        if key == Preferences.Key.hideDelay {
            // 改收起延迟：丢掉已经排上的旧计时，下一次 0.1s 轮询按新值重排。
            collapseTimer?.invalidate()
            collapseTimer = nil
            return
        }
        if key == Preferences.Key.hoverReveal || key == Preferences.Key.hoverDelay {
            dwellTimer?.invalidate()
            dwellTimer = nil
            return
        }
        guard key == Preferences.Key.maxWidthRatio, expanded else { return }
        if animating {
            pendingRelayout = true
        } else {
            relayoutExpanded(animated: true)
        }
    }

    @objc private func screenParametersChanged() {
        refreshGeometry()
        guard expanded, let screen = currentScreen() else { return }
        layoutStackIfNeeded()
        panel.setFrame(expandedFrame(on: screen, contentWidth: contentWidth), display: true)
    }

    private func dispatch(_ chip: ItemChipView) {
        guard expanded, !animating, !activatedThisPresentation else { return }
        activatedThisPresentation = true
        chip.onOpen?()
    }

    private func open(_ item: MenuBarItem) {
        guard expanded, !animating else { return }
        beginPress(item)
    }

    /// 发起一次打开：先等 AXPress 结果，成功才收起；失败留在原位给提示。
    /// 测试直接调用这里，绕开「岛必须已展开」的 UI 前置。
    func beginPress(_ item: MenuBarItem) {
        failedName = item.displayName
        failedRaw = item.raw
        failureRetried = false
        if demoMode {
            // --demo 不碰真实辅助功能：直接演示两种失败文案，点提示切到「可能已不在菜单栏」。
            showFailure(name: item.displayName, raw: item.raw, retryUsed: false)
            return
        }
        guard item.isPressable else {
            collapse()
            return
        }
        runPress(item.raw, isRetry: false)
    }

    private func runPress(_ raw: RawItem, isRetry: Bool) {
        guard let pressQueue else {
            finishPress(press(raw), raw: raw, isRetry: isRetry)
            return
        }
        pressQueue.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self else { return }
            let outcome = self.press(raw)
            DispatchQueue.main.async { self.finishPress(outcome, raw: raw, isRetry: isRetry) }
        }
    }

    private func finishPress(_ outcome: PressOutcome?, raw: RawItem, isRetry: Bool) {
        // 原始 sent 与 errorCode 都保留在日志里，判据仍以 AXWalker 的 verified/sent 为准。
        DebugLog.write(
            "pressed \(outcome?.item.identifier ?? "none") sent=\(outcome?.sent ?? false) error=\(outcome.map { String($0.errorCode) } ?? "nil")"
        )
        if outcome?.sent == true {
            clearFailure()
            collapse()
            return
        }
        showFailure(name: failedName, raw: raw, retryUsed: isRetry)
    }

    private func showFailure(name: String, raw: RawItem, retryUsed: Bool) {
        failedName = name
        failedRaw = raw
        failureRetried = retryUsed
        scroll.isHidden = true
        failureButton.isHidden = false
        failureButton.isEnabled = !retryUsed
        failureButton.title = retryUsed
            ? "这个图标可能已经不在菜单栏了"
            : "「\(name)」没有响应 · 点此重试"
        // 名称很长时按钮会截断，完整项名仍可从悬停提示读到。
        failureButton.toolTip = failureButton.title
        failureTimer?.invalidate()
        let timer = Timer(timeInterval: 3, repeats: false) { [weak self] _ in self?.collapse() }
        RunLoop.main.add(timer, forMode: .common)
        failureTimer = timer
    }

    /// 只再发一次 AXPress：不重扫整行、不重新展开岛。
    @objc private func retryFailed() {
        guard let raw = failedRaw else { return }
        failureTimer?.invalidate()
        failureTimer = nil
        if demoMode {
            showFailure(name: failedName, raw: raw, retryUsed: true)
            return
        }
        guard !failureRetried else { return }
        failureRetried = true
        failureButton.isEnabled = false
        runPress(raw, isRetry: true)
    }

    private func clearFailure() {
        failureTimer?.invalidate()
        failureTimer = nil
        failedRaw = nil
        failedName = ""
        failureRetried = false
        failureButton.isHidden = true
        failureButton.isEnabled = true
        scroll.isHidden = false
    }

    private func openSettings() {
        collapse()
        SettingsWindowController.shared.show()
    }

    private func openAccessibilitySettings() {
        collapse()
        AccessibilitySettings.openForTrust()
    }
}
