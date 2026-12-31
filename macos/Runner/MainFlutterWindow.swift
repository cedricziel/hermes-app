import Cocoa
import FlutterMacOS
import audio_session
import media_kit_libs_macos_audio
import desktop_drop
import desktop_multi_window
import file_picker_darwin
import file_selector_macos
import open_file_mac
import pasteboard
import shared_preferences_foundation
import url_launcher_macos
import webview_flutter_wkwebview
import UserNotifications

class MainFlutterWindow: NSWindow {
  /// The one main window, whose engine owns the session.
  static weak var shared: MainFlutterWindow?

  /// The smallest content area the main window can be resized to. Keep it in
  /// step with `kMacMainWindowMinSize` in lib/src/theme/breakpoints.dart.
  static let minimumContentSize = NSSize(width: 640, height: 480)

  /// AppKit's frame autosave name: the window's last frame is remembered
  /// across launches under it. Debug builds read it in AppDelegate's report.
  static let frameAutosaveName = "HermesMainWindow"

  private var keyObserver: WindowKeyObserver?
  private var channel: FlutterMethodChannel?
  private var menuBarStatusItem: MenuBarStatusItem?

  /// The main engine's controller. Not `contentViewController`: macos_window_utils
  /// wraps that in its own view controller once Dart initializes it, which can
  /// happen before applicationDidFinishLaunching.
  private(set) var flutterViewController: FlutterViewController?

  /// The frame AppKit restored and `correctSavedFrame` left, until Dart has
  /// finished styling the window (see "settleFrame"). Nil when none was saved.
  private var restoredFrame: NSRect?

  /// Set when Dart has run "settleFrame", i.e. the window is in its final style.
  /// The CI window report waits for it (debug builds read it in AppDelegate).
  private(set) var frameSettled = false

  /// A remembered frame can be below the minimum or on a display that is gone.
  /// It only enlarges a frame below the minimum; any other size is left as saved.
  private func correctSavedFrame() {
    var frame = self.frame
    // The smallest frame is the live minimum content size under the window's
    // style mask, which awakeFromNib has already given the full-size content view.
    let smallest = NSWindow.frameRect(
      forContentRect: NSRect(origin: .zero, size: contentMinSize), styleMask: styleMask
    ).size
    frame.size.width = max(frame.width, smallest.width)
    frame.size.height = max(frame.height, smallest.height)
    setFrame(frame, display: false)
    let reachable = NSScreen.screens.contains {
      let shown = $0.visibleFrame.intersection(frame)
      return shown.width >= 100 && shown.height >= 40
    }
    if !reachable { center() }
    restoredFrame = self.frame
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.flutterViewController = flutterViewController
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.contentMinSize = Self.minimumContentSize
    // The saved frame is restored under the final style mask (macos_window_utils
    // inserts the same flag later). Under the titled mask alone AppKit would
    // hold a saved 640x480 frame to the minimum plus a title bar, about 28 pt
    // taller. Inserting the flag leaves the frame as it is.
    self.styleMask.insert(.fullSizeContentView)
    if setFrameUsingName(Self.frameAutosaveName) {
      correctSavedFrame()
    } else {
      center()
    }
    setFrameAutosaveName(Self.frameAutosaveName)

    RegisterGeneratedPlugins(registry: flutterViewController)
    SoloudTerminationGuard.disarm(in: flutterViewController)
    QueueStorageDirectory.install(messenger: flutterViewController.engine.binaryMessenger)

    Self.registerClipboard(messenger: flutterViewController.engine.binaryMessenger)
    WindowBelowBridge.install(messenger: flutterViewController.engine.binaryMessenger)
    NotificationCategories.install(messenger: flutterViewController.engine.binaryMessenger)
    QuickPanelShortcut.register(
      with: flutterViewController.registrar(forPlugin: "QuickPanelShortcut"))
    DragOutController.register(with: flutterViewController)
    menuBarStatusItem = MenuBarStatusItem(messenger: flutterViewController.engine.binaryMessenger)
    QuickLookPanel.register(with: flutterViewController)

    // Its engine owns the session that conversation windows borrow, so it
    // must outlive a close; see close().
    isReleasedWhenClosed = false

    let channel = FlutterMethodChannel(
      name: "hermes_app/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "startDrag":
        if let event = NSApp.currentEvent {
          self?.performDrag(with: event)
        }
        result(nil)
      case "titlebarDoubleClick":
        if let self { TitlebarDoubleClick.perform(on: self) }
        result(nil)
      case "show":
        if self?.isMiniaturized == true { self?.deminiaturize(nil) }
        self?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        result(nil)
      case "settleFrame":
        // macos_window_utils adds the full-size content view and a toolbar after
        // awakeFromNib, which relaunched a saved 900x600 frame as 900x568 (one
        // title bar short; CI, launch 2). Put the restored frame back once,
        // unless state restoration already made the window full screen.
        self?.frameSettled = true
        if let restored = self?.restoredFrame, let window = self {
          self?.restoredFrame = nil
          if !window.styleMask.contains(.fullScreen), window.frame.size != restored.size {
            window.setFrame(restored, display: true)
          }
        }
        result(nil)
      case "setContentSize":
        if let args = call.arguments as? [String: Double],
          let width = args["width"], let height = args["height"]
        {
          self?.setContentSize(NSSize(width: width, height: height))
          self?.center()
        }
        result(nil)
      case "closeConversation":
        ConversationWindow.close(id: call.arguments as? String)
        result(nil)
      case "closeConversations":
        ConversationWindow.closeAll()
        result(nil)
      case "togglePanel":
        // False while there is no panel yet, so Dart creates one.
        guard let panel = QuickPanel.shared else { return result(false) }
        panel.toggle()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    keyObserver = WindowKeyObserver(window: self, channel: channel)
    self.channel = channel
    Self.shared = self

    FlutterMultiWindowPlugin.setOnWindowCreatedCallback { controller in
      ConversationWindow.attach(to: controller)
    }

    super.awakeFromNib()
  }

  /// Closing the main window only hides it, so it never posts willClose:
  /// desktop_multi_window would drop the main engine on that and stop telling
  /// it when windows open or close. The app keeps running without a window
  /// (see AppDelegate); ⌘0 and the Dock icon bring the window back. A
  /// full-screen window leaves full screen first, or its empty Space stays.
  override func close() {
    guard styleMask.contains(.fullScreen) else { return hide() }
    var observer: NSObjectProtocol?
    observer = NotificationCenter.default.addObserver(
      forName: NSWindow.didExitFullScreenNotification, object: self, queue: .main
    ) { [weak self] _ in
      if let observer { NotificationCenter.default.removeObserver(observer) }
      self?.hide()
    }
    toggleFullScreen(nil)
  }

  private func hide() {
    orderOut(nil)
    (NSApp.delegate as? AppDelegate)?.refreshWindowless()
  }

  /// Tells the main engine that conversation window [id] closed.
  func conversationClosed(id: String?) {
    guard let id, let channel else { return }
    channel.invokeMethod("conversationClosed", arguments: id)
  }

  /// Answers the composer's question for the files on the clipboard, in
  /// every engine that shows one.
  static func registerClipboard(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "hermes_app/clipboard", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard call.method == "files" else {
          result(FlutterMethodNotImplemented)
          return
        }
        result(clipboardFilePaths(from: .general))
      }
  }

  static func clipboardFilePaths(from pasteboard: NSPasteboard) -> [String] {
    let urls = pasteboard.readObjects(
      forClasses: [NSURL.self],
      options: [.urlReadingFileURLsOnly: true]
    ) ?? []
    return urls.compactMap { object in
      guard let url = object as? NSURL, url.isFileURL else { return nil }
      return url.path
    }
  }
}

/// Performs what the system does when a window's title bar is double-clicked,
/// as System Settings > Desktop & Dock sets it: fill, zoom, minimize or
/// nothing.
///
/// The Flutter view covers the title bar (full-size content view, transparent
/// title bar, unified toolbar), so AppKit's title bar never sees that click;
/// each engine asks for this from its drag area instead.
enum TitlebarDoubleClick {
  static func perform(on window: NSWindow) {
    // Full screen has no title bar to double-click: zoom does nothing there and
    // minimize would leave the empty Space behind.
    guard !window.styleMask.contains(.fullScreen) else { return }
    switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
    case "Minimize": window.performMiniaturize(nil)
    case "None": break
    // "Fill" (the default from macOS 26) has no public action; zoom is the
    // nearest one, and what other apps do for it. "Maximize" is the stored
    // value of the Zoom setting.
    default: window.performZoom(nil)
    }
  }
}

/// Keeps flutter_soloud's quit handler from calling into a library that is not loaded.
///
/// flutter_soloud 5.3.0 and 5.3.1 add every plugin instance (one per Flutter engine) as an
/// NSApplicationWillTerminate observer. Its handler retires the engine's Dart callback
/// registrations and then calls `soloud_vst3HostUnloadAll()`, symbols of the native-assets
/// library that loads only when Dart first uses SoLoud. Audio stays unbuilt until a call
/// starts, so on every other quit the call jumps to null (EXC_BAD_ACCESS at 0x0).
///
/// `disarm` removes the plugin's own observer and puts one of the Runner's in its place that
/// calls the plugin's handler only when the library's symbol resolves in the global
/// namespace, the lookup that binds the plugin's `-undefined dynamic_lookup` references. So
/// after audio was used the plugin still runs its cleanup (callbacks retired, VST3 hosts
/// unloaded), and without audio nothing is called. The observer holds the plugin weakly, so
/// the plugin's teardown in `dealloc` is not delayed. Nothing loads or builds audio here.
///
/// The Runner calls it after its own `RegisterGeneratedPlugins`, so a regenerated
/// GeneratedPluginRegistrant.swift (flutter pub get, a macOS build) cannot drop it.
/// Call it after every `RegisterGeneratedPlugins` (one engine each). It fails closed: an
/// instance it cannot find (missing, NSNull, or without the handler) is logged once and
/// launch goes on.
enum SoloudTerminationGuard {
  static let pluginKey = "FlutterSoloudPlugin"
  static let librarySymbol = "soloud_vst3HostUnloadAll"
  static let terminateSelector = NSSelectorFromString("applicationWillTerminate:")
  private static var logged = false

  static func disarm(in registry: FlutterPluginRegistry) {
    // `valuePublished(byPlugin:)` answers NSNull for a plugin that published nothing.
    guard let instance = registry.valuePublished(byPlugin: pluginKey),
      !(instance is NSNull), instance.responds(to: terminateSelector)
    else {
      if !logged {
        logged = true
        NSLog("flutter_soloud quit handler not disarmed: plugin instance not found")
      }
      return
    }
    NotificationCenter.default.removeObserver(
      instance, name: NSApplication.willTerminateNotification, object: nil)
    NotificationCenter.default.addObserver(
      forName: NSApplication.willTerminateNotification, object: nil, queue: nil
    ) { [weak instance] notification in
      guard libraryLoaded() else { return }
      _ = instance?.perform(terminateSelector, with: notification)
    }
  }

  /// True once the native-assets library is in the process. RTLD_DEFAULT is (void *)-2.
  static func libraryLoaded() -> Bool {
    dlsym(UnsafeMutableRawPointer(bitPattern: -2), librarySymbol) != nil
  }
}

/// Tells an engine when its window becomes or stops being the key window.
final class WindowKeyObserver {
  private var observers: [NSObjectProtocol] = []

  init(window: NSWindow, channel: FlutterMethodChannel) {
    let center = NotificationCenter.default
    observers = [
      center.addObserver(
        forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
      ) { _ in
        if !QuickPanel.switchingKey { channel.invokeMethod("keyChanged", arguments: true) }
      },
      center.addObserver(
        forName: NSWindow.didResignKeyNotification, object: window, queue: .main
      ) { _ in
        if !QuickPanel.switchingKey { channel.invokeMethod("keyChanged", arguments: false) }
      },
    ]
  }

  deinit {
    observers.forEach(NotificationCenter.default.removeObserver)
  }
}

/// The ids of conversation windows the main engine closed before they
/// reported in: an engine reports its window's id when it first shows it,
/// so a window closed earlier closes then instead of showing.
struct PendingCloses {
  private var ids: Set<String> = []

  mutating func remember(_ id: String) { ids.insert(id) }

  /// Whether [id] was closed early; forgets it.
  mutating func take(_ id: String) -> Bool { ids.remove(id) != nil }
}

/// A window desktop_multi_window opened for one chat, with its own engine.
final class ConversationWindow: NSObject {
  private static var open: [ObjectIdentifier: ConversationWindow] = [:]

  private weak var window: NSWindow?
  private weak var controller: FlutterViewController?

  /// The plugin's id for the window, which its engine reports when it shows
  /// the window.
  private var windowId: String?

  private static var closeOnPresent = PendingCloses()

  static func close(id: String?) {
    guard let id else { return }
    if let panel = QuickPanel.shared, panel.windowId == id {
      return panel.close()
    }
    if let conversation = open.values.first(where: { $0.windowId == id }) {
      conversation.window?.close()
    } else {
      closeOnPresent.remember(id)
    }
  }

  static func closeAll() {
    for conversation in open.values { conversation.window?.close() }
    QuickPanel.shared?.close()
  }
  private let channel: FlutterMethodChannel
  private var keyObserver: WindowKeyObserver?
  private var closeObserver: NSObjectProtocol?

  static func attach(to controller: FlutterViewController) {
    registerPlugins(controller)
    MainFlutterWindow.registerClipboard(messenger: controller.engine.binaryMessenger)
    QuickLookPanel.register(with: controller)
    guard let window = controller.view.window else { return }
    let conversation = ConversationWindow(window: window, controller: controller)
    open[ObjectIdentifier(window)] = conversation
  }

  /// Only what a conversation needs. Left out on purpose: secure storage
  /// (the window never reads tokens), notifications (the plugin takes the
  /// notification centre's delegate), local_auth, connectivity, device and
  /// package info, and macos_window_utils (a static bound to the main
  /// window).
  private static func registerPlugins(_ registry: FlutterPluginRegistry) {
    AudioSessionPlugin.register(with: registry.registrar(forPlugin: "AudioSessionPlugin"))
    MediaKitLibsMacosAudioPlugin.register(with: registry.registrar(forPlugin: "MediaKitLibsMacosAudioPlugin"))
    DesktopDropPlugin.register(with: registry.registrar(forPlugin: "DesktopDropPlugin"))
    FilePickerPlugin.register(with: registry.registrar(forPlugin: "FilePickerPlugin"))
    FileSelectorPlugin.register(with: registry.registrar(forPlugin: "FileSelectorPlugin"))
    OpenFilePlugin.register(with: registry.registrar(forPlugin: "OpenFilePlugin"))
    PasteboardPlugin.register(with: registry.registrar(forPlugin: "PasteboardPlugin"))
    SharedPreferencesPlugin.register(
      with: registry.registrar(forPlugin: "SharedPreferencesPlugin"))
    UrlLauncherPlugin.register(with: registry.registrar(forPlugin: "UrlLauncherPlugin"))
    WebViewFlutterPlugin.register(with: registry.registrar(forPlugin: "WebViewFlutterPlugin"))
  }

  private init(window: NSWindow, controller: FlutterViewController) {
    self.window = window
    self.controller = controller
    channel = FlutterMethodChannel(
      name: "hermes_app/window", binaryMessenger: controller.engine.binaryMessenger)
    super.init()
    configure(window)
    keyObserver = WindowKeyObserver(window: window, channel: channel)
    closeObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.willCloseNotification, object: window, queue: .main
    ) { [weak self] _ in
      let id = self?.windowId
      ConversationWindow.open.removeValue(forKey: ObjectIdentifier(window))
      MainFlutterWindow.shared?.conversationClosed(id: id)
    }
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result) ?? result(nil)
    }
  }

  deinit {
    if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
  }

  private func configure(_ window: NSWindow) {
    window.styleMask.insert(.fullSizeContentView)
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    let toolbar = NSToolbar(identifier: "ConversationToolbar")
    toolbar.allowsUserCustomization = false
    toolbar.showsBaselineSeparator = false
    window.toolbar = toolbar
    window.toolbarStyle = .unified
    window.tabbingMode = .disallowed
    window.minSize = NSSize(width: 480, height: 420)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let window else { return result(nil) }
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "titlebarHeight":
      result(window.frame.height - window.contentLayoutRect.height)
    case "present":
      windowId = args["window_id"] as? String
      if let windowId, Self.closeOnPresent.take(windowId) {
        window.close()
        return result(nil)
      }
      window.title = args["title"] as? String ?? ""
      let name = args["frame_name"] as? String ?? ""
      if name.isEmpty || !window.setFrameUsingName(name) {
        place(window)
      }
      if !name.isEmpty { window.setFrameAutosaveName(name) }
      window.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
      result(nil)
    case "presentPanel":
      // The quick panel's engine: it leaves the conversation windows and
      // moves into a panel of its own.
      guard let controller, let windowId = args["window_id"] as? String else {
        return result(nil)
      }
      Self.open.removeValue(forKey: ObjectIdentifier(window))
      if Self.closeOnPresent.take(windowId) {
        window.close()
        return result(nil)
      }
      QuickPanel.adopt(windowId: windowId, controller: controller, window: window)
      result(nil)
    case "setTitle":
      window.title = call.arguments as? String ?? ""
      result(nil)
    case "setAppearance":
      let dark = call.arguments as? Bool ?? false
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      result(nil)
    case "startDrag":
      if let event = NSApp.currentEvent { window.performDrag(with: event) }
      result(nil)
    case "titlebarDoubleClick":
      TitlebarDoubleClick.perform(on: window)
      result(nil)
    case "close":
      window.close()
      result(nil)
    case "share":
      share(args)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// A window with no saved frame opens beside the main window.
  private func place(_ window: NSWindow) {
    let size = NSSize(width: 760, height: 760)
    guard let main = NSApp.windows.first(where: { $0 is MainFlutterWindow }) else {
      window.setContentSize(size)
      window.center()
      return
    }
    let cascade = CGFloat(ConversationWindow.open.count - 1) * 24
    let origin = NSPoint(
      x: main.frame.minX + 40 + cascade,
      y: main.frame.maxY - size.height - 40 - cascade)
    window.setFrame(NSRect(origin: origin, size: size), display: true)
  }

  private func share(_ args: [String: Any]) {
    guard let view = controller?.view, let text = args["text"] as? String else { return }
    let x = args["x"] as? Double ?? 0
    let y = args["y"] as? Double ?? 0
    let width = args["width"] as? Double ?? 1
    let height = args["height"] as? Double ?? 1
    let rect = NSRect(
      x: x, y: view.isFlipped ? y : view.bounds.height - y - height, width: width,
      height: height)
    NSSharingServicePicker(items: [text]).show(relativeTo: rect, of: view, preferredEdge: .minY)
  }
}

/// The same as the iOS Runner's: registers the request notification categories with their hidden-preview
/// placeholders, which flutter_local_notifications cannot set. Every launch
/// the plugin replaces the whole set, so the categories made for single
/// questions are remembered and added again, or a question still on screen
/// would lose its buttons. Calls run one at a time, since each reads the set
/// and writes it back.
enum NotificationCategories {
  private static let rememberedKey = "hermes.requestCategories"
  private static let questionPrefix = "hermes.request.question."
  private static let remembered = 20
  private static var busy = false
  private static var queued: [(@escaping () -> Void) -> Void] = []

  static func install(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "hermes_app/notification_categories", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "register":
          guard let specs = (call.arguments as? [String: Any])?["categories"] as? [[String: Any]]
          else { result(FlutterMethodNotImplemented); return }
          enqueue { done in register(specs) { result(nil); done() } }
        case "forget":
          enqueue { done in forget { result(nil); done() } }
        default: result(FlutterMethodNotImplemented)
        }
      }
  }

  private static func enqueue(_ work: @escaping (@escaping () -> Void) -> Void) {
    queued.append(work)
    runNext()
  }

  private static func runNext() {
    guard !busy, !queued.isEmpty else { return }
    busy = true
    queued.removeFirst()({
      busy = false
      runNext()
    })
  }

  private static func register(_ specs: [[String: Any]], done: @escaping () -> Void) {
    let defaults = UserDefaults.standard
    var kept = defaults.array(forKey: rememberedKey) as? [[String: Any]] ?? []
    let questions = specs.filter { ($0["id"] as? String)?.hasPrefix(questionPrefix) == true }
    let ids = Set(questions.compactMap { $0["id"] as? String })
    kept.removeAll { ids.contains($0["id"] as? String ?? "") }
    kept = Array((kept + questions).suffix(remembered))
    defaults.set(kept, forKey: rememberedKey)
    let center = UNUserNotificationCenter.current()
    center.getNotificationCategories { current in
      var byId = [String: UNNotificationCategory]()
      for category in current { byId[category.identifier] = category }
      for spec in kept + specs {
        if let category = category(spec) { byId[category.identifier] = category }
      }
      center.setNotificationCategories(Set(byId.values))
      DispatchQueue.main.async(execute: done)
    }
  }

  /// Drops the remembered question categories, whose buttons carry the
  /// choices the agent offered.
  private static func forget(done: @escaping () -> Void) {
    UserDefaults.standard.removeObject(forKey: rememberedKey)
    let center = UNUserNotificationCenter.current()
    center.getNotificationCategories { current in
      center.setNotificationCategories(current.filter { !$0.identifier.hasPrefix(questionPrefix) })
      DispatchQueue.main.async(execute: done)
    }
  }

  private static func category(_ spec: [String: Any]) -> UNNotificationCategory? {
    guard let id = spec["id"] as? String else { return nil }
    let actions: [UNNotificationAction] = (spec["actions"] as? [[String: Any]] ?? []).compactMap { action in
      guard let id = action["id"] as? String, let title = action["title"] as? String else { return nil }
      let options = UNNotificationActionOptions(rawValue: (action["options"] as? NSNumber)?.uintValue ?? 0)
      if let button = action["buttonTitle"] as? String {
        return UNTextInputNotificationAction(
          identifier: id, title: title, options: options,
          textInputButtonTitle: button,
          textInputPlaceholder: action["placeholder"] as? String ?? "")
      }
      return UNNotificationAction(identifier: id, title: title, options: options)
    }
    return UNNotificationCategory(
      identifier: id, actions: actions, intentIdentifiers: [],
      hiddenPreviewsBodyPlaceholder: spec["placeholder"] as? String ?? "",
      options: [])
  }
}

/// The app's menu bar item. The Dart side owns what it shows (`update`
/// sends the icon state and the whole menu) and hears of a pick by key
/// (`selected`) and of the menu opening (`opened`). Only the main window's
/// engine creates one: a status item belongs to the app, not to a window.
final class MenuBarStatusItem: NSObject, NSMenuDelegate {
  private let channel: FlutterMethodChannel
  private let menu = NSMenu()
  private var item: NSStatusItem?
  /// While the menu is open it is left alone, so a submenu does not close
  /// under the cursor; the latest update is applied when it closes.
  private var menuOpen = false
  private var deferred: [String: Any]?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "hermes_app/menu_bar_extra", binaryMessenger: messenger)
    super.init()
    menu.autoenablesItems = false
    menu.delegate = self
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "update", let args = call.arguments as? [String: Any] else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.update(args)
      result(nil)
    }
  }

  deinit { hide() }

  private func update(_ args: [String: Any]) {
    if menuOpen {
      // A lock cannot wait: the open menu would keep showing what it hides.
      guard args["urgent"] as? Bool == true else {
        deferred = args
        return
      }
      menu.cancelTracking()
      menuOpen = false
      deferred = nil
    }
    guard args["visible"] as? Bool == true else { return hide() }
    let item = self.item ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    self.item = item
    let state = args["state"] as? String ?? "idle"
    let (symbol, label) =
      switch state {
      case "working": ("ellipsis.bubble", "Pocketwing, a reply is running")
      case "attention": ("exclamationmark.bubble", "Pocketwing needs your attention")
      default: ("bubble.left", "Pocketwing")
      }
    if let button = item.button {
      let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
      image?.isTemplate = true
      button.image = image
      button.setAccessibilityLabel(label)
      button.toolTip = label
    }
    menu.removeAllItems()
    fill(menu, with: args["items"] as? [[String: Any]] ?? [])
    item.menu = menu
  }

  private func hide() {
    guard let item else { return }
    NSStatusBar.system.removeStatusItem(item)
    self.item = nil
  }

  private func fill(_ menu: NSMenu, with entries: [[String: Any]]) {
    for entry in entries {
      if entry["separator"] as? Bool == true {
        menu.addItem(.separator())
        continue
      }
      let key = entry["key"] as? String
      let menuItem = NSMenuItem(
        title: entry["title"] as? String ?? "",
        action: key == nil ? nil : #selector(picked(_:)),
        keyEquivalent: "")
      menuItem.target = self
      menuItem.representedObject = key
      menuItem.isEnabled = entry["enabled"] as? Bool ?? true
      if let children = entry["children"] as? [[String: Any]] {
        let submenu = NSMenu(title: menuItem.title)
        submenu.autoenablesItems = false
        fill(submenu, with: children)
        menuItem.submenu = submenu
      }
      menu.addItem(menuItem)
    }
  }

  @objc private func picked(_ sender: NSMenuItem) {
    guard let key = sender.representedObject as? String else { return }
    channel.invokeMethod("selected", arguments: key)
  }

  func menuDidClose(_: NSMenu) {
    menuOpen = false
    // The picked item's action runs after the menu closes, so the menu is
    // rebuilt a turn later or the pick would find its item gone.
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.menuOpen, let args = self.deferred else { return }
      self.deferred = nil
      self.update(args)
    }
  }

  func menuWillOpen(_: NSMenu) {
    menuOpen = true
    channel.invokeMethod("opened", arguments: nil)
  }
}

private enum QueueStorageDirectory {
  static func install(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "hermes_app/queue_storage", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard call.method == "directory" else { return result(FlutterMethodNotImplemented) }
        do {
          let manager = FileManager.default
          let support = try manager.url(for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)
          var folder = support.appendingPathComponent(Bundle.main.bundleIdentifier ?? "hermes-app")
            .appendingPathComponent("DurableQueues", isDirectory: true)
          try manager.createDirectory(at: folder, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try folder.setResourceValues(values)
          try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
          result(folder.path)
        } catch {
          result(FlutterError(code: "storage_unavailable",
            message: "Protected queue directory unavailable", details: nil))
        }
      }
  }
}

/// `window.read`: the on-screen windows front to back, for the agent's
/// `read_window_below` tool. Metadata only; titles are passed through only
/// when Screen Recording is already granted, and the grant is never requested.
enum WindowBelowBridge {
  static let channelName = "hermes_app/window_below"

  static func install(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "read":
        result(read())
      case "visible":
        let window = MainFlutterWindow.shared
        result(
          window?.isVisible == true && window?.isMiniaturized == false
            && window?.isOnActiveSpace == true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func read() -> [String: Any] {
    let platform = "macos"
    guard let mainWindow = MainFlutterWindow.shared,
      mainWindow.isVisible, !mainWindow.isMiniaturized, mainWindow.isOnActiveSpace
    else {
      return [
        "platform": platform,
        "error": "The Pocketwing main window is not on screen.",
        "code": "main_window_not_on_screen",
      ]
    }
    guard
      let listed = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
      ) as? [[String: Any]]
    else {
      return ["platform": platform, "error": "Could not enumerate windows."]
    }

    let canReadTitles = CGPreflightScreenCaptureAccess()
    var rows: [[String: Any]] = []
    for window in listed {
      guard
        let layer = window[kCGWindowLayer as String] as? Int, layer == 0,
        let pid = window[kCGWindowOwnerPID as String] as? Int,
        let id = window[kCGWindowNumber as String] as? Int,
        let bounds = window[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
        rect.width > 0, rect.height > 0
      else { continue }
      rows.append([
        "app": window[kCGWindowOwnerName as String] as? String ?? "",
        "title": canReadTitles ? (window[kCGWindowName as String] as? String ?? "") : "",
        "bounds": [
          "x": rect.origin.x,
          "y": rect.origin.y,
          "width": rect.width,
          "height": rect.height,
        ],
        "id": id,
        "pid": pid,
      ])
    }

    var answer: [String: Any] = [
      "platform": platform,
      "selfPid": Int(ProcessInfo.processInfo.processIdentifier),
      "selfWindowId": mainWindow.windowNumber,
      "windows": rows,
    ]
    if !canReadTitles {
      answer["note"] = "Window titles need Screen Recording permission."
    }
    return answer
  }
}
