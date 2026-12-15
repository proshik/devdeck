import XCTest
@testable import DevDeck

@MainActor
final class ProcessManagerMemoryTests: XCTestCase {

    private func app(_ id: String, _ name: String) -> AppRef { AppRef(bundleID: id, name: name) }

    func testCommandQuitsBeforeAndRelaunchesAfter() async {
        let runner = FakeCommandRunner()
        let apps = FakeAppController()
        apps.willQuit = ["com.chrome"]
        let c = Command(id: UUID(), name: "build", command: "x", appsToQuit: [app("com.chrome", "Chrome")])
        runner.eagerScripts[c.id] = [.started(pid: 1), .terminated(exitCode: 0)]
        let m = ProcessManager(runner: runner, appController: apps)

        m.run(c)
        await yieldUntil { !apps.relaunchCalls.isEmpty }

        XCTAssertEqual(apps.quitCalls, [["com.chrome"]])
        XCTAssertEqual(apps.relaunchCalls, [["com.chrome"]])
        XCTAssertEqual(m.states[c.id], .succeeded)
    }

    func testAppThatWontQuitIsNotRelaunched() async {
        let runner = FakeCommandRunner()
        let apps = FakeAppController()
        apps.willQuit = ["com.chrome"]   // Slack will NOT quit
        let c = Command(id: UUID(), name: "build", command: "x",
                        appsToQuit: [app("com.chrome", "Chrome"), app("com.slack", "Slack")])
        runner.eagerScripts[c.id] = [.started(pid: 1), .terminated(exitCode: 0)]
        let m = ProcessManager(runner: runner, appController: apps)

        m.run(c)
        await yieldUntil { !apps.relaunchCalls.isEmpty }

        XCTAssertEqual(apps.relaunchCalls, [["com.chrome"]], "an app that didn't quit is not relaunched")
    }

    func testEmptyAppsToQuitDoesNotTouchAppController() async {
        let runner = FakeCommandRunner()
        let apps = FakeAppController()
        let c = Command(id: UUID(), name: "plain", command: "x")
        runner.eagerScripts[c.id] = [.started(pid: 1), .terminated(exitCode: 0)]
        let m = ProcessManager(runner: runner, appController: apps)

        m.run(c)
        await yieldUntil { m.states[c.id] == .succeeded }

        XCTAssertTrue(apps.quitCalls.isEmpty)
        XCTAssertTrue(apps.relaunchCalls.isEmpty)
    }

    func testRelaunchHappensEvenOnFailure() async {
        let runner = FakeCommandRunner()
        let apps = FakeAppController()
        apps.willQuit = ["com.chrome"]
        let c = Command(id: UUID(), name: "build", command: "x", appsToQuit: [app("com.chrome", "Chrome")])
        runner.eagerScripts[c.id] = [.started(pid: 1), .terminated(exitCode: 2)]
        let m = ProcessManager(runner: runner, appController: apps)

        m.run(c)
        await yieldUntil { !apps.relaunchCalls.isEmpty }

        XCTAssertEqual(apps.relaunchCalls, [["com.chrome"]], "relaunch always happens — even on failure")
        XCTAssertEqual(m.states[c.id], .failed(code: 2))
    }

    func testStopDuringTheQuitWindowOfARerunDoesNotStartOver() async throws {
        // A stop landing in the app-quit window of a RE-RUN lands on the old run — the only
        // stoppable thing — and the old run's terminal event consumes the run-stop intent for
        // user-stop classification. The pending start must still be cancelled when the quit
        // returns: the user stopped the command, not merely its previous incarnation.
        let runner = FakeCommandRunner()
        let apps = FakeAppController()
        apps.willQuit = ["com.chrome"]
        let c = Command(id: UUID(), name: "build", command: "x", appsToQuit: [app("com.chrome", "Chrome")])
        let m = ProcessManager(runner: runner, appController: apps)

        apps.gateNextQuit()
        m.run(c)                                                   // run 1: quit gated
        await yieldUntil { apps.quitCalls.count == 1 }
        apps.releaseQuit()
        await yieldUntil { runner.controller(for: c.id) != nil }
        try XCTUnwrap(runner.controller(for: c.id)).started()
        await yieldUntil { m.states[c.id] == .running }

        apps.gateNextQuit()
        m.run(c)                                                   // run 2: its quit window opens (gated)
        await yieldUntil { apps.quitCalls.count == 2 }
        m.stop(c.id)                                               // lands on run 1 — the only live thing
        await yieldUntil { m.states[c.id] == .idle }               // run 1's terminal event consumed the flag
        apps.releaseQuit()

        try await Task.sleep(for: .milliseconds(100))              // give the resumed launch task its chance
        XCTAssertEqual(runner.startedCommandIDs.count, 1,
                       "the stop during the quit window cancelled the pending start")
        XCTAssertEqual(m.states[c.id], .idle)
        XCTAssertTrue(apps.relaunchCalls.isEmpty)
    }

    func testStopDuringTheQuitWindowOfAFreshStartCancelsIt() async throws {
        // The quit window of a FRESH start (no live run to address a stop to): the window is
        // registered like any deferred start, so stop() sees a target and the pending start is
        // cancelled — previously the window was invisible to stop() and the command started
        // anyway once the apps closed.
        let runner = FakeCommandRunner()
        let apps = FakeAppController()
        apps.willQuit = ["com.chrome"]
        let c = Command(id: UUID(), name: "build", command: "x", appsToQuit: [app("com.chrome", "Chrome")])
        let m = ProcessManager(runner: runner, appController: apps)

        apps.gateNextQuit()
        m.run(c)
        await yieldUntil { apps.quitCalls.count == 1 }
        XCTAssertEqual(m.states[c.id], .running, "the quit window shows a spinner — a stop has a target")
        m.stop(c.id)
        XCTAssertEqual(m.states[c.id], .idle)
        apps.releaseQuit()

        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(runner.startedCommandIDs.isEmpty,
                      "the stop during the quit window cancelled the start")
        XCTAssertEqual(m.states[c.id], .idle)
        XCTAssertTrue(apps.relaunchCalls.isEmpty)
    }

    func testReRunMemoryCommandRelaunchesOnlyFromCurrentRun() async {
        let runner = FakeCommandRunner()
        runner.autoTerminateOnStopCode = nil   // terminate manually
        let apps = FakeAppController()
        apps.willQuit = ["com.chrome"]
        let c = Command(id: UUID(), name: "build", command: "x", appsToQuit: [app("com.chrome", "Chrome")])
        let m = ProcessManager(runner: runner, appController: apps)

        m.run(c)                                                   // run 1: quit, start (hold)
        await yieldUntil { apps.quitCalls.count == 1 && runner.controller(for: c.id) != nil }
        try! XCTUnwrap(runner.controller(for: c.id)).started()
        await yieldUntil { m.states[c.id] == .running }

        m.run(c)                                                   // run 2 PREEMPTS run 1
        await yieldUntil { apps.quitCalls.count == 2 }
        let c2 = try! XCTUnwrap(runner.controller(for: c.id))
        c2.started()
        await yieldUntil { m.states[c.id] == .running }
        c2.terminate(0)
        await yieldUntil { !apps.relaunchCalls.isEmpty }
        await Task.yield(); await Task.yield()

        XCTAssertEqual(apps.relaunchCalls.count, 1, "only the current run triggers relaunch, stale relaunch is suppressed")
    }

    func testChainRelaunchesOnlyClosedSubsetOfUnion() async {
        let runner = FakeCommandRunner()
        let apps = FakeAppController()
        apps.willQuit = ["com.chrome"]   // Slack will NOT quit
        let c0 = Command(id: UUID(), name: "a", command: "x", appsToQuit: [app("com.chrome", "Chrome")])
        let c1 = Command(id: UUID(), name: "b", command: "y", appsToQuit: [app("com.slack", "Slack")])
        runner.eagerScripts[c0.id] = [.started(pid: 1), .terminated(exitCode: 0)]
        runner.eagerScripts[c1.id] = [.started(pid: 1), .terminated(exitCode: 0)]
        let chain = Chain(id: UUID(), name: "seq", commandIDs: [c0.id, c1.id], stopOnError: true)
        let m = ProcessManager(runner: runner, appController: apps)

        m.run(chain, commands: [c0.id: c0, c1.id: c1])
        await yieldUntil { m.chainStates[chain.id] == .succeeded && !apps.relaunchCalls.isEmpty }

        XCTAssertEqual(apps.relaunchCalls, [["com.chrome"]], "only apps that actually quit from the union are relaunched")
    }

    func testChainQuitsUnionOnceAndRelaunchesOnce() async {
        let runner = FakeCommandRunner()
        let apps = FakeAppController()
        apps.willQuit = ["com.chrome", "com.slack"]
        let c0 = Command(id: UUID(), name: "a", command: "x", appsToQuit: [app("com.chrome", "Chrome")])
        let c1 = Command(id: UUID(), name: "b", command: "y", appsToQuit: [app("com.slack", "Slack")])
        runner.eagerScripts[c0.id] = [.started(pid: 1), .terminated(exitCode: 0)]
        runner.eagerScripts[c1.id] = [.started(pid: 1), .terminated(exitCode: 0)]
        let chain = Chain(id: UUID(), name: "seq", commandIDs: [c0.id, c1.id], stopOnError: true)
        let m = ProcessManager(runner: runner, appController: apps)

        m.run(chain, commands: [c0.id: c0, c1.id: c1])
        await yieldUntil { m.chainStates[chain.id] == .succeeded && !apps.relaunchCalls.isEmpty }

        XCTAssertEqual(apps.quitCalls.count, 1, "the union is quit exactly ONCE")
        XCTAssertEqual(apps.quitCalls.first, ["com.chrome", "com.slack"])
        XCTAssertEqual(apps.relaunchCalls.count, 1, "relaunched exactly ONCE")
        XCTAssertEqual(apps.relaunchCalls.first, ["com.chrome", "com.slack"])
    }
}
