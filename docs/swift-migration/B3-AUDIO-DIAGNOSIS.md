# B3 — diagnóstico de audio (bloqueado por entorno de ejecución)

Responsable: GPT-6.1 Sol, medium/default, sin subdelegación.
Inicio UTC: 2026-10-25T02:54:27Z. Base explícita: `f3cc06be04d219133486db7d2951ba478f7ac30a`.
Medidor una vez al cierre: `/tmp/deepwork-b3-audio-diagnosis-usage.json`.
Ventana compartida: no atribuir su consumo individualmente ni sumar solapamientos.

## Resultado y límite causal

El fallo no requiere código de Deep Work, su fixture, AppKit, WebKit ni su
composición. Un ejecutable independiente reproduce `prepareToPlay:true`,
`play:false`, `currentTime:0` y timeout de unos 15 s en CoreAudio/AQME.
El **mismo ejecutable B2 previamente verde**, sin recompilar, también falla ahora.
No se ha demostrado una regresión de SoundAdapter ni un defecto del WAV.
No se cambia producto/fixture ni se relajan aserciones.

La evidencia localiza el bloqueo en la ruta de salida de audio del entorno de
estos procesos. No determina todavía si depende de la sesión/host de ejecución,
un estado de CoreAudio o un defecto de macOS. No demuestra avería física ni que
96 kHz sea la causa. Tampoco demuestra qué operación restablecería la salida.

## Contrato y seguridad

SoundAdapter posee AVAudioPlayer y comunica estado real; el harness exige inicio,
reloj, pausa, seek y bucles reales con outputMuted. Legacy usa AVAudioPlayer y
registra prepare/play. Ninguno debe fabricar avance de reloj tras `play:false`.
La sonda optativa nueva vive exclusivamente en
`verification/swift-modules/SoundAdapter/diagnostics/`; no la compila el glob
superficial del harness normal ni entra en producto.

Cada ejecución escribe solo su directorio nuevo y rechaza sobrescribirlo.
AVAudioPlayer usa ganancia local cero; el contraste `silent-unity` usa ganancia
local 1 **solo sobre un WAV generado íntegramente con ceros**. La unidad de salida
escribe exclusivamente PCM cero. Ninguno cambia volumen global, dispositivo,
frecuencia, permisos ni servicios. No crea ventanas, pide entrada ni activa apps.
La unidad de salida se inicia/detiene/destruye dentro del proceso diagnóstico.

## Reproducción e hipótesis contrastadas

Artefactos locales completos: `build/b3-audio-diagnosis/` en este worktree.
Todos los casos siguientes devolvieron 1 por fallo real de reproducción.

| Contraste | Observado | Implicación acotada |
| --- | --- | --- |
| B3 original `SoundAdapterChecks` | 11 callbacks offline + import pasan; play falla | Reproduce el síntoma con binario existente, sin compilar |
| Mínimo WAV PCM16 48 kHz mono | prepare true; play false en 15.191 s | No requiere módulos ni ciclo de vida del producto |
| WAV PCM16 96 kHz estéreo | mismo fallo en 15.085 s | Igualar frecuencia/canales de salida no lo resuelve; no aísla cada variable por separado |
| Carga del mismo PCM desde Data | mismo fallo en 15.065 s | No requiere lectura/reapertura del archivo en play |
| Play en worker; runloop principal activo | mismo fallo en 15.080 s | No lo explica únicamente bloquear el hilo principal durante play |
| PCM cero, ganancia local 1 | mismo fallo en 15.212 s | No lo explica únicamente volume=0/outputMuted |
| DefaultOutput AudioUnit, sin AVAudioPlayer/WAV | initialize/start/stop=0; cero callbacks en 1 s | También hay ausencia de render en un consumidor directo; no prueba por sí sola causa interna del SO |
| B2 binario históricamente verde | import pasa; play falla ahora | Contraste temporal sin recompilar ni cambiar software/fixture |

Predicciones usadas: si el defecto fuera exclusivo del producto, la sonda mínima
avanzaría; si fuera conversión de formato, igualar salida lo resolvería; si fuera
runloop, ejecutar play en worker manteniendo el principal activo lo resolvería;
si fuera ganancia cero, PCM cero a ganancia uno avanzaría. Ninguna se cumplió.
No se hacen repeticiones adicionales sin una hipótesis nueva o cambio externo.

### CoreAudio y entorno observados

macOS 27.0.1, build 26A434, arm64. Dispositivo por defecto 70, BuiltInSpeakerDevice,
nominal 96000 Hz, buffer 512 frames, alive=1, hogPID=-1. Durante AudioUnit figura
running=1, frecuencia real ~96000.29 y timestamp válido, pero renderCallbacks=0.
Fuera de reproducción, GetCurrentTime devuelve `1937010544` (`stop`), no un fallo
de lectura del fixture. La actividad del dispositivo no acredita callbacks del cliente.

Log del B3 original, PID 82562:

- `AQMEIO_HAL.cpp:2968 … AudioDeviceStart (err 0)`.
- `AQMEIO.cpp:201 timed out after 15.000s (0 0); suspension count=0`.
- `MEDeviceStreamClient.cpp:453 … client stopping after failed start`.

`original-full-system.log` y `minimal-system.log` conservan el contexto, con
extracto en `minimal-system-extract.txt`. El servidor registra una power assertion
para ese PID durante 15.098 s (`server-original-pid.log`); no hay ausencia total de
conexión al servicio. La sonda es Mach-O arm64 ad hoc sin bundle ni entitlements
(`probe-final-signature.txt`). Una consulta sandbox_check de proceso hermano da 0;
no acredita el sandbox de todos los procesos. Una sonda C no compiló por TAPI del
SDK (arquitectura arm64e.x1); se usó ctypes de solo lectura, sin cambiar toolchain.
No se han ensayado permisos ni cambios de sandbox para ocultar el fallo.

### Contraste histórico verificable

B2 original: worktree `t3-2ef3d870`, run `20261024-222902-049358-f7b00d94`:
21 checks verdes, con inicio/reloj/seek/bucles reales. Summary conserva
passed/snapshotUnchanged/sourcesUnchanged true. Se ejecutó ahora su
`swift-sound-adapter/modules/SoundAdapterChecks` con salida nueva
`build/b3-audio-diagnosis/b2-unchanged-binary`: rojo, import válido y play fallido.

`b2-source-contrast.json` contrasta SHA256 contra los **inputs congelados** B2:
LocalPlayback, NoiseWave, NativeSoundEngine, AudioChecks y Fixture son idénticos
al árbol actual. `artifact-hashes.json` registra binarios y fuentes de sondas;
`b2-original-green.json` copia el informe histórico sin editar su original.
No se reutiliza aquel verde para certificar el audio actual.

### Legacy

Run B3 `20261025-024843-147622-4e516a2e`, en `t3-acde488b`:
`native-audio/native-audio/native-audio-report.json` registra prepare true,
play started false, duration 10, gain 0, playing false, currentTime 0 para white.
El tiempo entre prepare y play-result es ~15.121 s. `startPlayback` llama a
AVAudioPlayer.play y el reloj procede del mismo player: el reloj inmóvil es
consecuencia observada del inicio fallido, no evidencia de un timer JS defectuoso.
No se modificó ni se volvió a ejecutar ese grupo para redescubrir el fallo conocido.

## Evidencia por impacto y entrega

`zsh scripts/check.sh --quick`: retorno 1, run
`20261025-025836-090075-00ad3661`, 67.908 s. Unit 227 y swift-desktop 59 verdes;
swift-sound-adapter falla al iniciar audio. Summary conserva
snapshotUnchanged/sourcesUnchanged true. Los 12 checks previos al fallo del adapter
quedan en su native-module.json; el runner no los cuenta como grupo verde.
No hubo solapamiento de reproducción entre la sonda y el harness: PCM unity
terminó antes del inicio del grupo adapter. No se editaron entradas durante la pasada.

Se revisaron las tres fuentes diagnósticas y el diff; compilación Swift de las
sondas sin warnings, y `git diff --check` verde. Un primer error de compilación
context! en la sonda AudioUnit se corrigió; logs iniciales conservados.
No hay cambios de UI, contratos de producción, composición, tooling o fixtures.

No se registra review verde ni se ejecuta gate final destinado al fallo: feedback
de audio rojo y bloqueo swift-shell conocido de B3. Se entrega diagnóstico dirigido
con verdes conservados, **sin deliveryReady y sin declarar paridad/migración completa**.
No se repite suite completa ni se instala/publica nada.

## Siguiente acción externa mínima

Falta contrastar el mismo binario diagnóstico en una Terminal normal de la misma
sesión macOS, fuera del host T3, conservando salida y dispositivo actuales. Es una
acción diagnóstica externa propuesta, **no ejecutada**, sin garantía de recuperación.
Si avanza allí y no en T3, investigar el contexto de ejecución; si también falla,
el responsable del equipo debe restablecer una salida/sesión macOS funcional fuera
de este encargo. No hay evidencia para exigir cambiar a 48 kHz, resetear coreaudiod,
modificar permisos o elegir una intervención concreta.

Tras un cambio externo documentado, ejecutar una sonda y repetir únicamente audio
afectado y evidencia invalidada; conservar verdes independientes según selector.
Resolver Shell/paridad antes de review/gate `check.sh` sin flags de feedback.

Ejemplo reproducible (directorio de salida siempre nuevo):

```sh
xcrun swiftc -O verification/swift-modules/SoundAdapter/diagnostics/*.swift -o /tmp/DeepWorkAudioProbe
/tmp/DeepWorkAudioProbe /tmp/deepwork-audio-new-unique 48000 1 file
```

Modos adicionales: `data`, `background`, `silent-unity`, `hal`. En `hal`, rate y
channels son etiquetas de invocación: se usa el formato predeterminado de AudioUnit,
no se configura el dispositivo a partir de esos argumentos. El retorno 1 conserva
la reproducción roja; no es una sonda que transforme el fallo en un skip o verde.

Cierre de medición: ejecutado una vez, retorno 0, intervalo UTC
02:54:27–03:01:52, resultado `incomplete`; JSON existente en la ruta indicada.
Incluye actividad simultánea de Codex y Claude: no atribuye consumo a este bloque.
`feedback-current-inputs.json` confirma cero diferencias entre los inputHashes del
feedback y el árbol final; la documentación añadida no invalida esos verdes.


## Recuperación observada — 25/10/2026, cierre B3

Los resultados rojos anteriores permanecen intactos. El usuario ejecutó el mismo
AudioProbe en Terminal normal y Astra lo ejecutó después desde T3, sin recompilar.
Ambos reportes muestran prepared/playReturned/playing/passed true, ganancia local
cero y reloj ~0,293 s. Terminal: play 0,050067 s; T3: play 0,035971 s. Dispositivo 70,
96 kHz en ambos. Esto demuestra recuperación actual, sin determinar la operación
causal ni una diferencia Terminal/T3. No se repiten sondas ni se atribuye la causa
al producto, al host o a un componente concreto del entorno.

Originales y SHA256:
- `/tmp/deepwork-audio-terminal-1792924582/report.json`:
  `5c3e4e55181ea37a93ac56426cedec149b90da99b732c5b2003e2576b8e135ae`.
- `/tmp/deepwork-audio-t3-recheck-1792924730/report.json`:
  `a717156e40d07193d5031fa1e7404db84cdf1891ae683ba64999a9f6922a9242`.
- Binario original `t3-b9376907/build/b3-audio-diagnosis/AudioProbe`:
  `2c7380948e2408ec6ef5fdbcc2d49d4f83465f759913cb4917a6edcdf22db136`.

Copias byte a byte de reportes y WAV, con procedencia completa, conservadas en
`t3-38c5b9e1/build/b3-final-closure/recovered-audio-provenance.json`. La validación
actual de consumidores se ejecuta de nuevo con runner (swift-sound-adapter y
native-audio); el verde histórico B2 no sustituye esta prueba. El fallo temporal
previo sigue sin causa demostrada aunque los consumidores vuelvan a pasar.


Validación actual completada: run `t3-38c5b9e1/20261025-104104-339769-12a45cd5`,
retorno 0, 77,87 s, 32 SoundAdapter + 47 native-audio + 227 unit; tres flags true.
Prueba importación/rechazo, reproducción silenciada real, avance, pausa/resume,
seek, bucles y exclusión local/YouTube offline. El gate B3 posterior reutiliza
esta evidencia vigente y acredita `deliveryReady:true`; ver cierre B3-INTEGRATION.
Se supera el bloqueo operativo de entrega, sin resolver causalmente el fallo previo.
