import Foundation

/// Va dentro de todos los ejecutables de prueba, junto a `sin_ventanas.m`. Cada comprobación (y cada historia) lo llama: el tope para
/// cerrarse solo cuenta desde la última que avanzó, así un Mac cargado no corta una prueba que sigue y una parada no se queda.
let secondsWithoutAdvance = ProcessInfo.processInfo.environment["CHECKS_LIMIT"].flatMap(UInt32.init) ?? 90
/// Antes de esperar a otros procesos de prueba, que llevan su propio tope: la siguiente comprobación vuelve a poner el de este.
func waitingForOthers() { alarm(0) }
func advanced() { if secondsWithoutAdvance > 0 { alarm(secondsWithoutAdvance) } }

/// Los límites de tiempo hablan de este Mac sin nadie más trabajando. Con `DEEPWORK_TIMES=off` (GitHub, o dos trabajos a la vez) son diez
/// veces mayores: un desastre sigue fallando y el trabajo de al lado no.
let judgesTimes = ProcessInfo.processInfo.environment["DEEPWORK_TIMES"] != "off"
func inTime(_ taken: Double, under limit: Double) -> Bool { taken < (judgesTimes ? limit : limit * 10) }
