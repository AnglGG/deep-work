#!/bin/zsh
# La app nueva (el commit de esta carpeta) encima de una anterior, con sus datos, su permiso y sus avisos ya puestos, abierta en frío.
# Uso: zsh scripts/turno.sh zsh ios/upgrade.sh <commit de la anterior> [<identificador del simulador>]
# No crea ni borra simuladores. iOS da el permiso por identificador de app y lo recuerda aunque se borre: las dos llevan uno recién inventado, en copias
# que se compilan aquí, y al acabar se desinstalan. El guion solo gasta simulador para probar si las copias ya están compiladas (build/upgrade.listo).
set -e
cd "${0:A:h}/.."
name=${TURNO_SIMULADOR:-Turno 17e}  # El que da el turno.
device=${2:-$(xcrun simctl list devices available | sed -nE "s/^ *$name \\(([0-9A-F-]{36})\\).*/\\1/p" | head -1)}
[[ -n $device ]] || { echo "Mal: no hay un simulador «$name»"; exit 1 }
old=$PWD/build/anterior new=$PWD/build/nueva ready=build/upgrade.listo this="$1 $(git rev-parse HEAD)" id=
clean() {
  [[ -n $id ]] && for app in $id $id.uitests.xctrunner; do xcrun simctl uninstall $device $app 2>/dev/null || true; done
  rm -f $ready; for copy in $old $new; do git worktree remove --force $copy 2>/dev/null || true; done
}
trap clean EXIT; trap 'exit 143' TERM INT HUP
if [[ "$(tail -1 $ready 2>/dev/null)" == $this ]]; then id=$(head -1 $ready); else
  id=local.angel.deepwork.ios.p$(date +%d%H%M%S)
  for copy commit in $old $1 $new HEAD; do
    git worktree remove --force $copy 2>/dev/null || true; git worktree add -q --detach $copy $commit
    sed -i '' "s/local\.angel\.deepwork\.ios/$id/g" $copy/ios/DeepWork.xcodeproj/project.pbxproj $copy/ios/UITests/FlowTests.swift
  done
cat > $old/ios/UITests/OlderApp.swift <<'T'
import XCTest

final class OlderApp: XCTestCase {
    func testLeavesItsThings() {
        let app = XCUIApplication(); app.launchArguments = ["-datos", "vacio"]; app.launch()
        func write(_ text: String) {
            app.tabBars.buttons["Apuntar"].firstMatch.tap(); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))
            app.descendants(matching: .any)["campo"].firstMatch.typeText(text); app.descendants(matching: .any)["guardar"].firstMatch.tap()
        }
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 60)); write("Dentista mañana a las 19"); write("Pagar la luz mañana")
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.matching(NSPredicate(format: "label IN {'Permitir', 'Allow'}")).firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 60), "iOS no preguntó por los avisos"); allow.tap(); sleep(3); XCTAssertEqual(app.state, .runningForeground); app.terminate()
    }
    func testSchedulesThem() { let app = XCUIApplication(); app.launch(); XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 60)); sleep(4); app.terminate() }
}
T
  for copy in $old $new; do DESTINO='generic/platform=iOS Simulator' zsh $copy/ios/build.sh -quiet build-for-testing; done
  print -l $id $this > $ready
fi
export DESTINO="platform=iOS Simulator,id=$device"
rm -rf build/older{1,2}.xcresult build/upgrade.xcresult
xcrun simctl bootstatus $device -b > /dev/null
for try in 1 2; do
  zsh $old/ios/build.sh -quiet -resultBundlePath $PWD/build/older$try.xcresult -only-testing:DeepWorkUITests/OlderApp/testLeavesItsThings test-without-building && break
  why=$(xcrun xcresulttool get test-results summary --path build/older$try.xcresult | python3 -c 'import json, sys; print(*(one["failureText"] for one in json.load(sys.stdin)["testFailures"]), sep=" · ")')
  echo "La anterior no dejó sus cosas ($try de 2): $why"
  [[ $try == 1 && $why == *"iOS no preguntó"* ]] || exit 1
done
# iOS 27.2 en el simulador puede rechazar todos los avisos («Source is not authorized») con el permiso recién dado, hasta que se reinicia su servicio o, si no
# basta, el simulador entero. La anterior los vuelve a pedir y la nueva se abre encima.
for try in servicio simulador; do
  if [[ $try == servicio ]]; then xcrun simctl spawn $device launchctl kickstart -k system/com.apple.usernotificationsd 2>/dev/null || true
  else echo "Con el servicio no basta: se reinicia el simulador"; xcrun simctl shutdown $device 2>/dev/null || true; xcrun simctl bootstatus $device -b > /dev/null; fi
  zsh $old/ios/build.sh -quiet -only-testing:DeepWorkUITests/OlderApp/testSchedulesThem test-without-building
  rm -rf build/upgrade.xcresult
  TEST_RUNNER_OVER_THE_OLDER_APP=1 zsh $new/ios/build.sh -quiet -resultBundlePath $PWD/build/upgrade.xcresult -only-testing:DeepWorkUITests/FlowTests/testOpensOverTheOlderApp test-without-building && break
  xcrun xcresulttool get test-results summary --path build/upgrade.xcresult 2>/dev/null | grep -q 'not authorized' || break
done
# Manda el recuento: omitida, o sin llegar a correr, también es un fallo.
[[ -d build/upgrade.xcresult ]] || { echo "Mal: la nueva no llegó a abrirse encima de $1"; exit 1 }
xcrun xcresulttool get test-results summary --path build/upgrade.xcresult | python3 -c '
import json, sys
found = json.load(sys.stdin); passed, skipped, failed = (found[key] for key in ("passedTests", "skippedTests", "failedTests"))
for one in found.get("testFailures", []): print(one["failureText"])
print(f"testOpensOverTheOlderApp encima de {sys.argv[1]}: {passed} pasados, {skipped} omitidos, {failed} rojos")
sys.exit((passed, skipped, failed) != (1, 0, 0))' $1
