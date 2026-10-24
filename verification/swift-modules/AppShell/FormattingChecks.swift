import AppKit
@testable import AppShell

func formattingChecks(_ checks: Checks) throws {
    try checks.expect("Native status timer preserves long total minutes and leading zero", ShellFormatting.clock(7500000) == "125:00" && ShellFormatting.clock(300000) == "05:00")
    try checks.expect("Stopwatch uses elapsed floor and hour notation", ShellFormatting.clock(999, stopwatch: true) == "0:00" && ShellFormatting.clock(3600000, stopwatch: true) == "1:00:00")
    try checks.expect("Mini clock preserves total minutes", ShellFormatting.miniClock(3600000) == "60:00")
    try checks.expect("Worked duration retains legacy h/min labels", ShellFormatting.worked(3600000) == "1 h" && ShellFormatting.worked(3900000) == "1 h 05")
}
