import Foundation

/// Va dentro de todos los ejecutables de prueba, junto a `sin_ventanas.m`. Cada comprobación (y cada historia) lo llama: el tope para
/// cerrarse solo cuenta desde la última que avanzó, así un Mac cargado no corta una prueba que sigue y una parada no se queda.
let secondsWithoutAdvance = ProcessInfo.processInfo.environment["CHECKS_LIMIT"].flatMap(UInt32.init) ?? 90
/// Antes de esperar a otros procesos de prueba, que llevan su propio tope: la siguiente comprobación vuelve a poner el de este.
func waitingForOthers() { alarm(0) }
func advanced(_ name: String = "") {
    if secondsWithoutAdvance > 0 { alarm(secondsWithoutAdvance) }
    timed(name)
}

/// Los límites de tiempo hablan de este Mac sin nadie más trabajando. Con `DEEPWORK_TIMES=off` (GitHub, o dos trabajos a la vez) son diez
/// veces mayores: un desastre sigue fallando y el trabajo de al lado no.
let judgesTimes = ProcessInfo.processInfo.environment["DEEPWORK_TIMES"] != "off"
func inTime(_ taken: Double, under limit: Double) -> Bool { taken < (judgesTimes ? limit : limit * 10) }

/// `CHECKS_TIMES=archivo`: lo que se tardó hasta cada comprobación y cuánto de ello trabajando; el resto fue esperar.
private let times: UnsafeMutablePointer<FILE>? = ProcessInfo.processInfo.environment["CHECKS_TIMES"].flatMap { fopen($0, "a") }
nonisolated(unsafe) private var lastTime = (wall: clock_gettime_nsec_np(CLOCK_UPTIME_RAW), work: clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID))
private func timed(_ name: String) {
    guard let times else { return }
    let before = lastTime  // Antes que «ahora»: la primera vez se crea al leerlo.
    let now = (wall: clock_gettime_nsec_np(CLOCK_UPTIME_RAW), work: clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID))
    fputs("\((now.wall - before.wall) / 1_000_000)\t\((now.work - before.work) / 1_000_000)\t\(name)\n", times); fflush(times)
    lastTime = now
}

/// Una parte de un grupo: no depende de las demás.
typealias Part = (name: String, run: () throws -> Void)
/// La que se está haciendo; va en cada comprobación del informe.
nonisolated(unsafe) var currentPart = ""
/// Con `CHECKS_TURNS=carpeta` se reparten las partes entre varios procesos: cada uno coge la siguiente que nadie tenga y apunta cuántas
/// comprobaciones hizo, que `verify.py` cuadra con los informes. Sin ella, todas aquí y en orden. `CHECKS_ONLY=parte` hace solo esa.
func inTurns(_ parts: [Part], counting count: () -> Int) throws {
    let environment = ProcessInfo.processInfo.environment, only = environment["CHECKS_ONLY"]
    let names = parts.map(\.name), chosen = parts.filter { only == nil || $0.name == only }
    guard Set(names).count == names.count, !chosen.isEmpty else { throw NSError(domain: "no hay una parte «\(only ?? "")»: \(names.joined(separator: ", "))", code: 1) }
    guard let folder = environment["CHECKS_TURNS"] else { for part in chosen { currentPart = part.name; try part.run() }; return }
    func note(_ file: String, _ text: String) throws { try Data(text.utf8).write(to: URL(fileURLWithPath: folder + "/" + file), options: .atomic) }
    try note("partes", chosen.map(\.name).joined(separator: "\n"))
    for (index, part) in chosen.enumerated() {
        let taken = open(folder + "/\(index)", O_CREAT | O_EXCL | O_WRONLY, 0o600)
        guard taken >= 0 else { continue }
        close(taken)
        let before = count(); currentPart = part.name
        try part.run()
        try note("\(index).hecha", "\(count() - before)")
    }
}
/// El informe de cada proceso, para que no se pisen.
let reportName = "native-module" + (ProcessInfo.processInfo.environment["CHECKS_PART"].map { "-" + $0 } ?? "") + ".json"
