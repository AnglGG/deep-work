import AppKit
import TasksDomain
import TasksAdapter
import ActivityDomain
import ActivityAdapter
import AssistantDomain
import AssistantAdapter
import CaptureUI
import DeepWorkMCP

/// The organizer's real services and the processes that live with the app (Mac usage recorder, ⌥Space, the local
/// MCP server). Built only by `DesktopProduction`, which only the installed app entry calls.
@MainActor final class OrganizerProduction {
    let services: OrganizerServices
    private let recorder: MacUsageRecorder?
    private let tokens: MCPTokenStore
    private var hotKey: CaptureHotKey?
    private var panel: CapturePanel?
    private var server: MCPServer?

    /// `directory` is the app data dir; organizer files go in its `Organizer` folder (never in `state.json`).
    init(directory: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let folder = directory.appendingPathComponent("Organizer", isDirectory: true)
        tokens = MCPTokenStore(directory: folder)
        let credentials = TaskCredentials()
        var sources: [TaskSource] = [], origins: [OrganizerOrigin] = [], createIn: OrganizerDestination?
        let configuration = OrganizerConfiguration.load(home.appendingPathComponent(OrganizerConfiguration.path))
        var settings = OrganizerConfiguration()
        if case let .loaded(value) = configuration { settings = value }

        switch Result(catching: { try credentials.todoistToken() }) {
        case let .success(token?) where !token.isEmpty:
            sources.append(TodoistSource(token: token, createProjectID: settings.todoist.createProjectID, createSectionID: settings.todoist.createSectionID))
            origins.append(OrganizerOrigin(name: "Todoist", cursorKey: "todoist"))
            createIn = OrganizerDestination(origin: .todoist, label: "Todoist")
        case .success: origins.append(OrganizerOrigin(name: "Todoist", off: "sin token (pégalo en Ajustes)"))
        case .failure: origins.append(OrganizerOrigin(name: "Todoist", off: "no se pudo leer el llavero"))
        }
        switch configuration {
        case .missing: origins.append(OrganizerOrigin(name: "Notion", off: "sin configurar"))
        case let .invalid(reason): origins.append(OrganizerOrigin(name: "Notion", off: "organizer.json no válido (\(reason))"))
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
                case .failure: origins.append(OrganizerOrigin(name: name, off: "no se pudo leer el llavero"))
                }
            }
        }

        // Mac usage: a local log in the organizer folder, read on the main thread where the recorder writes it.
        let log = try? MacUsageLog(directory: folder.appendingPathComponent("Activity", isDirectory: true), now: Date())
        recorder = log.map { MacUsageRecorder(log: $0) }
        let reader = LockedIPhoneReader()
        let runner = ClaudeRunner()
        var services = OrganizerServices(directory: folder, sources: sources, origins: origins,
            macUsage: { [log = UncheckedLog(log)] start, end in log.intervals(start, end) },
            iPhoneUsage: { reader.read(since: $0) },
            assistant: OrganizerAssistant(unavailable: {
                if case let .unavailable(reason) = runner.availability() { return reason }
                return nil
            }, send: { flow, context, messages, onToken in
                try await runner.send(flow: flow, context: context, messages: messages, onToken: onToken)
            }))
        services.createIn = createIn
        services.notionWorkspaces = settings.notion.map(\.workspace)
        services.saveToken = { target, token in
            switch target {
            case .todoist: try credentials.setTodoistToken(token)
            case let .notion(workspace): try credentials.setNotionToken(token, workspace: workspace)
            }
        }
        self.services = services
    }

    /// At launch: usage recording, ⌥Space and the MCP server on 127.0.0.1:52731.
    func start(_ organizer: DesktopOrganizer, showWindow: @escaping () -> Void) {
        recorder?.start()
        organizer.showWindow = showWindow
        organizer.copyText = { text in
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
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
        do {
            let token = try tokens.loadOrCreate()
            let handlers = organizer.mcpHandlers
            let server = MCPServer(token: token, readDay: handlers.readDay, propose: handlers.propose)
            self.server = server
            Task { [weak organizer] in
                do {
                    let port = try await server.start()
                    organizer?.mcp = (MCPClientSetup.claudeCodeCommand(port: port, token: token), token)
                } catch {
                    organizer?.mcpProblem = "no se pudo abrir el puerto \(MCPServerConfiguration.defaultPort)"
                    organizer?.renderStatus()
                }
            }
        } catch {
            organizer.mcpProblem = "no se pudo crear el token"
            organizer.renderStatus()
        }
    }

    func stop() {
        recorder?.stop()
        hotKey?.unregister(); hotKey = nil
        server?.stop(); server = nil
        panel?.hide()
    }
}

/// The Mac usage log is not thread-safe and the recorder writes it on the main thread: reads hop there.
private struct UncheckedLog: @unchecked Sendable {
    let log: MacUsageLog?
    init(_ log: MacUsageLog?) { self.log = log }
    func intervals(_ start: Date, _ end: Date) -> [UsageInterval] {
        guard let log else { return [] }
        let read = { (try? log.intervals(from: start, to: end)) ?? [] }
        return Thread.isMainThread ? read() : DispatchQueue.main.sync(execute: read)
    }
}

/// One iPhone read at a time (the reader caches parsed files), with the status text of «Al día».
private final class LockedIPhoneReader: @unchecked Sendable {
    private let lock = NSLock()
    private let reader = IPhoneUsageReader()
    func read(since: Date) -> Result<[UsageInterval], OrganizerUnavailable> {
        lock.lock(); defer { lock.unlock() }
        return reader.read(since: since).mapError { error in
            switch error {
            case .noPermission: OrganizerUnavailable("no disponible (falta Acceso total al disco)")
            case .noDevice: OrganizerUnavailable("no disponible (sin Tiempo de uso compartido)")
            case .unrecognizedFormat: OrganizerUnavailable("no disponible (formato no reconocido)")
            }
        }
    }
}
