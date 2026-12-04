import Foundation
import ApplicationServices

/// A queued request loses authorization when settings change, even if AX is slow.
final class RequestEpoch {
    private let lock = NSLock()
    private var generation = UUID()

    func invalidate() { lock.lock(); generation = UUID(); lock.unlock() }

    func permit() -> () -> Bool {
        lock.lock(); let expected = generation; lock.unlock()
        return { [self] in
            lock.lock(); defer { lock.unlock() }
            return generation == expected
        }
    }
}

/// AX timeouts are per object, not inherited by its returned children.
/// Scope every read, including child controls, to the remaining operation budget.
final class AXCallContext {
    private static let key = "AIPromptBridge.AXCallContext"
    static var current: AXCallContext? { Thread.current.threadDictionary[key] as? AXCallContext }
    let deadline: Double
    let permitted: () -> Bool
    private(set) var interrupted = false

    init(deadline: Double, permitted: @escaping () -> Bool = { true }) {
        self.deadline = deadline; self.permitted = permitted
    }

    func run<T>(_ body: () throws -> T) rethrows -> T {
        let previous = Thread.current.threadDictionary[Self.key]
        Thread.current.threadDictionary[Self.key] = self
        defer { Thread.current.threadDictionary[Self.key] = previous }
        return try body()
    }

    static func prepare(_ element: AXUIElement, timeout: Double = 0.15) -> Bool {
        let context = current
        let remaining = (context?.deadline ?? Date().timeIntervalSince1970 + 0.15) - Date().timeIntervalSince1970
        guard remaining > 0, context?.permitted() != false, context?.interrupted != true else {
            context?.interrupted = true
            return false
        }
        AXUIElementSetMessagingTimeout(element, Float(min(timeout, remaining)))
        return true
    }

    static func record(_ error: AXError) {
        if error == .cannotComplete || error == .invalidUIElement || error == .apiDisabled {
            current?.interrupted = true
        }
    }
}

/// Each lane owns its AX references. Automatic approvals never queue behind a
/// user-requested whole-desktop scan, and neither lane runs AX on the UI thread.
final class AccessibilityExecutor {
    private let queue: DispatchQueue
    private let controller: AccessibilityController

    init(label: String) {
        let queue = DispatchQueue(label: label, qos: .userInitiated)
        self.queue = queue
        controller = AccessibilityController(callbackQueue: queue)
    }

    func invalidateTickets() { queue.async { self.controller.invalidateTickets() } }

    func apps(reply: @escaping (JSON) -> Void) {
        queue.async { let result = self.controller.apps(); DispatchQueue.main.async { reply(result) } }
    }

    func scan(_ request: JSON, reply: @escaping (JSON) -> Void) {
        queue.async { let result = self.controller.scan(request); DispatchQueue.main.async { reply(result) } }
    }

    func scanForAutoAllow(appNames: [String], reply: @escaping (JSON) -> Void) {
        queue.async {
            let result = self.controller.scanForAutoAllow(appNames: appNames)
            DispatchQueue.main.async { reply(result) }
        }
    }

    func press(_ request: JSON, permitted: @escaping () -> Bool, reply: @escaping (JSON) -> Void) {
        queue.async {
            let context = AXCallContext(deadline: request["deadline"] as? Double ?? 0, permitted: permitted)
            context.run {
                guard permitted() else { DispatchQueue.main.async { reply(failure("expired", "Authorization changed before delivery.")) }; return }
                self.controller.act(request) { result in DispatchQueue.main.async { reply(result) } }
            }
        }
    }

    func prepareInput(_ request: JSON, permitted: @escaping () -> Bool,
                      reply: @escaping (Result<PreparedPasswordInput, Error>) -> Void) {
        queue.async {
            do {
                let context = AXCallContext(deadline: request["deadline"] as? Double ?? 0, permitted: permitted)
                let input = try context.run { try self.controller.preparePasswordInput(request) }
                // PasswordRequests owns the approval UI on main. Its validations
                // and setter still serialize access to this lane's dialog tickets.
                let wrapped = PreparedPasswordInput(target: input.target, secure: input.secure, expires: input.expires,
                    validate: { self.queue.sync {
                        guard permitted() else { return failure("expired", "Authorization changed before input.") }
                        return AXCallContext(deadline: min(input.expires.timeIntervalSince1970, Date().timeIntervalSince1970 + 3), permitted: permitted).run { input.validate() }
                    } }, apply: { secret in self.queue.sync {
                        guard permitted() else { return failure("expired", "Authorization changed before input.") }
                        return AXCallContext(deadline: min(input.expires.timeIntervalSince1970, Date().timeIntervalSince1970 + 3), permitted: permitted).run { input.apply(secret) }
                    } })
                DispatchQueue.main.async { reply(.success(wrapped)) }
            } catch { DispatchQueue.main.async { reply(.failure(error)) } }
        }
    }
}
