import AppKit

/// The dial's render state and every transition of it, apart from drawing: the image shown (and the frame it counts
/// as drawn), the frame on the GPU (one at most), a frame rendered off the main thread that waits for a draw, and the
/// generation that tells a late frame from a newer one. `NativeDial.draw` asks it what to do with the frame it wants
/// and reports back what happened; nothing here touches a view or Metal, so each transition is checked on its own.
struct DialFrames {
    /// The frame on the GPU, if any: a rolling frame, or the settled frame that ends a roll (or a slide's new frame).
    enum InFlight: Equatable { case none, rolling, ending }
    /// What a draw does about the frame it wants, decided from the render state alone.
    enum Step: Equatable {
        /// Render it off the main thread; the shown image stays until it arrives.
        case renderInBackground(InFlight)
        /// A frame is on the GPU and this one must not wait behind it: drop that one, keep the shown image, and
        /// render this one on the draw its completion asks for.
        case dropInFlight
        /// Render it now on the main thread.
        case renderNow
        /// Already shown: what is shown counts as drawn.
        case markDrawn
        /// Wait: a frame on the GPU will ask for the next draw.
        case wait
    }
    /// What the draw must do after planning: start a background render stamped with a generation, render now, or
    /// nothing more than drawing the image shown.
    enum Action: Equatable { case renderInBackground(generation: Int, kind: InFlight), renderNow, drawShown }
    /// What a finished background render means for the dial.
    enum Completion: Equatable {
        /// Something newer came since (a frame drawn on the main thread, a retarget, a settle): dropped.
        case stale
        /// Kept until the next draw puts it on screen.
        case arrived
        /// A rolling frame failed: the roll ends and its settled frame is tried once, like any frame ending a roll.
        case rollingFailed
        /// The settled frame failed off the main thread: reported like a failure on it.
        case settledFailed
    }
    typealias Arrived = (image: NSImage, key: String, text: String, roll: DialScreen.Roll?, generation: Int)

    private(set) var inFlight = InFlight.none
    /// A frame rendered off the main thread and not drawn yet.
    var arrived: Arrived?
    /// Bumped by anything that makes a frame on the GPU or waiting for a draw out of date.
    private(set) var generation = 0
    /// The text the last frame actually showed (editor text while editing); rolls start from it.
    var drawnText: String?
    /// Rolling glyphs of the last frame actually drawn; a retarget starts from these, not from computed ones.
    var drawnRoll: DialScreen.Roll?
    var image: NSImage?
    var imageKey = ""
    var error: Error?

    /// - wanted/shown: the key of the frame wanted and of the image shown.
    /// - rolling: the wanted frame shows a roll; ending: it is the settled frame that ends one (`drawnRoll` set).
    /// - gliding: the dial is sliding (Start, Finish), often to a new size: its new frame renders off the main thread like
    ///   the frame ending a roll, and the previous image, carried by the slide, stays shown until it arrives.
    /// - background: renders may go off the main thread (a visible window, or a check forcing it).
    static func step(wanted: String, shown: String, rolling: Bool, ending: Bool, gliding: Bool = false, background: Bool,
                     inFlight: InFlight) -> Step {
        guard wanted != shown else { return inFlight == .none ? .markDrawn : .wait }
        // Rolling frames, the frame ending a roll and a sliding dial's frame render off the main thread, one at a
        // time: the main thread never waits for the GPU then. (A drag while the frame ending a roll is in flight comes
        // here too, and keeps that frame: its completion asks for the next draw.)
        if (rolling || ending || gliding) && background { return inFlight == .none ? .renderInBackground(rolling ? .rolling : .ending) : .wait }
        // Any other change (dragging, editing, the running clock) never waits on the main thread: drawn now, or, with a
        // frame in flight, that frame is dropped and this one is drawn on the draw its completion asks for.
        return inFlight == .none ? .renderNow : .dropInFlight
    }

    /// A frame that arrived from the background is put on screen by this draw, and from now on counts as drawn,
    /// unless something newer (a retarget, a frame drawn on the main thread) came since.
    mutating func adoptArrived() {
        guard let frame = arrived else { return }
        arrived = nil
        guard frame.generation == generation else { return }
        image = frame.image; imageKey = frame.key; error = nil
        drawnText = frame.text; drawnRoll = frame.roll
    }

    /// Decides what to do with the frame wanted and applies it to the state.
    mutating func plan(key: String, text: String, roll: DialScreen.Roll?, ending: Bool, gliding: Bool, background: Bool) -> Action {
        switch Self.step(wanted: key, shown: imageKey, rolling: roll != nil, ending: ending, gliding: gliding,
                         background: background, inFlight: inFlight) {
        case .renderInBackground(let kind):
            // The previous frame stays shown until this one arrives; the newest wanted frame is requested then.
            inFlight = kind
            return .renderInBackground(generation: generation, kind: kind)
        case .dropInFlight:
            // Rendering here would first wait for the frame on the GPU and then for its own.
            generation += 1
            return .drawShown
        case .renderNow:
            generation += 1
            return .renderNow
        case .markDrawn:
            drawnText = text; drawnRoll = roll
            return .drawShown
        case .wait:
            return .drawShown
        }
    }

    /// A frame rendered now on the main thread is shown, and counts as drawn.
    mutating func shown(_ result: Result<NSImage, Error>, key: String, text: String, roll: DialScreen.Roll?) {
        switch result {
        case .success(let rendered): image = rendered; error = nil
        case .failure(let failure): image = nil; error = failure
        }
        imageKey = key; drawnText = text; drawnRoll = roll
    }

    /// A background render started at `started` finished (`rendered` nil when it failed).
    mutating func completed(_ rendered: NSImage?, started: Int, kind: InFlight, key: String, text: String,
                            roll: DialScreen.Roll?) -> Completion {
        inFlight = .none
        guard started == generation else { return .stale }
        guard let rendered else { return kind == .rolling ? .rollingFailed : .settledFailed }
        // Shown, and so counted as drawn, only when the next draw puts it on screen.
        arrived = (rendered, key, text, roll, started)
        return .arrived
    }

    /// After a rolling frame failed and the roll settled: the settled frame is wanted next, off the main thread like
    /// any frame ending a roll (an empty drawn roll: no digit displaced, so a later roll starts from the digits shown),
    /// so a one-off GPU failure is never reported for a state not tried.
    mutating func retrySettled() {
        if drawnRoll == nil { drawnRoll = DialScreen.Roll(cells: [:]) }
    }

    /// The settled frame failed off the main thread: kept until the inputs change, so a lasting GPU failure is
    /// reported once instead of retried on every draw.
    mutating func failedSettled(key settledKey: String, text: String, error failure: Error) {
        image = nil; imageKey = settledKey; error = failure
        drawnText = text; drawnRoll = nil
    }

    /// A rolling frame on the GPU or waiting for a draw.
    var rollPending: Bool { arrived?.roll != nil || inFlight == .rolling }

    /// Something newer than any frame on the GPU or waiting for a draw: a retarget, or a roll settled or cancelled.
    /// `dropArrived` also forgets the frame waiting for a draw, so no image stays held for a draw that may not come.
    mutating func supersede(dropArrived: Bool = false) {
        generation += 1
        if dropArrived { arrived = nil }
    }
}
