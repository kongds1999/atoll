import AppKit
import SwiftUI

@main
struct AtollApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var sidebarVisibility: NavigationSplitViewVisibility = .all

    var body: some Scene {
        Window("Atoll", id: "board") {
            BoardView(store: AppRuntime.shared.store, visibility: $sidebarVisibility)
                .frame(minWidth: 1080, minHeight: 680)
        }
        .defaultSize(width: 1280, height: 760)
        .commands {
            CommandGroup(replacing: .sidebar) {
                Button("切换边栏") {
                    sidebarVisibility = sidebarVisibility == .detailOnly ? .all : .detailOnly
                }
                .keyboardShortcut("s", modifiers: [.control, .command])
            }
            CommandGroup(replacing: .newItem) {
                Button("新建任务") {
                    NotificationCenter.default.post(name: .atollNewTask, object: nil)
                }
                .keyboardShortcut("n")
            }
        }

        // Template asset echoing the Dock icon: island pill + status dot
        // over two board rows, monochrome so it adapts to the menu bar.
        MenuBarExtra("Atoll", image: "MenuBarIcon") {
            MenuBarContent(store: AppRuntime.shared.store)
        }

        Settings {
            SettingsView(appearance: AppearanceStore.shared)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppearanceStore.shared.apply()
        AppRuntime.shared.start()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            AppRuntime.restoreBoardWindowFrame()
            AppRuntime.applyOverlayScrollers()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            AppRuntime.shared.open(url)
        }
    }
}

@MainActor
final class AppRuntime {
    static let shared = AppRuntime()

    let store: BoardStore
    private var server: LocalAPIServer?
    private var inbox: InboxWatcher?
    private var island: IslandController?
    private var toolbarObserver: NSObjectProtocol?
    private var started = false

    private init() {
        do {
            let database = try BoardDatabase.openDefault()
            store = BoardStore(database: database)
        } catch {
            fatalError("无法打开本地看板数据库：\(error.localizedDescription)")
        }
    }

    func start() {
        guard !started else { return }
        started = true
        toolbarObserver = NotificationCenter.default.addObserver(
            forName: NSToolbar.willAddItemNotification,
            object: nil,
            queue: .main
        ) { _ in
            DispatchQueue.main.async {
                Self.placeDetailToggleTrailing()
            }
        }

        do {
            let token = try AppPaths.loadOrCreateToken()
            let server = LocalAPIServer(store: store, token: token)
            try server.start()
            self.server = server
        } catch {
            store.reload()
            NSLog("Atoll API failed: \(error.localizedDescription)")
        }

        let inbox = InboxWatcher(store: store)
        inbox.start()
        self.inbox = inbox

        let island = IslandController(
            store: store,
            onOpenBoard: { Self.openBoard() },
            onSelect: { task in
                self.store.selectedTaskID = task.id
                Self.openBoard()
            }
        )
        island.start()
        self.island = island

        _ = store.addListener { [weak self] event in
            Task { @MainActor in
                guard let self, let event, event.shouldAnnounce else { return }
                self.island?.presentStatusChange()
            }
        }
    }

    func open(_ url: URL) {
        guard url.scheme == "atoll" else { return }
        if url.host == "task", let number = Int(url.lastPathComponent.replacingOccurrences(of: "#", with: "")) {
            if let task = try? store.task(number: number) {
                store.selectedTaskID = task.id
            }
        }
        Self.openBoard()
    }

    static func openBoard() {
        NSApp.activate(ignoringOtherApps: true)
        // Never resize here: the board window keeps whatever frame the
        // user last left it at (autosaved below). Opening from the island
        // used to force it to fill the visible screen every time.
        if let window = boardWindow {
            window.makeKeyAndOrderFront(nil)
        } else {
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
        placeDetailToggleTrailing()
    }

    private static var boardWindow: NSWindow? {
        NSApp.windows.first(where: { $0.title == "Atoll" || $0.identifier?.rawValue == "board" })
    }

    /// One-time at launch: bind the board window to a frame autosave name
    /// so macOS persists its size/position across launches, and restore
    /// the saved frame if there is one. First launch keeps the scene's
    /// default size. Nothing after this may set the window frame.
    static func restoreBoardWindowFrame() {
        let name = NSWindow.FrameAutosaveName("AtollBoardWindow")
        if let window = boardWindow {
            window.setFrameAutosaveName(name)
            window.setFrameUsingName(name)
        }
        placeDetailToggleTrailing()
    }

    static func placeDetailToggleTrailing() {
        guard let window = NSApp.windows.first(where: { $0.title == "Atoll" }),
              let toolbar = window.toolbar else { return }
        var ids = toolbar.itemIdentifiers
        let searchID = NSToolbarItem.Identifier("com.apple.SwiftUI.search")
        guard let searchIndex = ids.firstIndex(of: searchID) else { return }
        let customIDs = ids.filter { id in
            !id.rawValue.hasPrefix("NSToolbar") && !id.rawValue.hasPrefix("com.apple.SwiftUI")
        }
        // Plus is declared first, the detail toggle second. Wait until both exist so a
        // partial toolbar cannot move the add button to the trailing edge.
        guard customIDs.count >= 2, let toggleID = customIDs.last, ids.last != toggleID else { return }
        ids.removeAll { $0 == toggleID }
        let insertAt = min((ids.firstIndex(of: searchID) ?? searchIndex) + 1, ids.count)
        ids.insert(toggleID, at: insertAt)
        toolbar.itemIdentifiers = ids
    }

    static func applyOverlayScrollers() {
        for window in NSApp.windows {
            applyOverlayScrollers(in: window.contentView)
        }
    }

    private static func applyOverlayScrollers(in view: NSView?) {
        guard let view else { return }
        if let scroll = view as? NSScrollView {
            scroll.scrollerStyle = .overlay
            scroll.autohidesScrollers = true
            scroll.verticalScroller?.controlSize = .small
            scroll.horizontalScroller?.controlSize = .small
        }
        view.subviews.forEach { applyOverlayScrollers(in: $0) }
    }
}

private struct MenuBarContent: View {
    @Bindable var store: BoardStore

    var body: some View {
        Text("\(store.activeCount) 个活跃任务")
        Divider()
        ForEach(store.tasks.filter { $0.status == .inProgress || $0.status == .forReview }.prefix(6)) { task in
            Button("\(task.displayNumber)  \(task.title)") {
                store.selectedTaskID = task.id
                AppRuntime.openBoard()
            }
        }
        Divider()
        Button("打开看板") { AppRuntime.openBoard() }
        Button("退出 Atoll") { NSApp.terminate(nil) }
    }
}

private struct SettingsView: View {
    @Bindable var appearance: AppearanceStore

    var body: some View {
        Form {
            Picker("外观", selection: $appearance.mode) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            LabeledContent("本地接口", value: "http://127.0.0.1:\(AppPaths.apiPort)")
            LabeledContent("数据目录", value: (try? AppPaths.supportDirectory.path) ?? "")
            Text("外观会同时作用到看板和右侧详情。刘海岛保持深色浮层。Agent 通过 atoll CLI 或本地接口更新任务。创建、待审阅或完成任务时，刘海岛会带上标题提醒一次，标题最长 12 个字。")
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 520)
    }
}

extension Notification.Name {
    static let atollNewTask = Notification.Name("atollNewTask")
}
