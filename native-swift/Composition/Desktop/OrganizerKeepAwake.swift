import AppKit
import PowerAdapter
import PowerUI

/// «Mantener despierto» behind the notch's cup: the controller (IOKit assertions, the lid lock) and its menu. Built only
/// by `DesktopProduction`. Each launch starts at «Dormir con normalidad»: a mode never outlives the app that asked for it.
/// With the mode off it holds nothing, observes nothing and owns no timer (`KeepAwakeController`).
@MainActor final class OrganizerKeepAwake {
    let controller: KeepAwakeController
    private var menu: KeepAwakeMenu?
    /// A mode is on (the cup fills); called on every status change.
    var changed: (Bool) -> Void = { _ in }

    init(controller: KeepAwakeController = KeepAwakeController()) {
        self.controller = controller
        // The controller calls back on the main thread (the lid lock and the IOPS/thermal notices hop there).
        controller.onChange = { [weak self] status in MainActor.assumeIsolated { self?.changed(status.requested != .off) } }
    }

    var isOn: Bool { controller.status.requested != .off }

    /// The menu for one press, from the status right now.
    func currentMenu() -> NSMenu {
        let menu = self.menu ?? KeepAwakeMenu { [weak self] mode in
            guard let self else { return }
            self.controller.request(mode)
            self.changed(self.isOn)
        }
        self.menu = menu
        let status = controller.status
        var failure: String?
        if case .failed(let reason) = status.lidLock { failure = reason }
        menu.update(requested: status.requested, decision: status.decision, lidFailure: failure)
        return menu.menu
    }

    /// Quitting releases everything (the assertion and the lid lock go with the process anyway).
    func stop() { controller.request(.off) }
}
