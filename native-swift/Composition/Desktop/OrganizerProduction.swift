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
    private var recorder: MacUsageRecorder?
    private var recording = false
    private var usage: OrganizerUsageLog?
    private let tokens: MCPTokenStore
    private var hotKey: CaptureHotKey?
    private var panel: CapturePanel?
    private var server: MCPServer?
    /// The assistant's private read-only server (T3 Code threads, Notion meetings) and what the CLI needs to reach it.
    private var lookupServer: MCPServer?
    private let lookupAccess = LockedToolAccess()
    private let lookups: AssistantLookups

    /// `directory` is the app data dir; organizer files go in its `Organizer` folder (never in `state.json`).
    /// Nothing here reads a file or the keychain: `organizer.json`, the tokens and the usage log load on
    /// background queues once the organizer starts.
    init(directory: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let folder = directory.appendingPathComponent("Organizer", isDirectory: true)
        tokens = MCPTokenStore(directory: folder)
        let credentials = TaskCredentials()
        let reader = LockedIPhoneReader()
        let access = lookupAccess
        let runner = ClaudeRunner(tools: { access.value })
        lookups = AssistantLookups.production(home: home) { [credentials = UncheckedCredentials(credentials)] workspace in
            try credentials.value.notionToken(workspace: workspace)
        }
        let usage = OrganizerUsageLog(directory: folder.appendingPathComponent("Activity", isDirectory: true))
        var services = OrganizerServices(directory: folder, sources: [],
            origins: [OrganizerOrigin(name: "Orígenes", off: "cargando configuración…")],
            macUsage: { usage.intervals($0, $1) },
            iPhoneUsage: { reader.read(since: $0) },
            assistant: OrganizerAssistant(unavailable: {
                if case let .unavailable(reason) = runner.availability() { return reason }
                return nil
            }, send: { flow, context, messages, onToken, onThinking in
                try await runner.send(flow: flow, context: context, messages: messages, onToken: onToken, onThinking: onThinking)
            }))
        let agents = T3AgentReader(T3WorkReader(database: home.appendingPathComponent(".t3/userdata/statev2.sqlite")))
        services.agents = { agents.read(from: $0, to: $1) }
        let environment = home.appendingPathComponent(".t3/userdata/environment-id")
        services.agentLink = { id in T3AgentReader.link(thread: id, environment: environment) }
        let file = home.appendingPathComponent(OrganizerConfiguration.path)
        services.configure = { [credentials = UncheckedCredentials(credentials)] in Self.configuration(file, credentials.value) }
        services.opensDayReview = true
        services.saveToken = { target, token in
            switch target {
            case .todoist: try credentials.setTodoistToken(token)
            case let .notion(workspace): try credentials.setNotionToken(token, workspace: workspace)
            }
        }
        services.planFolder = home.appendingPathComponent("Developer/t3-workspaces/organizador/omb", isDirectory: true)
        self.services = services
        self.usage = usage
        usage.onOpen { [weak self] log in
            guard let self, let usage = self.usage else { return }
            let recorder = MacUsageRecorder(log: log, queue: usage.queue)
            self.recorder = recorder
            if self.recording { recorder.start() }
        }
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
            // Only a file that was read says which workspaces left; a missing or invalid one keeps the cache.
            sources.append(RetiredNotionSource(active: settings.notion.map(\.workspace)))
        }
        var workspaces = settings.notion.map(\.workspace)
        if let meetings = settings.assistant.meetings, !workspaces.contains(meetings.workspace) { workspaces.append(meetings.workspace) }
        var configured = OrganizerConfigured(sources: sources, origins: origins, createIn: createIn, notionWorkspaces: workspaces)
        configured.reference = AssistantReferenceLoader(settings.assistant, credentials: credentials, t3: T3WorkReader()).load
        configured.catalog = settings.catalog; configured.projectsFile = file
        // Logos are read here, off the main thread; the column draws them from the cache.
        _ = ProjectLogos.projects(settings.projects)
        return configured
    }

    /// At launch: usage recording, ⌥Space and the MCP server on 127.0.0.1:52731.
    func start(_ organizer: DesktopOrganizer, showWindow: @escaping () -> Void) {
        recording = true; recorder?.start()
        organizer.showWindow = showWindow
        // «Unirse con Google Meet», «Abrir ↗»: Ángel's click, opened in his default browser.
        organizer.openURL = { url in
            // «Abrir en T3» opens T3's own thread link; nothing else but web pages.
            guard ["https", "http", "t3code"].contains(url.scheme?.lowercased() ?? "") else { return }
            NSWorkspace.shared.open(url)
        }
        organizer.copyText = { text in
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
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
        startLookups()
    }

    /// The assistant's lookups on a system-picked loopback port with a token kept only in memory. Until it is up (or
    /// if it cannot start) the assistant runs fully isolated, as before.
    private func startLookups() {
        guard let token = try? MCPTokenStore.ephemeral() else { return }
        let lookups = self.lookups, access = lookupAccess
        let server = MCPServer(configuration: MCPServerConfiguration(port: 0), token: token) { await lookups.answer($0) }
        lookupServer = server
        Task {
            guard let port = try? await server.start() else { return }
            access.set(AssistantToolAccess(url: MCPClientSetup.url(port: port), token: token, tools: MCPLookup.tools))
        }
    }

    func stop() {
        recording = false; recorder?.stop()
        hotKey?.unregister(); hotKey = nil
        server?.stop(); server = nil
        lookupAccess.set(nil); lookupServer?.stop(); lookupServer = nil
        panel?.hide()
    }
}

/// The keychain wrapper captured by the configuration closure; it is only used on the configuration queue.
private struct UncheckedCredentials: @unchecked Sendable {
    let value: TaskCredentials
    init(_ value: TaskCredentials) { self.value = value }
}

/// The assistant's way to its lookup server, set once that server is listening and cleared when it stops.
private final class LockedToolAccess: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: AssistantToolAccess?
    var value: AssistantToolAccess? { lock.lock(); defer { lock.unlock() }; return stored }
    func set(_ access: AssistantToolAccess?) { lock.lock(); stored = access; lock.unlock() }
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
