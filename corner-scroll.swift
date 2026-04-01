// corner-scroll: macOS corner scroll daemon
// Bottom-left corner scroll  → brightness (native HUD)
// Bottom-right corner scroll → volume     (native HUD)
//
// Build: swiftc corner-scroll.swift -o corner-scroll -framework AppKit -framework CoreGraphics
// Run:   ./corner-scroll

import AppKit
import CoreGraphics

// ────────────────────────────────────────────────
// MARK: Constants
// ────────────────────────────────────────────────

let kCornerThreshold: CGFloat = 30.0
let kThrottleInterval: Double = 0.02   // 10ms between actions

// NX media key types (from IOKit/hidsystem/ev_keymap.h)
let NX_KEYTYPE_SOUND_UP:       Int32 = 0
let NX_KEYTYPE_SOUND_DOWN:     Int32 = 1
let NX_KEYTYPE_BRIGHTNESS_UP:  Int32 = 2
let NX_KEYTYPE_BRIGHTNESS_DOWN: Int32 = 3

// NX_SUBTYPE_AUX_CONTROL_BUTTONS
let NX_SUBTYPE_AUX_CONTROL_BUTTONS: Int16 = 8

// ────────────────────────────────────────────────
// MARK: State
// ────────────────────────────────────────────────

var lastActionTime: Double = 0
var globalEventTap: CFMachPort? = nil

// ────────────────────────────────────────────────
// MARK: Accessibility permission
// ────────────────────────────────────────────────

func ensureAccessibility() {
    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    if AXIsProcessTrustedWithOptions(opts) { return }
    print("[corner-scroll] Accessibility permission required.")
    print("[corner-scroll] Grant access in: System Settings > Privacy & Security > Accessibility")
    print("[corner-scroll] Waiting (checking every 5s)...")
    while !AXIsProcessTrusted() {
        Thread.sleep(forTimeInterval: 5)
    }
    print("[corner-scroll] Accessibility permission granted.")
}

// ────────────────────────────────────────────────
// MARK: Media key simulation
// Simulates pressing a hardware media/function key, which:
//   • adjusts volume / brightness through the native path
//   • triggers the native HUD overlay (speaker icon, brightness sun)
// ────────────────────────────────────────────────

func pressMediaKey(_ keyType: Int32, fine: Bool = false) {
    // fine=true (Option held): Shift+Option → 1/4 step (≈1.56%)
    // fine=false: normal step (≈6.25%)
    let modifiers: NSEvent.ModifierFlags = fine ? [.shift, .option] : []
    for keyDown in [true, false] {
        var flags = modifiers
        flags.insert(NSEvent.ModifierFlags(rawValue: keyDown ? 0xa00 : 0xb00))
        let data1 = Int((keyType << 16) | (keyDown ? 0x0a00 : 0x0b00))
        guard let event = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            subtype: NX_SUBTYPE_AUX_CONTROL_BUTTONS,
            data1: data1,
            data2: -1
        ) else { continue }
        event.cgEvent?.post(tap: .cghidEventTap)
    }
}

func sendVolumeKey(up: Bool, fine: Bool) {
    pressMediaKey(up ? NX_KEYTYPE_SOUND_UP : NX_KEYTYPE_SOUND_DOWN, fine: fine)
}

func sendBrightnessKey(up: Bool, fine: Bool) {
    pressMediaKey(up ? NX_KEYTYPE_BRIGHTNESS_UP : NX_KEYTYPE_BRIGHTNESS_DOWN, fine: fine)
}

// ────────────────────────────────────────────────
// MARK: Corner detection
// CG coordinate space: origin = top-left of primary display, y increases downward
// ────────────────────────────────────────────────

enum Corner { case bottomLeft, bottomRight, none }

func detectCorner(pos: CGPoint, displayID: CGDirectDisplayID) -> Corner {
    let b = CGDisplayBounds(displayID)
    let inLeft   = pos.x < b.minX + kCornerThreshold
    let inRight  = pos.x > b.maxX - kCornerThreshold
    let inBottom = pos.y > b.maxY - kCornerThreshold
    if inBottom && inLeft  { return .bottomLeft  }
    if inBottom && inRight { return .bottomRight }
    return .none
}

// ────────────────────────────────────────────────
// MARK: CGEvent tap callback
// ────────────────────────────────────────────────

let eventCallback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = globalEventTap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }

    guard type == .scrollWheel else {
        return Unmanaged.passUnretained(event)
    }

    // Ignore trackpad momentum scroll
    guard event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0 else {
        return Unmanaged.passUnretained(event)
    }

    // Throttle
    let now = CFAbsoluteTimeGetCurrent()
    guard now - lastActionTime >= kThrottleInterval else {
        return Unmanaged.passUnretained(event)
    }

    // With natural scrolling ON: finger up → pointDelta < 0; negate so up = positive
    let delta = -event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
    guard abs(delta) > 0.5 else {
        return Unmanaged.passUnretained(event)
    }

    let pos = event.location
    var displays = [CGDirectDisplayID](repeating: 0, count: 8)
    var count: UInt32 = 0
    CGGetDisplaysWithPoint(pos, 8, &displays, &count)
    let displayID = count > 0 ? displays[0] : CGMainDisplayID()

    let corner = detectCorner(pos: pos, displayID: displayID)
    guard corner != .none else {
        return Unmanaged.passUnretained(event)
    }

    lastActionTime = now
    let up = delta > 0
    let fine = event.flags.contains(.maskAlternate)  // Option held → fine grain

    switch corner {
    case .bottomLeft:  sendBrightnessKey(up: up, fine: fine)
    case .bottomRight: sendVolumeKey(up: up, fine: fine)
    case .none: break
    }

    return Unmanaged.passUnretained(event)
}

// ────────────────────────────────────────────────
// MARK: Main
// ────────────────────────────────────────────────

// Initialize AppKit (required for NSEvent.otherEvent); no dock icon
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

print("[corner-scroll] Starting — PID \(ProcessInfo.processInfo.processIdentifier)")
print("[corner-scroll]   Bottom-left  + scroll → brightness (native HUD)")
print("[corner-scroll]   Bottom-right + scroll → volume     (native HUD)")
print("[corner-scroll]   Corner zone: \(Int(kCornerThreshold))px  |  throttle: \(Int(kThrottleInterval * 1000))ms")

ensureAccessibility()

let eventMask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
guard let tap = CGEvent.tapCreate(
    tap: .cghidEventTap,
    place: .headInsertEventTap,
    options: .listenOnly,
    eventsOfInterest: eventMask,
    callback: eventCallback,
    userInfo: nil
) else {
    print("[corner-scroll] Fatal: could not create CGEvent tap. Check Accessibility permission.")
    exit(1)
}

globalEventTap = tap
let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
CGEvent.tapEnable(tap: tap, enable: true)

print("[corner-scroll] Running. Press Ctrl+C to stop.\n")
CFRunLoopRun()
