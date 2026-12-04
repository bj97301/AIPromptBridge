import Foundation
import ApplicationServices

@main
struct AXExecutionTests {
    static func main() {
        func check(_ value: Bool, _ message: String) { if !value { fatalError(message) } }
        let epoch = RequestEpoch()
        let old = epoch.permit()
        check(old(), "Fresh authorization is valid")
        epoch.invalidate()
        check(!old() && epoch.permit()(), "Revocation cancels queued work, but permits later requests")
        let element = AXUIElementCreateApplication(getpid())
        let expired = AXCallContext(deadline: Date().timeIntervalSince1970 - 1)
        expired.run { check(!AXCallContext.prepare(element) && expired.interrupted, "Expired reads stop before AX messaging") }
        let cancelled = AXCallContext(deadline: Date().timeIntervalSince1970 + 10, permitted: old)
        cancelled.run { check(!AXCallContext.prepare(element), "Cancelled requests cannot deliver a late action") }
        let outer = AXCallContext(deadline: Date().timeIntervalSince1970 + 10)
        outer.run {
            check(AXCallContext.current === outer, "Budgets are scoped to their lane")
            let inner = AXCallContext(deadline: Date().timeIntervalSince1970 + 1)
            inner.run { AXCallContext.record(.cannotComplete) }
            check(inner.interrupted && !outer.interrupted && AXCallContext.current === outer,
                  "Partial reads are recorded and nested scopes restore their parent")
        }
        check(AXCallContext.current == nil, "No context leaks into the next operation")
        print("PASS: queued authorization revocation, expired reads, partial-read tracking, and scoped AX deadlines")
    }
}
