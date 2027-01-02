import Foundation

extension SyncPicture {
    /// How the picture looks with an order done, before the Mac answers. The Mac's own picture replaces this guess.
    public mutating func apply(_ order: SyncOrder) { order.ops.forEach { apply($0, at: order.at) } }

    mutating func apply(_ op: SyncOp, at now: Date) {
        switch op {
        case let .createTask(id, title, due, detail):
            guard !tasks.contains(where: { $0.id == id }) else { return }
            tasks.append(SyncTask(id: id, title: title, project: detail?.project ?? "", due: due, priority: detail?.priority ?? 4, link: detail?.link, repeats: detail?.repeats == nil ? nil : true))
        case let .completeTask(id, done):
            let known = tasks.first { $0.id == id }, entry = blocks.lazy.flatMap(\.tasks).first { $0.id == id }, past = doneToday.first { $0.id == id }
            if !done {
                doneToday.removeAll { $0.id == id }
                // Done before this photo, so not among the open ones.
                if known == nil, let title = past?.title ?? entry?.title { tasks.append(SyncTask(id: id, title: title, project: past?.project ?? "", due: past?.due, priority: past?.priority ?? 4)) }
            } else if past == nil, let title = known?.title ?? entry?.title {
                doneToday.append(SyncDone(id: id, title: title, project: known?.project ?? "", at: now, due: known?.due, priority: known?.priority ?? 4))
            }
            if let index = tasks.firstIndex(where: { $0.id == id }) { tasks[index].done = done }
            for block in blocks.indices { for index in blocks[block].tasks.indices where blocks[block].tasks[index].id == id {
                blocks[block].tasks[index].done = done
            } }
            plans { plan in for index in (plan.tasks ?? []).indices where plan.tasks![index].id == id { plan.tasks![index].done = done } }
        case let .setDue(id, _, to):
            if let index = tasks.firstIndex(where: { $0.id == id }) { tasks[index].due = to; if to != nil || tasks[index].bucket == "dated" { tasks[index].bucket = nil } }
        case let .setTitle(id, _, to):
            if let index = tasks.firstIndex(where: { $0.id == id }) { tasks[index].title = to }
            for block in blocks.indices { for index in blocks[block].tasks.indices where blocks[block].tasks[index].id == id { blocks[block].tasks[index].title = to } }
        case let .setPriority(id, _, _, to):
            if let index = tasks.firstIndex(where: { $0.id == id }) { tasks[index].priority = to }
        case let .placeTask(id, _, _, to):
            if let index = tasks.firstIndex(where: { $0.id == id }) { tasks[index].bucket = to }
        case let .editBlock(id, _, from, to):
            guard let index = blocks.firstIndex(where: { $0.id == id }) else { return }
            if from.title != to.title { blocks[index].title = to.title }
            blocks[index].tasks = to.merged(into: blocks[index].tasks, from: from)
        case let .claimTask(id, title, backlog, taken):
            if taken {
                guard !tasks.contains(where: { $0.id == id }) else { return }
                let known = free?.firstIndex { $0.id == id }.map { free!.remove(at: $0) }
                var task = known ?? SyncTask(id: id, title: title, origin: "notion"); task.backlog = nil; task.about = nil; task.page = nil; tasks.append(task)
            } else if let index = tasks.firstIndex(where: { $0.id == id }) {
                var task = tasks.remove(at: index); task.backlog = backlog ? true : nil; free = (free ?? []) + [task]
            }
        case let .deleteTask(id, _, _):
            tasks.removeAll { $0.id == id }
            for block in blocks.indices { blocks[block].tasks.removeAll { $0.id == id } }
            plans { $0.tasks?.removeAll { $0.id == id } }
        case let .createBlock(id, title, span, list):
            guard !blocks.contains(where: { $0.id == id }) else { return }
            let project = list.compactMap { entry in tasks.first { $0.id == entry.id }?.project }.first ?? ""
            blocks.append(SyncBlock(id: id, title: title, project: project, span: span, tasks: list))
            blocks.sort { ($0.span.start, $0.id) < ($1.span.start, $1.id) }
        case let .changeBlock(id, _, to):
            guard let index = blocks.firstIndex(where: { $0.id == id }) else { return }
            // The countdown follows the end of its block.
            if work?.block == id, let target = work?.target { work?.target = max(60, target + Int(to.end.timeIntervalSince(blocks[index].span.end))) }
            blocks[index].span = to
            blocks.sort { ($0.span.start, $0.id) < ($1.span.start, $1.id) }
        case let .removeBlock(id, _, _, _):
            blocks.removeAll { $0.id == id }
            if work?.block == id { work = nil }
        case let .startWork(id, at):
            if work?.block == id { if work?.since == nil { work?.since = syncSecond(at) }; return }
            guard let index = blocks.firstIndex(where: { $0.id == id }) else { return }
            // Gone on after ending, what was planned and not worked; else what is left of its hours.
            let block = blocks[index], left = block.worked > 0 ? Int(block.span.duration) - block.worked : Int(block.span.end.timeIntervalSince(max(at, block.span.start)))
            work = SyncWork(block: id, title: block.title, since: at, done: block.worked, target: block.worked + max(60, left))
            blocks[index].finished = false; blocks[index].workedUntil = nil
        case let .pauseWork(id, _, since, at):
            let total = worked(id, since, at)
            if work?.block == id { work?.done = total; work?.since = nil }
            if let index = blocks.firstIndex(where: { $0.id == id }) { blocks[index].worked = total }
        case let .finishWork(id, _, since, at):
            let total = worked(id, since, at)
            if work?.block == id { work = nil }
            guard let index = blocks.firstIndex(where: { $0.id == id }) else { return }
            blocks[index].worked = max(blocks[index].worked, total); blocks[index].finished = true; blocks[index].workedUntil = syncSecond(at)
        case let .logWork(id, _, span):
            guard let index = blocks.firstIndex(where: { $0.id == id }) else { return }
            blocks[index].worked = Int(span.duration); blocks[index].finished = true; blocks[index].workedUntil = span.end
        case let .unlogWork(id, _, _):
            guard let index = blocks.firstIndex(where: { $0.id == id }) else { return }
            blocks[index].worked = 0; blocks[index].finished = false; blocks[index].workedUntil = nil
        case let .addReminder(reminder):
            guard !reminders.contains(where: { $0.id == reminder.id }) else { return }
            reminders.append(reminder); reminders.sort { ($0.due.day, $0.id) < ($1.due.day, $1.id) }
        case let .removeReminder(reminder): reminders.removeAll { $0.id == reminder.id }
        case let .setPlan(from, to):
            guard let to else { reminders.removeAll { $0.id == from?.id }; further?.removeAll { $0.id == from?.id }; return }
            guard let from else {
                guard !(reminders + (further ?? [])).contains(where: { $0.id == to.id }) else { return }
                reminders.append(to); reminders.sort { ($0.due.day, $0.id) < ($1.due.day, $1.id) }; return
            }
            plans { if $0.id == to.id { $0 = to.merged(into: $0, from: from) } }
        case let .correctTime(id, from, start, end):
            guard let i = blocks.firstIndex(where: { $0.id == id }),
                  let j = blocks[i].stretches?.firstIndex(of: from) else { return }
            blocks[i].stretches?[j].start = start
            blocks[i].stretches?[j].end = end
            let delta = Int(((end ?? start).timeIntervalSince(from.end ?? start) - start.timeIntervalSince(from.start)).rounded())
            if blocks[i].measuredStart == from.start { blocks[i].measuredStart = start }
            if blocks[i].workedUntil == from.end { blocks[i].workedUntil = end }
            if let k = blocks[i].pauses?.firstIndex(where: { $0.end == from.start }) { blocks[i].pauses?[k].end = start }
            if let end, let k = blocks[i].pauses?.firstIndex(where: { $0.start == from.end }) { blocks[i].pauses?[k].start = end }
            if end != nil { blocks[i].worked = max(0, blocks[i].worked + delta) }
            if work?.block == id {
                if end == nil { work?.since = start }
                else { work?.done += delta }
            }
        case let .describePause(id, start, _, name, _):
            if let i = blocks.firstIndex(where: { $0.id == id }),
               let j = blocks[i].pauses?.firstIndex(where: { abs($0.start.timeIntervalSince(start)) < 1 }) {
                blocks[i].pauses?[j].name = name
            }
        case let .note(key, value): answers = (answers ?? [:]).merging([key: value]) { $1 }
        }
    }

    private mutating func plans(_ edit: (inout SyncReminder) -> Void) {
        for index in reminders.indices { edit(&reminders[index]) }
        for index in (further ?? []).indices { edit(&further![index]) }
    }

    /// Seconds worked in a block when the stretch that began at `since` ends at `at`. The Mac does not start a session it knows has already ended, so its
    /// picture may lack that stretch, or the whole session.
    private func worked(_ id: String, _ since: Date?, _ at: Date) -> Int {
        func stretch(_ since: Date?) -> Int { since.map { max(0, Int(at.timeIntervalSince($0))) } ?? 0 }
        if let work, work.block == id { return work.done + stretch(work.since ?? since) }
        guard let block = blocks.first(where: { $0.id == id }) else { return stretch(since) }
        // Ended elsewhere after this began: those may be the same hours.
        return block.finished && since.map { (block.workedUntil ?? .distantFuture) > $0 } ?? true ? max(block.worked, stretch(since)) : block.worked + stretch(since)
    }
}
