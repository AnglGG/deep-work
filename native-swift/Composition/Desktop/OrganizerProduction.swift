import AppKit
import TasksDomain
import TasksAdapter
import CaptureUI
import CaptureAdapter
import CaptureDomain
import PowerAdapter

/// The organizer's real services and the process that lives with the app (⌥Space). Built only by
/// `DesktopProduction`, which only the installed app entry calls.
@MainActor final class OrganizerProduction {
    let services: OrganizerServices
    private var hotKey: CaptureHotKey?
    /// ⌃⌥B anywhere: the notch's block controls take the keyboard (Pausar first; Tab, Space, Esc).
    private var notchKey: CaptureHotKey?
    private var panel: CapturePanel?

    /// `directory` is the app data dir; organizer files go in its `Organizer` folder (never in `state.json`).
    /// Nothing here waits for a file or the keychain: the organizer reads what is on disk before its window shows, and the
    /// tokens on a background queue after.
    init(directory: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let folder = directory.appendingPathComponent("Organizer", isDirectory: true)
        let credentials = TaskCredentials()
        var services = OrganizerServices(directory: folder, sources: [], origins: nil)
        let file = home.appendingPathComponent(OrganizerConfiguration.path)
        services.configure = { [credentials = UncheckedCredentials(credentials)] in Self.configuration(file, credentials.value) }
        // The logos' pictures are the slow part: another thread has them by the time the window asks.
        DispatchQueue.global(qos: .userInitiated).async {
            if case let .loaded(saved) = OrganizerConfiguration.load(file) { _ = ProjectLogos.projects(saved.projects) }
        }
        services.savedProjects = {
            guard case let .loaded(saved) = OrganizerConfiguration.load(file) else { return (ProjectCatalog(), file) }
            return (saved.catalog, file)
        }
        services.saveToken = { target, token in
            switch target {
            case .todoist: try credentials.setTodoistToken(token)
            case let .notion(workspace): try credentials.setNotionToken(token, workspace: workspace)
            }
        }
        // Ajustes › «Conectar Notion»: reads a database schema (and adds «Deep Work id») only on Ángel's press.
        services.notionTransport = URLSessionTaskTransport()
        services.planFolder = home.appendingPathComponent("Developer/t3-workspaces/organizador/omb", isDirectory: true)
        services.remindersStatus = {
            if RemindersSource.authorized { return nil }
            return RemindersSource.undetermined ? "Deep Work aún no tiene acceso: macOS lo preguntará al abrirla."
                : "Sin acceso: actívalo en Ajustes del Sistema › Privacidad y seguridad › Recordatorios."
        }
        services.frontPage = { FrontPage.reader() }
        services.frontPermits = SystemFrontPermits()
        // Put there by `integrations/entender/encender.py`; without it, the field understands what it can by itself.
        if let data = try? Data(contentsOf: home.appendingPathComponent(".config/deep-work/entender.json")), let reader = try? JSONDecoder().decode(CaptureReader.self, from: data) {
            services.reader = reader
            services.ask = { body in
                guard let request = reader.request(body), let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
                return data
            }
        }
        let ear = CaptureEar()
        services.listen = CaptureListening(start: { heard in
            do { try await ear.listen(heard); return nil }
            catch CaptureEar.Trouble.notAllowed { return "Deja usar el micrófono en Ajustes del Sistema › Privacidad y seguridad" }
            catch { return "No he podido escuchar. Prueba otra vez" }
        }, stop: { ear.stop() })
        self.services = services
    }

    /// `organizer.json` and the keychain, read on the organizer's configuration queue.
    nonisolated static func configuration(_ file: URL, _ credentials: TaskCredentials) -> OrganizerConfigured {
        var sources: [TaskSource] = [], origins: [OrganizerOrigin] = [], createIn: OrganizerDestination?
        let configuration = OrganizerConfiguration.load(file)
        var settings = OrganizerConfiguration()
        if case let .loaded(value) = configuration { settings = value }

        switch Result(catching: { try credentials.todoistToken() }) {
        case let .success(token?) where !token.isEmpty:
            sources.append(TodoistSource(token: token, createProjectID: settings.todoist.createProjectID, createSectionID: settings.todoist.createSectionID))
            origins.append(OrganizerOrigin(name: "Todoist", cursorKey: "todoist"))
            createIn = OrganizerDestination(origin: .todoist, label: "Todoist")
        case .success: origins.append(OrganizerOrigin(name: "Todoist", off: "sin token (pégalo en Ajustes)"))
        case .failure: origins.append(OrganizerOrigin(name: "Todoist", locked: "no se pudo leer el llavero"))
        }
        switch configuration {
        case .missing: origins.append(OrganizerOrigin(name: "Notion", off: "sin configurar"))
        case let .invalid(reason): origins.append(OrganizerOrigin(name: "Notion", locked: "organizer.json no válido (\(reason))"))
        case .loaded:
            if settings.notion.isEmpty { origins.append(OrganizerOrigin(name: "Notion", off: "sin configurar")) }
            for workspace in settings.notion {
                let name = "Notion · \(workspace.workspace)"
                switch Result(catching: { try credentials.notionToken(workspace: workspace.workspace) }) {
                case let .success(token?) where !token.isEmpty:
                    let source = NotionSource(workspace: workspace.workspace, token: token, databases: workspace.databases)
                    sources.append(source)
                    origins.append(OrganizerOrigin(name: name, cursorKey: source.cursorKey))
                    if createIn == nil, let first = workspace.databases.first {
                        createIn = OrganizerDestination(origin: .notion(workspace: workspace.workspace, database: first.databaseID), label: name)
                    }
                case .success: origins.append(OrganizerOrigin(name: name, off: "sin token (pégalo en Ajustes)"))
                case .failure: origins.append(OrganizerOrigin(name: name, locked: "no se pudo leer el llavero"))
                }
            }
            // Only a file that was read says which workspaces left; a missing or invalid one keeps the cache.
            sources.append(RetiredNotionSource(active: settings.notion.map(\.workspace)))
        }
        // Apple Reminders: the «Deep Work» list (Siri, the Watch, the iPhone's share sheet). Without access its line says why.
        let reminders = RemindersSource()
        sources.append(reminders)
        origins.append(OrganizerOrigin(name: "Recordatorios", cursorKey: reminders.cursorKey))
        // Where new tasks can go: Todoist, each Notion workspace's first database, and the Reminders list when it may be
        // used. With neither Todoist nor Notion, ⌥Space and «+ Añadir tarea» write to Reminders.
        var destinations: [OrganizerDestination] = []
        if sources.contains(where: { $0.handles(.todoist) }) { destinations.append(OrganizerDestination(origin: .todoist, label: "Todoist")) }
        for workspace in settings.notion {
            guard let first = workspace.databases.first, sources.contains(where: { $0.handles(.notion(workspace: workspace.workspace, database: first.databaseID)) }) else { continue }
            destinations.append(OrganizerDestination(origin: .notion(workspace: workspace.workspace, database: first.databaseID), label: "Notion · \(workspace.workspace)"))
        }
        // Only with access granted (the first answer at launch adds it: `remindersAnswered`).
        if RemindersSource.authorized { destinations.append(DesktopOrganizer.remindersDestination) }
        if createIn == nil { createIn = destinations.first }
        var configured = OrganizerConfigured(sources: sources, origins: origins, createIn: createIn, notionWorkspaces: settings.notion.map(\.workspace))
        configured.destinations = destinations
        configured.catalog = settings.catalog; configured.projectsFile = file
        // Logos are read here, off the main thread; the column draws them from the cache.
        _ = ProjectLogos.projects(settings.projects)
        return configured
    }

    /// At launch: ⌥Space, the lid-lock recovery and the one question for Reminders (the system's dialog) the first time.
    func start(_ organizer: DesktopOrganizer, showWindow: @escaping () -> Void) {
        if RemindersSource.undetermined {
            let source = organizer.services.sources.compactMap { $0 as? RemindersSource }.first ?? RemindersSource()
            source.requestAccess { [weak organizer] granted in
                Task { @MainActor in
                    organizer?.remindersAnswered(granted)
                    if granted { await organizer?.refresh() }
                }
            }
        }
        // SleepDisabled left at 1 by a crash or a reboot with the lid lock held returns to 0 when nobody holds it.
        // A clean start only reads the flag: no connection, no process.
        DispatchQueue.global(qos: .utility).async { KeepAwakeController.recoverAtLaunch() }
        organizer.showWindow = showWindow; organizer.screen.planner.onUnseen = showWindow
        // «Unirse con Google Meet», «Abrir ↗»: Ángel's click, opened in his default browser.
        organizer.openURL = { url in
            // The web, and Reminders' own links («Abrir en Recordatorios»).
            // A file is shown in the Finder, never run: a task's notes may come from somebody else.
            if url.isFileURL { NSWorkspace.shared.activateFileViewerSelecting([url]); return }
            guard ["https", "http", "message", "x-apple-reminderkit"].contains(url.scheme?.lowercased() ?? "") else { return }
            NSWorkspace.shared.open(url)
        }
        organizer.projectImageChooser = { done in
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.image]; panel.canChooseDirectories = false; panel.message = "Elige el logo del proyecto"
            panel.begin { done($0 == .OK ? panel.url?.path : nil) }
        }
        organizer.presentCapture = { [weak self] content in
            guard let self else { return }
            let panel = self.panel ?? CapturePanel(content: content)
            self.panel = panel
            panel.present(on: NSScreen.main)
        }
        let hotKey = CaptureHotKey { [weak organizer] in organizer?.openCapture() }
        if hotKey.register() != noErr { organizer.shell?.notify("⌥Espacio está ocupado por otra app; usa ⌘K dentro de Deep Work.") }
        self.hotKey = hotKey
        // Carbon codes, without importing Carbon here: kVK_ANSI_B = 0x0B, controlKey = 0x1000, optionKey = 0x0800.
        let notchKey = CaptureHotKey(keyCode: 0x0B, modifiers: 0x1000 | 0x0800) { [weak organizer] in
            _ = organizer?.shell?.focusNotch()
        }
        notchKey.register()
        self.notchKey = notchKey
    }

    func stop() {
        hotKey?.unregister(); hotKey = nil
        notchKey?.unregister(); notchKey = nil
        panel?.hide()
    }
}

/// The keychain wrapper captured by the configuration closure; it is only used on the configuration queue.
private struct UncheckedCredentials: @unchecked Sendable {
    let value: TaskCredentials
    init(_ value: TaskCredentials) { self.value = value }
}
