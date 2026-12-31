import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
    private var shareChannel: FlutterMethodChannel?
    private var webAuth: WebAuthSession?
    /// Holds the main window while it is closed (hidden), since the outlet is
    /// weak and conversation windows depend on its engine.
    private var mainWindow: NSWindow?
    private var appChannel: FlutterMethodChannel?
    /// Kept while no window is on screen, so App Nap does not slow the timers
    /// and sockets that deliver replies and schedule alerts.
    private var windowlessActivity: NSObjectProtocol?
    private var windowless = false

    /// The "Ask Hermes" entry in the Services menu.
    private let askService = AskHermesService()

    /// The Dock icon's menu; Dart pushes what it shows.
    private let dockMenu = DockMenu()

    private func bringMainWindowForward() {
        guard let window = mainWindow ?? mainFlutterWindow else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The provider must be there before the system delivers a service call,
    /// which it does as soon as it has launched the app for one.
    override func applicationWillFinishLaunching(_ notification: Notification) {
        askService.showWindow = { [weak self] in self?.bringMainWindowForward() }
        askService.notify = { [weak self] in
            self?.shareChannel?.invokeMethod("shared", arguments: nil)
        }
        NSApp.servicesProvider = askService
        NSUpdateDynamicServices()
        super.applicationWillFinishLaunching(notification)
    }

    override func applicationDidFinishLaunching(_ notification: Notification) {
        mainWindow = mainFlutterWindow
        if let controller = (mainFlutterWindow as? MainFlutterWindow)?.flutterViewController {
            let channel = FlutterMethodChannel(
                name: "hermes_app/share", binaryMessenger: controller.engine.binaryMessenger
            )
            channel.setMethodCallHandler { [weak self] call, result in
                if call.method == "take" {
                    result(ShareHandoff.take() + (self?.askService.takeQueued() ?? []))
                } else {
                    result(FlutterMethodNotImplemented)
                }
            }
            shareChannel = channel
            let app = FlutterMethodChannel(
                name: "hermes_app/app", binaryMessenger: controller.engine.binaryMessenger
            )
            dockMenu.showWindow = { [weak self] in self?.bringMainWindowForward() }
            dockMenu.send = { [weak self] method, arguments in
                self?.appChannel?.invokeMethod(method, arguments: arguments)
            }
            app.setMethodCallHandler { [weak self] call, result in
                if call.method == DockMenu.updateMethod {
                    self?.dockMenu.update(call.arguments)
                    result(nil)
                } else if call.method == "terminate" {
                    // terminate normally does not return, so answer first.
                    result(nil)
                    DispatchQueue.main.async { NSApp.terminate(nil) }
                } else {
                    result(FlutterMethodNotImplemented)
                }
            }
            appChannel = app
            for name in [
                NSWindow.didBecomeKeyNotification, NSWindow.didMiniaturizeNotification,
                NSWindow.didDeminiaturizeNotification, NSWindow.willCloseNotification,
            ] {
                NotificationCenter.default.addObserver(
                    forName: name, object: nil, queue: .main
                ) { [weak self] _ in
                    // A closing window is still visible while it posts this.
                    DispatchQueue.main.async { self?.refreshWindowless() }
                }
            }
            webAuth = WebAuthSession(messenger: controller.engine.binaryMessenger)
            ChatHandoff.shared.install(messenger: controller.engine.binaryMessenger)
            Spotlight.shared.install(messenger: controller.engine.binaryMessenger)
        }
        #if DEBUG
        // CI quits the debug build here (build-macos in ci.yml) to prove that a normal quit
        // does not crash. NSApp.terminate is what the Quit menu item and the "terminate"
        // channel call above end in, so FlutterEngineTerminationHandler and every
        // NSApplicationWillTerminate observer run as for a user. Debug builds only.
        //
        // With HERMES_REPORT_WINDOW=1 the same hook first prints the main window's frame
        // (the build-macos window measurement), and HERMES_REPORT_WINDOW_SET=WxH resizes it
        // before the quit, so AppKit writes the frame it remembers.
        let environment = ProcessInfo.processInfo.environment
        if environment["HERMES_QUIT_AFTER_LAUNCH"] == "1" {
            let reportWindow = environment["HERMES_REPORT_WINDOW"] == "1"
            let resizeTo = environment["HERMES_REPORT_WINDOW_SET"]
            var waited = 0.0
            func quit() {
                print("HERMES_QUIT terminating")
                fflush(stdout)
                NSApp.terminate(nil)
            }
            func report() {
                guard let window = mainFlutterWindow else { quit(); return }
                // Dart styles the window after launch and then calls "settleFrame", which
                // puts the remembered frame back; wait up to 10 s for that call, so the
                // frame is measured in its final style and not in between.
                let settled = (window as? MainFlutterWindow)?.frameSettled == true
                if !settled && waited < 10 {
                    waited += 0.25
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { report() }
                    return
                }
                if !settled {
                    // Not a frame that looks settled: the CI check fails on this line.
                    print("HERMES_WINDOW unsettled: settleFrame did not run within 10 s")
                    quit()
                    return
                }
                // The frame is stable: the xib content size plus the title bar. The
                // content rect is not, since the full-size content view makes it the frame.
                let frame = window.frame.size
                let mask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
                let chrome = NSWindow.frameRect(forContentRect: .zero, styleMask: mask).height
                let minimum = window.contentMinSize
                let full = window.styleMask.contains(.fullSizeContentView)
                let screen = NSScreen.main?.visibleFrame.size ?? .zero
                print("HERMES_WINDOW frame=\(Int(frame.width.rounded()))x\(Int(frame.height.rounded())) chrome=\(Int(chrome.rounded())) min=\(Int(minimum.width.rounded()))x\(Int(minimum.height.rounded())) full=\(full) screen=\(Int(screen.width.rounded()))x\(Int(screen.height.rounded()))")
                if let spec = resizeTo {
                    let size = spec.split(separator: "x").compactMap { Double($0) }
                    if size.count == 2 {
                        window.setFrame(
                            NSRect(origin: window.frame.origin, size: NSSize(width: size[0], height: size[1])),
                            display: true)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    UserDefaults.standard.synchronize()
                    quit()
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                if reportWindow { report() } else { quit() }
            }
        }
        #endif
        // No super call: FlutterAppDelegate does not implement
        // applicationDidFinishLaunching, so it threw "unrecognized selector".
    }

    /// The share extension opens `hermes-share://share` once it has left the
    /// content in the App Group container.
    override func application(_: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.scheme == ShareHandoff.urlScheme }) {
            shareChannel?.invokeMethod("shared", arguments: nil)
        }
    }

    override func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                              restorationHandler: @escaping ([NSUserActivityRestoring]) -> Void) -> Bool {
        if Spotlight.shared.receive(userActivity) {
            bringMainWindowForward()
            return true
        }
        if ChatHandoff.shared.receive(userActivity) { return true }
        return super.application(application, continue: userActivity, restorationHandler: restorationHandler)
    }

    override func application(_ application: NSApplication, didFailToContinueUserActivityWithType type: String, error: Error) {
        ChatHandoff.shared.failed(type)
        super.application(application, didFailToContinueUserActivityWithType: type, error: error)
    }

    /// A click on the Dock icon brings back the main window when it is hidden,
    /// also while conversation windows are open.
    override func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        if let main = mainWindow, !main.isVisible {
            main.makeKeyAndOrderFront(nil)
        }
        return true
    }

    override func applicationDockMenu(_: NSApplication) -> NSMenu? {
        return dockMenu.menu()
    }

    /// A tapped notification activates the app without a reopen event, so a
    /// windowless app would answer the tap with nothing on screen.
    override func applicationDidBecomeActive(_ notification: Notification) {
        guard let main = mainWindow, !main.isMiniaturized, !NSApp.isHidden else { return }
        if !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) {
            main.makeKeyAndOrderFront(nil)
        }
    }

    /// Whether any window is on screen or in the Dock; with none, the app
    /// runs windowless. Takes the App Nap hold and tells the Dart side on a
    /// change, so a crash report and the Schedules page know.
    func refreshWindowless() {
        let none = !NSApp.isHidden
            && !NSApp.windows.contains { ($0.isVisible || $0.isMiniaturized) && $0.canBecomeMain }
        guard none != windowless else { return }
        windowless = none
        if none {
            windowlessActivity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep,
                reason: "Pocketwing keeps running replies and schedule checks without a window"
            )
        } else if let activity = windowlessActivity {
            ProcessInfo.processInfo.endActivity(activity)
            windowlessActivity = nil
        }
        appChannel?.invokeMethod("windowless", arguments: none)
    }

    /// Closing the last window leaves the app running with its Dock icon;
    /// Cmd-Q and the Quit menu item still end it. The main window is hidden,
    /// not released, so its engine keeps serving replies and schedule checks.
    override func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        return false
    }

    override func applicationSupportsSecureRestorableState(_: NSApplication) -> Bool {
        return true
    }
}

class ChatHandoff {
  static let shared = ChatHandoff()
  static var activityType: String {
    (Bundle.main.object(forInfoDictionaryKey: "NSUserActivityTypes") as? [String])?.first ?? "com.cedricziel.hermesApp.continueChat.dev"
  }
  private var activity: NSUserActivity?
  private var pending: [AnyHashable: Any]?
  private var channel: FlutterMethodChannel?

  func install(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "hermes_app/handoff", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "take":
        result(self.take())
      case "clear":
        self.activity?.invalidate()
        self.activity = nil
        result(nil)
      case "publish":
        self.activity?.invalidate()
        let next = NSUserActivity(activityType: Self.activityType)
        next.title = "Continue chat in Pocketwing"
        next.userInfo = call.arguments as? [AnyHashable: Any]
        next.requiredUserInfoKeys = ["version", "serverUrl", "profile", "threadId"]
        next.isEligibleForHandoff = true
        next.isEligibleForSearch = false
        next.isEligibleForPublicIndexing = false
        self.activity = next
        next.becomeCurrent()
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  func take() -> [AnyHashable: Any]? {
    defer { pending = nil }
    return pending
  }

  func receive(_ activity: NSUserActivity) -> Bool {
    guard activity.activityType == Self.activityType else { return false }
    pending = activity.userInfo ?? ["error": true]
    channel?.invokeMethod("incoming", arguments: nil)
    return true
  }

  func failed(_ type: String) {
    guard type == Self.activityType else { return }
    pending = ["error": true]
    channel?.invokeMethod("incoming", arguments: nil)
  }
}
