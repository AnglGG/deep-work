extension DesktopApplication {
    func resumeForeground() {
        runtime.calendar.handleChange(.foreground)
        do { try runtime.replay() }
        catch { runtime.onError(error) }
    }
}
