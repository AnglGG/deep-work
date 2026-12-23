import AppKit
import ApplicationServices

/// What is asked of the app in front; the checks answer it themselves.
protocol FrontAsking: Sendable {
    /// A text property through Apple Events; nil when it is not one text, the app does not answer or the permission is missing.
    func ask(_ path: FrontPath) -> String?
    /// Its focused window through Accessibility, with the web pages in it when asked; nil without the permission.
    func window(pages: Bool) -> FrontWindow?
}
struct FrontWindow { var title = "", document: String?, pages: [(url: String, title: String)] = [] }

/// «URL of active tab of window 1», as four-letter codes from the outside in.
struct FrontPath: Hashable, Sendable {
    enum Step: Hashable, Sendable { case first(String), property(String) }
    private(set) var steps: [Step] = []
    static let root = FrontPath()
    static func first(_ kind: String) -> FrontPath { FrontPath(steps: [.first(kind)]) }
    func property(_ code: String) -> FrontPath { FrontPath(steps: steps + [.property(code)]) }

    private static func code(_ text: String) -> OSType { text.utf8.reduce(0) { $0 << 8 | OSType($1) } }
    /// The object specifier an Apple Event carries.
    var descriptor: NSAppleEventDescriptor {
        steps.reduce(NSAppleEventDescriptor.null()) { container, step in
            let record = NSAppleEventDescriptor.record()
            func set(_ value: NSAppleEventDescriptor, _ key: String) { record.setDescriptor(value, forKeyword: Self.code(key)) }
            switch step {
            case let .first(kind):
                set(NSAppleEventDescriptor(typeCode: Self.code(kind)), "want"); set(NSAppleEventDescriptor(enumCode: Self.code("indx")), "form")
                set(NSAppleEventDescriptor(int32: 1), "seld")
            case let .property(name):
                set(NSAppleEventDescriptor(typeCode: Self.code("prop")), "want"); set(NSAppleEventDescriptor(enumCode: Self.code("prop")), "form")
                set(NSAppleEventDescriptor(typeCode: Self.code(name)), "seld")
            }
            set(container, "from")
            return record.coerce(toDescriptorType: Self.code("obj ")) ?? record
        }
    }
    func event(to target: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(eventClass: Self.code("core"), eventID: Self.code("getd"), targetDescriptor: target,
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(descriptor, forKeyword: Self.code("----"))
        return event
    }
}

/// The real one. It never makes macOS ask: without the permission, it has no answer.
struct FrontApp: FrontAsking {
    let pid: pid_t
    static let timeout: TimeInterval = 0.3

    func ask(_ path: FrontPath) -> String? {
        // `kAEDoNotPromptForUserConsent`: not allowed yet is an error (-1744), never a dialog.
        let options: NSAppleEventDescriptor.SendOptions = [.waitForReply, .neverInteract, .init(rawValue: UInt(kAEDoNotPromptForUserConsent))]
        guard let reply = try? path.event(to: NSAppleEventDescriptor(processIdentifier: pid)).sendEvent(options: options, timeout: Self.timeout),
              var value = reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)) else { return nil }
        // Several messages or files selected are no one thing.
        if value.descriptorType == DescType(typeAEList) { guard value.numberOfItems == 1, let only = value.atIndex(1) else { return nil }; value = only }
        guard let text = value.stringValue, !text.isEmpty else { return nil }
        return text
    }

    func window(pages: Bool) -> FrontWindow? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Float(Self.timeout))
        guard let window = Self.element(app, kAXFocusedWindowAttribute) else { return nil }
        var found = FrontWindow(title: Self.text(window, kAXTitleAttribute) ?? "", document: Self.text(window, kAXDocumentAttribute))
        guard pages else { return found }
        // Down from the window, level by level; what is inside a page is not looked at.
        var level = [window], seen = 0
        while !level.isEmpty, seen < 600 {
            var next: [AXUIElement] = []
            for element in level {
                seen += 1
                if Self.text(element, kAXRoleAttribute) == "AXWebArea" {
                    guard let url = Self.text(element, "AXURL") else { continue }
                    for title in [Self.text(element, kAXTitleAttribute), Self.text(element, kAXDescriptionAttribute)].compactMap({ $0 }) { found.pages.append((url, title)) }
                } else { next += Self.value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
            }
            level = next
        }
        return found
    }
    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
    private static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = value(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    private static func text(_ element: AXUIElement, _ name: String) -> String? {
        let value = value(element, name)
        return value as? String ?? (value as? URL)?.absoluteString
    }
}
