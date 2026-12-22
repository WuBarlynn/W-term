import LocalAuthentication
import Carbon
import Cocoa
import Darwin
import FlutterMacOS
import ImageIO

// Private TSM/AppKit symbols used by input-source switchers to ask the
// keyboard-focused app to switch input source (like the Input menu does).
// Returns false when unavailable so callers can fall back to TIS.
private let tsmRtldDefault = UnsafeMutableRawPointer(bitPattern: -2)

private func tsmSymbol<T>(_ name: String, _: T.Type) -> T? {
  return dlsym(tsmRtldDefault, name).map { unsafeBitCast($0, to: T.self) }
}

private typealias TSMKeyFocusFn = @convention(c) (
  UnsafeMutablePointer<ProcessSerialNumber>,
  UnsafeMutablePointer<DarwinBoolean>
) -> Int32
private typealias TSMPSNToPIDFn = @convention(c) (
  UnsafePointer<ProcessSerialNumber>, UnsafeMutablePointer<pid_t>
) -> OSStatus
private typealias TSMRemotePortFn = @convention(c) (
  CFAllocator?, CFString, pid_t
) -> Unmanaged<CFMessagePort>?
private typealias TSMFlattenFn = @convention(c) (
  TISInputSource, UnsafeMutablePointer<Unmanaged<AnyObject>?>
) -> DarwinBoolean

private func keyFocusProcessId() -> pid_t? {
  guard
    let keyFocus = tsmSymbol("CPSGetKeyFocusProcess", TSMKeyFocusFn.self),
    let psnToPid = tsmSymbol("GetProcessPID", TSMPSNToPIDFn.self)
  else { return nil }
  var psn = ProcessSerialNumber()
  var ignored: DarwinBoolean = false
  var pid: pid_t = -1
  guard keyFocus(&psn, &ignored) == 0,
        psnToPid(&psn, &pid) == noErr,
        pid > 0
  else { return nil }
  return pid
}

private func selectInputSourceInFocusedApp(_ source: TISInputSource) -> Bool {
  guard
    let remotePort = tsmSymbol("CFMessagePortCreatePerProcessRemote", TSMRemotePortFn.self),
    let flatten = tsmSymbol("_CreateFlattenedInputSource", TSMFlattenFn.self),
    let pid = keyFocusProcessId(),
    pid != getpid()
  else { return false }
  var flatRef: Unmanaged<AnyObject>?
  guard flatten(source, &flatRef).boolValue,
        let flat = flatRef?.takeRetainedValue()
  else { return false }
  let request = ["tsmInputSourceSelectedInpSrcKey": flat] as CFDictionary
  guard
    let data = CFPropertyListCreateData(
      nil, request, .xmlFormat_v1_0, 0, nil
    )?.takeRetainedValue(),
    let port = remotePort(
      nil, "com.apple.tsm.portname" as CFString, pid
    )?.takeRetainedValue()
  else { return false }
  var reply: Unmanaged<CFData>?
  let status = CFMessagePortSendRequest(
    port, 7, data, 0.3, 0.3, CFRunLoopMode.defaultMode.rawValue, &reply
  )
  guard status == kCFMessagePortSuccess else { return false }
  if let replyData = reply?.takeRetainedValue(),
     let dict = CFPropertyListCreateWithData(
       nil, replyData, 0, nil, nil
     )?.takeRetainedValue() as? [String: Any],
     let error = dict["tsmInputModeReplyToServerErrorKey"] as? Int,
     error != 0 {
    return false
  }
  return true
}

class MainFlutterWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
  private let quickUnlockQueue = DispatchQueue(label: "dev.wterm.quick-unlock", qos: .userInitiated)
  private var detachedWindows: [NSWindow] = []
  private var detachedChannels: [FlutterMethodChannel] = []
  private var showHotKeyRef: EventHotKeyRef?
  private var showHotKeyHandler: EventHandlerRef?
  private var previousInputSource: TISInputSource?
  private var selectedAsciiInputSource: TISInputSource?
  private var asciiInputWanted = false
  private var inputRestoreGeneration = 0
  private var inputSourceObservers: [NSObjectProtocol] = []
  private var fontChannel: FlutterMethodChannel?
  private var clipboardChannel: FlutterMethodChannel?
  private var imageChannel: FlutterMethodChannel?
  private weak var mainFlutterController: FlutterViewController?
  private var windowChannel: FlutterMethodChannel?
  private var trafficOverlay: NSView?
  private var trafficButtonHost: NSWindow?
  private var fullScreenObservers: [NSObjectProtocol] = []
  private var dragMonitor: Any?
  private var windowDragActive = false
  private var windowDragMouseStart = NSPoint.zero
  private var windowDragOrigin = NSPoint.zero

  override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
    let changed = super.makeFirstResponder(responder)
    if changed {
      hideSystemInsertionIndicators()
    }
    return changed
  }

  private func hideSystemInsertionIndicators() {
    DispatchQueue.main.async { [weak self] in
      guard let self, let content = self.contentView else { return }
      self.hideSystemInsertionIndicators(in: content)
    }
  }

  private func hideSystemInsertionIndicators(in view: NSView) {
    if #available(macOS 14.0, *), let indicator = view as? NSTextInsertionIndicator {
      indicator.displayMode = .hidden
    }
    for subview in view.subviews {
      hideSystemInsertionIndicators(in: subview)
    }
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.setContentSize(NSSize(width: 1180, height: 760))
    self.minSize = NSSize(width: 620, height: 460)

    RegisterGeneratedPlugins(registry: flutterViewController)
    mainFlutterController = flutterViewController

    let fontChannel = FlutterMethodChannel(
      name: "dev.wterm/fonts",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    fontChannel.setMethodCallHandler { call, result in
      guard call.method == "listFamilies" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(NSFontManager.shared.availableFontFamilies.sorted())
    }
    self.fontChannel = fontChannel

    let clipboardChannel = FlutterMethodChannel(
      name: "dev.wterm/clipboard",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    clipboardChannel.setMethodCallHandler { call, result in
      guard call.method == "writePng",
            let data = call.arguments as? FlutterStandardTypedData else {
        result(FlutterMethodNotImplemented)
        return
      }
      let pasteboard = NSPasteboard.general
      pasteboard.clearContents()
      result(pasteboard.setData(data.data, forType: .png))
    }
    self.clipboardChannel = clipboardChannel

    let imageChannel = FlutterMethodChannel(
      name: "dev.wterm/image",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    imageChannel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "decodeToPng",
            let args = call.arguments as? [String: Any],
            let path = args["path"] as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        guard let self = self else { return }
        let data = self.decodePlatformImage(path: path)
        DispatchQueue.main.async {
          if let data = data {
            result(FlutterStandardTypedData(bytes: data))
          } else {
            result(FlutterError(
              code: "image_decode_failed",
              message: "当前平台无法解码该图片",
              details: nil))
          }
        }
      }
    }
    self.imageChannel = imageChannel

    let windowChannel = FlutterMethodChannel(
      name: "dev.wterm/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    windowChannel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "beginDrag":
        self?.beginWindowDrag()
        result(nil)
      case "endDrag":
        self?.windowDragActive = false
        result(nil)
      case "removeQuarantine":
        guard let path = call.arguments as? String, !path.isEmpty else {
          result(false)
          return
        }
        let status = path.withCString {
          removexattr($0, "com.apple.quarantine", 0)
        }
        result(status == 0 || errno == ENOATTR)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.windowChannel = windowChannel

    let biometricChannel = FlutterMethodChannel(
      name: "dev.wterm/biometrics",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    biometricChannel.setMethodCallHandler { call, result in
      if call.method == "openTerminalWindow" {
        guard let args = call.arguments as? [String: Any],
              let payload = args["payload"] as? String else {
          result(false)
          return
        }
        let title = args["title"] as? String ?? "W Term"
        result(self.openDetachedWindow(payload: payload, title: title))
        return
      }
      if call.method == "setAsciiInput" {
        let ascii = (call.arguments as? Bool) ?? false
        DispatchQueue.main.async { self.setAsciiInput(ascii) }
        result(nil)
        return
      }
      if call.method == "keychainAccessIssue" {
        DispatchQueue.global(qos: .userInitiated).async {
          let issue = BiometricSigningPolicy.currentIssue()
          DispatchQueue.main.async { result(issue) }
        }
        return
      }
      if ["quickUnlockEnabled", "quickUnlockEnroll", "quickUnlockRead", "quickUnlockDisable"].contains(call.method) {
        self.quickUnlockQueue.async {
          do {
            if call.method == "quickUnlockEnroll" || call.method == "quickUnlockRead",
               let issue = BiometricSigningPolicy.currentIssue() {
              throw QuickUnlockFailure(issue)
            }
            let store = try MacQuickUnlock.applicationStore()
            var value: Any?
            switch call.method {
            case "quickUnlockEnabled": value = store.enabled()
            case "quickUnlockEnroll":
              guard let args = call.arguments as? [String: Any], let password = args["password"] as? String else {
                throw QuickUnlockFailure("缺少快速解锁凭证")
              }
              try store.enroll(password)
            case "quickUnlockRead": value = try store.read()
            default: try store.disable()
            }
            DispatchQueue.main.async { result(value) }
          } catch {
            // Do not return system details that may contain file paths or data.
            let message = (error as? QuickUnlockFailure)?.message ??
              "Touch ID 未完成或凭证已失效，请重试；仍可使用主密码解锁。首次启用请确认系统已录入指纹。"
            DispatchQueue.main.async {
              result(FlutterError(code: "quick_unlock_failed", message: message, details: nil))
            }
          }
        }
        return
      }
      if call.method == "buildVersion" {
          let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
          let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
          result("\(version) (\(build))")
          return
        }
        guard call.method == "availableType" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let context = LAContext()
      guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
        result(nil)
        return
      }
      result(context.biometryType == .touchID ? "Touch ID" : nil)
    }


    registerShowHotKey()
    super.awakeFromNib()
    configureTitlebar()
    configureInputSourceHandling()
  }

  /// Borderless window: no native titlebar drag region, with AppKit traffic
  /// lights drawn in an overlay above Flutter.
  private func configureTitlebar() {
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    isOpaque = false
    hasShadow = true
    isMovableByWindowBackground = false
    styleMask.remove(.titled)
    styleMask.insert([.resizable, .miniaturizable, .closable, .fullSizeContentView])
    collectionBehavior.insert(.fullScreenPrimary)
    backgroundColor = .clear
    if let content = contentView {
      content.wantsLayer = true
      content.layer?.cornerRadius = 10
      content.layer?.masksToBounds = true

      let host = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false)
      host.isReleasedWhenClosed = false
      trafficButtonHost = host

      guard let close = host.standardWindowButton(.closeButton),
            let minimize = host.standardWindowButton(.miniaturizeButton),
            let zoom = host.standardWindowButton(.zoomButton) else {
        return
      }

      let lights = NSView(frame: .zero)
      lights.translatesAutoresizingMaskIntoConstraints = false
      lights.wantsLayer = true
      lights.layer?.zPosition = 1000
      content.addSubview(lights, positioned: .above, relativeTo: nil)
      NSLayoutConstraint.activate([
        lights.leadingAnchor.constraint(equalTo: content.leadingAnchor),
        lights.topAnchor.constraint(equalTo: content.topAnchor),
        lights.widthAnchor.constraint(equalToConstant: 70),
        lights.heightAnchor.constraint(equalToConstant: 28),
      ])
      trafficOverlay = lights

      for (index, button) in [close, minimize, zoom].enumerated() {
        button.removeFromSuperview()
        button.frame = NSRect(
          x: 7 + CGFloat(index) * 20,
          y: 6,
          width: 14,
          height: 16)
        button.autoresizingMask = []
        button.target = self
        button.action = index == 0
          ? #selector(requestWindowClose(_:))
          : index == 1
          ? #selector(NSWindow.miniaturize(_:))
          : #selector(NSWindow.toggleFullScreen(_:))
        lights.addSubview(button)
      }
      DispatchQueue.main.async { [weak self, weak content] in
        guard let self, let content, self.trafficOverlay != nil else { return }
        content.addSubview(lights, positioned: .above, relativeTo: nil)
        lights.layer?.zPosition = 1000
      }
    }

    let center = NotificationCenter.default
    fullScreenObservers.append(
      center.addObserver(
        forName: NSWindow.willEnterFullScreenNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        self?.trafficOverlay?.isHidden = true
        self?.contentView?.layer?.cornerRadius = 0
      })
    fullScreenObservers.append(
      center.addObserver(
        forName: NSWindow.didExitFullScreenNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        self?.trafficOverlay?.isHidden = false
        self?.contentView?.layer?.cornerRadius = 10
        self?.bringTrafficOverlayToFront()
      })
    fullScreenObservers.append(
      center.addObserver(
        forName: NSWindow.didBecomeKeyNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        self?.bringTrafficOverlayToFront()
      })
    fullScreenObservers.append(
      center.addObserver(
        forName: NSWindow.didResignKeyNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        self?.bringTrafficOverlayToFront()
      })
    fullScreenObservers.append(
      center.addObserver(
        forName: NSWindow.didResizeNotification,
        object: self,
        queue: .main
      ) { [weak self] _ in
        self?.bringTrafficOverlayToFront()
      })

    installWindowDragMonitor()
  }

  @objc private func requestWindowClose(_ sender: Any?) {
    windowChannel?.invokeMethod("requestClose", arguments: nil)
  }

  override func performClose(_ sender: Any?) {
    requestWindowClose(sender)
  }

  private func bringTrafficOverlayToFront() {
    guard let overlay = trafficOverlay, let content = contentView else { return }
    content.addSubview(overlay, positioned: .above, relativeTo: nil)
    overlay.layer?.zPosition = 1000
  }

  private func decodePlatformImage(path: String) -> Data? {
    let url = URL(fileURLWithPath: path)
    guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
          let bytes = values.fileSize,
          bytes > 0,
          bytes <= 50 * 1024 * 1024,
          let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
      return nil
    }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: 4096,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(
      source, 0, options as CFDictionary) else {
      return nil
    }
    return NSBitmapImageRep(cgImage: image).representation(
      using: .png, properties: [:])
  }

  private func beginWindowDrag() {
    guard !windowDragActive else { return }
    windowDragActive = true
    windowDragMouseStart = NSEvent.mouseLocation
    windowDragOrigin = frame.origin
  }

  private func installWindowDragMonitor() {
    guard dragMonitor == nil else { return }
    dragMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
    ) { [weak self] event in
      guard let self else { return event }
      if event.type == .leftMouseDown {
        // A new click always ends any stale drag before Flutter decides
        // whether this point is a drag region.
        self.windowDragActive = false
        return event
      }
      guard self.windowDragActive else { return event }
      if event.type == .leftMouseUp {
        self.windowDragActive = false
        return event
      }
      let current = NSEvent.mouseLocation
      let origin = NSPoint(
        x: self.windowDragOrigin.x + current.x - self.windowDragMouseStart.x,
        y: self.windowDragOrigin.y + current.y - self.windowDragMouseStart.y
      )
      self.setFrameOrigin(origin)
      return nil
    }
  }

  deinit {
    let center = NotificationCenter.default
    fullScreenObservers.forEach(center.removeObserver)
    inputSourceObservers.forEach(center.removeObserver)
    if let dragMonitor {
      NSEvent.removeMonitor(dragMonitor)
    }
  }

  private func configureInputSourceHandling() {
    let center = NotificationCenter.default
    let restore: (Notification) -> Void = { [weak self] _ in
      self?.restorePreviousInputSource()
    }
    let apply: (Notification) -> Void = { [weak self] _ in
      self?.applyAsciiInputIfNeeded()
    }
    inputSourceObservers.append(
      center.addObserver(
        forName: NSApplication.didResignActiveNotification,
        object: nil, queue: .main, using: restore))
    inputSourceObservers.append(
      center.addObserver(
        forName: NSApplication.willTerminateNotification,
        object: nil, queue: .main, using: restore))
    inputSourceObservers.append(
      center.addObserver(
        forName: NSApplication.didBecomeActiveNotification,
        object: nil, queue: .main, using: apply))
    inputSourceObservers.append(
      center.addObserver(
        forName: NSWindow.didResignKeyNotification,
        object: self, queue: .main, using: restore))
    inputSourceObservers.append(
      center.addObserver(
        forName: NSWindow.didBecomeKeyNotification,
        object: self, queue: .main, using: apply))
  }

  private func inputSourceId(_ source: TISInputSource?) -> String? {
    guard let source,
          let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID)
    else { return nil }
    return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
  }

  private func inputSourceIsASCIICapable(_ source: TISInputSource?) -> Bool {
    guard let source,
          let raw = TISGetInputSourceProperty(
            source, kTISPropertyInputSourceIsASCIICapable)
    else { return false }
    return CFBooleanGetValue(
      Unmanaged<CFBoolean>.fromOpaque(raw).takeUnretainedValue())
  }

  private func inputSourceIsInputMethod(_ source: TISInputSource?) -> Bool {
    guard let source,
          let raw = TISGetInputSourceProperty(
            source, kTISPropertyInputSourceType)
    else { return false }
    let type = Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
    return type == (kTISTypeKeyboardInputMode as String) ||
      type == (kTISTypeKeyboardInputMethodWithoutModes as String) ||
      type == (kTISTypeKeyboardInputMethodModeEnabled as String)
  }

  private func cancelPendingInputRestores() {
    inputRestoreGeneration &+= 1
  }

  private func setAsciiInput(_ ascii: Bool) {
    asciiInputWanted = ascii
    if ascii {
      applyAsciiInputIfNeeded()
    } else {
      restorePreviousInputSource()
    }
  }

  private func applyAsciiInputIfNeeded() {
    if NSApp.isActive {
      cancelPendingInputRestores()
    }
    guard asciiInputWanted, NSApp.isActive, isKeyWindow else { return }
    let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
    if inputSourceIsASCIICapable(current) { return }
    if previousInputSource == nil {
      previousInputSource = current
    }
    guard let layout =
      TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue()
    else { return }
    selectedAsciiInputSource = layout
    TISSelectInputSource(layout)
  }

  private func restorePreviousInputSource() {
    guard let previous = previousInputSource else { return }
    let previousId = inputSourceId(previous)
    let previousIsInputMethod = inputSourceIsInputMethod(previous)
    let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
    let selected = selectedAsciiInputSource
    let selectedId = inputSourceId(selected)
    // Keep a manual input source change made while the terminal was focused.
    if selected == nil || inputSourceId(current) == selectedId {
      if !NSApp.isActive, previousIsInputMethod,
         let previousId, let selectedId, previousId != selectedId {
        // Ask the newly focused app to switch (TSM) once activation settles.
        // macOS 26 can visually select an input method via TIS while its IMK
        // controller never activates, leaving raw Latin typing behind.
        scheduleInputRestoreRetries(
          previous: previous, previousId: previousId, selectedId: selectedId,
          inputMethod: true)
      } else {
        let status = TISSelectInputSource(previous)
        // macOS can apply the next app's remembered source right after this
        // notification; re-assert the restore once that transition settles.
        if !NSApp.isActive, status == noErr,
           let previousId, let selectedId, previousId != selectedId {
          scheduleInputRestoreRetries(
            previous: previous, previousId: previousId, selectedId: selectedId,
            inputMethod: previousIsInputMethod)
        }
      }
    }
    previousInputSource = nil
    selectedAsciiInputSource = nil
  }

  private func scheduleInputRestoreRetries(
    previous: TISInputSource, previousId: String, selectedId: String,
    inputMethod: Bool
  ) {
    cancelPendingInputRestores()
    let generation = inputRestoreGeneration
    for delay in [0.05, 0.15, 0.35] {
      DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
        guard let self, self.inputRestoreGeneration == generation,
              !NSApp.isActive else { return }
        let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        let currentId = self.inputSourceId(current)
        if currentId != selectedId && currentId != previousId { return }
        if inputMethod {
          if selectInputSourceInFocusedApp(previous) {
            self.cancelPendingInputRestores()
            return
          }
          if currentId == previousId { return }
          guard currentId == selectedId else { return }
          TISSelectInputSource(previous)
          return
        }
        if currentId == previousId { return }
        guard currentId == selectedId else { return }
        TISSelectInputSource(previous)
      }
    }
  }

  private func registerShowHotKey() {
    guard showHotKeyRef == nil else { return }
    var hotKeyID = EventHotKeyID(signature: OSType(0x57544552), id: 1)
    let status = RegisterEventHotKey(
      UInt32(kVK_Space), UInt32(cmdKey | shiftKey), hotKeyID,
      GetApplicationEventTarget(), 0, &showHotKeyRef)
    guard status == noErr else {
      showHotKeyRef = nil
      return
    }
    var eventType = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard),
      eventKind: UInt32(kEventHotKeyPressed))
    let context = Unmanaged.passUnretained(self).toOpaque()
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, _, userData -> OSStatus in
        guard let userData else { return noErr }
        DispatchQueue.main.async {
          let window = Unmanaged<MainFlutterWindow>
            .fromOpaque(userData).takeUnretainedValue()
          window.makeKeyAndOrderFront(nil)
          NSApp.activate(ignoringOtherApps: true)
        }
        return noErr
      },
      1, &eventType, context, &showHotKeyHandler)
  }

  private func openDetachedWindow(payload: String, title: String) -> Bool {
    let project = FlutterDartProject()
    project.dartEntrypointArguments = ["--wterm-detached", payload]
    let controller = FlutterViewController(project: project)
    RegisterGeneratedPlugins(registry: controller)

    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 900, height: 620),
      styleMask: [.titled, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false)
    window.title = title
    window.contentViewController = controller
    window.minSize = NSSize(width: 520, height: 360)
    window.isReleasedWhenClosed = false
    window.center()

    let channel = FlutterMethodChannel(
      name: "dev.wterm/detached-window",
      binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self, weak window] call, result in
      if call.method == "close" {
        DispatchQueue.main.async { window?.close() }
        result(nil)
      } else if call.method == "returnToMain" {
        guard let args = call.arguments as? [String: Any],
              let payload = args["payload"] as? String,
              let main = self?.mainFlutterController else {
          result(false)
          return
        }
        let mainChannel = FlutterMethodChannel(
          name: "dev.wterm/biometrics",
          binaryMessenger: main.engine.binaryMessenger)
        mainChannel.invokeMethod("attachTerminalWindow", arguments: ["payload": payload]) { value in
          let accepted = (value as? Bool) ?? false
          if accepted {
            DispatchQueue.main.async { window?.close() }
          }
          result(accepted)
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    detachedWindows.append(window)
    detachedChannels.append(channel)
    window.makeKeyAndOrderFront(nil)
    return true
  }

  /// Closing the last window keeps the process and SSH sessions alive. The
  /// Dock icon (applicationShouldHandleReopen) brings the same window back.
  override func close() {
    orderOut(nil)
  }
}
