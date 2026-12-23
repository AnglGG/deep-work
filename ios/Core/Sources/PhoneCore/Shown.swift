import Observation

/// A value the screen draws, told of once it is there. `@Observable` tells before keeping it, and SwiftUI may draw in that very instant: it
/// reads the old value, takes it for seen, and nobody tells it of the new one («Deshacer» left the block drawn at the hour it had been taken
/// from). For a class that is `Observable` without the macro: what is not `@Shown` is never redrawn, so forgetting it shows at once.
@MainActor @propertyWrapper public final class Shown<Value: Equatable>: Observable {
    private let registrar = ObservationRegistrar()
    private var value: Value
    public init(wrappedValue: Value) { value = wrappedValue }
    public var wrappedValue: Value {
        get { registrar.access(self, keyPath: \.wrappedValue); return value }
        set {
            let same = newValue == value
            value = newValue
            if !same { Telling.of(self) { self.registrar.withMutation(of: self, keyPath: \.wrappedValue) {} } }
        }
    }
}

/// Several values that change at once: nobody is told of any until all are there, so no view draws half a change.
@MainActor public enum Telling {
    private static var depth = 0, waiting: [(id: ObjectIdentifier, tell: () -> Void)] = []
    fileprivate static func of(_ value: AnyObject, _ tell: @escaping () -> Void) {
        let id = ObjectIdentifier(value)
        if depth == 0 { tell() } else if !waiting.contains(where: { $0.id == id }) { waiting.append((id, tell)) }
    }
    /// `telling` surrounds the notice (its animation). One inside another tells with the outer one.
    public static func together<T>(_ telling: (() -> Void) -> Void = { $0() }, _ body: () throws -> T) rethrows -> T {
        depth += 1
        defer {
            depth -= 1
            if depth == 0, !waiting.isEmpty { let all = waiting; waiting = []; telling { all.forEach { $0.tell() } } }
        }
        return try body()
    }
}
