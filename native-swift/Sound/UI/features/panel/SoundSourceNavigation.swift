import AppKit

extension SoundPanel {
    func navigateSource(index: Int?, code: UInt16) {
        let buttons: [NSButton] = (index.map { $0 < 3 } ?? false) ? Array(choices.prefix(3)) :
            [noise, choices[3], choices[4], choices[5]]
        let selected: NSButton = index.map { choices[$0] } ?? noise
        guard let position = buttons.firstIndex(of: selected) else { return }
        let target = code == 115 ? 0 : code == 119 ? buttons.count - 1 :
            (position + ([123, 126].contains(code) ? buttons.count - 1 : 1)) % buttons.count
        let button = buttons[target]
        guard !button.isHidden, button.isEnabled else { return }
        button.performClick(nil); window?.makeFirstResponder(button)
        button.scrollToVisible(button.bounds)
    }
}
