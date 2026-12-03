import Foundation

// Standalone checks for BobidoroEngine. Not part of the app target.
//   swiftc -parse-as-library -o /tmp/bobidoro-engine-tests \
//     Bobi/Sources/App/BobidoroEngine.swift Bobi/Tests/BobidoroEngineTests.swift \
//     && /tmp/bobidoro-engine-tests

@main
struct BobidoroEngineTests {
    static func main() {
        var failed = 0
        func check(_ label: String, _ ok: Bool, _ detail: String = "") {
            if ok {
                print("  ✓ \(label)")
            } else {
                failed += 1
                print("  ✗ \(label) \(detail)")
            }
        }

        let work = 25.0 * 60
        let rest = 5.0 * 60
        let config = BobidoroConfig(work: work, rest: rest)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // Defaults and clamps. Work and rest are each every minute from 1 through 60.
        check("defaults", BobidoroSettings.defaultWork == 25 && BobidoroSettings.defaultRest == 5)
        check("clamp work", BobidoroSettings.clampWork(0) == 1 && BobidoroSettings.clampWork(999) == 60)
        check("work is 1 through 60", (1...60).allSatisfy { BobidoroSettings.clampWork($0) == $0 }
              && BobidoroSettings.clampWork(61) == 60 && BobidoroSettings.clampWork(180) == 60)
        check("clamp rest", BobidoroSettings.clampRest(0) == 1 && BobidoroSettings.clampRest(90) == 60)
        check("rest is 1 through 60", (1...60).allSatisfy { BobidoroSettings.clampRest($0) == $0 }
              && BobidoroSettings.clampRest(61) == 60)
        check("clock", BobidoroEngine.clock(1500) == "25:00" && BobidoroEngine.clock(90) == "01:30"
              && BobidoroEngine.clock(0) == "00:00" && BobidoroEngine.clock(6000) == "100:00")

        // A phase runs until its deadline, then the next phase is announced once.
        var (snap, events) = BobidoroEngine.start(config: config, now: t0)
        check("start is work", snap.phase == .work && snap.deadline == t0.addingTimeInterval(work))
        check("start event", events == [.workStarts])
        (snap, events) = BobidoroEngine.tick(snap, config: config, now: t0.addingTimeInterval(work - 1))
        check("work runs until its deadline", events.isEmpty && snap.phase == .work
              && BobidoroEngine.remaining(snap, now: t0.addingTimeInterval(work - 1)) == 1)
        (snap, events) = BobidoroEngine.tick(snap, config: config, now: t0.addingTimeInterval(work))
        check("rest starts once", events == [.restStarts] && snap.phase == .rest
              && snap.deadline == t0.addingTimeInterval(work + rest))
        (snap, events) = BobidoroEngine.tick(snap, config: config, now: t0.addingTimeInterval(work + rest - 1))
        check("rest runs until its deadline", events.isEmpty && snap.phase == .rest
              && BobidoroEngine.remaining(snap, now: t0.addingTimeInterval(work + rest - 1)) == 1)
        (snap, events) = BobidoroEngine.tick(snap, config: config, now: t0.addingTimeInterval(work + rest))
        check("work starts once", events == [.workStarts] && snap.phase == .work)
        check("second work deadline", snap.deadline == t0.addingTimeInterval(work + rest + work))

        // A full hour, one tick a second: work, rest, work. Nothing in between.
        (snap, events) = BobidoroEngine.start(config: config, now: t0)
        for sec in 1...1800 {
            let (next, fired) = BobidoroEngine.tick(snap, config: config, now: t0.addingTimeInterval(TimeInterval(sec)))
            snap = next
            events.append(contentsOf: fired)
        }
        check("hour of events", events == [.workStarts, .restStarts, .workStarts], "\(events)")
        check("back on work", snap.phase == .work)
        check("hour lands on the second work", snap.deadline == t0.addingTimeInterval(work + rest + work),
              "\(snap.deadline?.timeIntervalSince(t0) ?? -1)")

        // Stop, then start, is a full work phase again.
        snap = BobidoroEngine.stop()
        check("stopped", snap.phase == .idle && snap.deadline == nil)
        let again = t0.addingTimeInterval(9999)
        (snap, events) = BobidoroEngine.start(config: config, now: again)
        check("restart from full work", snap.deadline == again.addingTimeInterval(work) && events == [.workStarts])

        // Pause freezes the remaining time. The clock does not move, and resume does not announce again.
        (snap, _) = BobidoroEngine.start(config: config, now: t0)
        (snap, events) = BobidoroEngine.tick(snap, config: config, now: t0.addingTimeInterval(24 * 60))
        check("quiet before the deadline", events.isEmpty && snap.phase == .work)
        let left = BobidoroEngine.remaining(snap, now: t0.addingTimeInterval(24 * 60))
        snap = BobidoroEngine.pause(snap, now: t0.addingTimeInterval(24 * 60))
        check("paused holds a minute", snap.paused && snap.pausedRemaining == 60 && left == 60)
        let (quiet, none) = BobidoroEngine.tick(snap, config: config, now: t0.addingTimeInterval(30 * 60))
        check("paused does not advance", quiet == snap && none.isEmpty)
        let later = t0.addingTimeInterval(40 * 60)
        snap = BobidoroEngine.resume(snap, now: later)
        check("resume keeps the minute", snap.deadline == later.addingTimeInterval(60) && snap.phase == .work)
        (snap, events) = BobidoroEngine.tick(snap, config: config, now: later.addingTimeInterval(10))
        check("resume does not announce again", events.isEmpty && snap.phase == .work)
        (snap, events) = BobidoroEngine.tick(snap, config: config, now: later.addingTimeInterval(60))
        check("paused minute still ends in rest", events == [.restStarts] && snap.phase == .rest)

        // Asleep across the boundary: land on the original schedule, one event.
        (snap, _) = BobidoroEngine.start(config: config, now: t0)
        let slept = t0.addingTimeInterval(40 * 60)
        (snap, events) = BobidoroEngine.tick(snap, config: config, now: slept)
        check("slept into second work", snap.phase == .work && events == [.workStarts], "\(events) \(snap.phase)")
        check("slept deadline", snap.deadline == t0.addingTimeInterval(25 * 60 + 5 * 60 + 25 * 60))
        check("slept remaining", BobidoroEngine.remaining(snap, now: slept) == 15 * 60)

        // Asleep near the end of rest: still rest, announced once, no extra event.
        (snap, _) = BobidoroEngine.start(config: config, now: t0)
        let nearRestEnd = t0.addingTimeInterval(25 * 60 + 5 * 60 - 30)
        (snap, events) = BobidoroEngine.tick(snap, config: config, now: nearRestEnd)
        check("slept into rest", events == [.restStarts], "\(events)")
        check("rest still running", snap.phase == .rest && BobidoroEngine.remaining(snap, now: nearRestEnd) == 30)

        // Lengths are minutes in UserDefaults: unset means the defaults, a saved value is clamped to 1…60.
        let ud = UserDefaults.standard
        func clearMinutes() {
            for key in [BobidoroSettings.workKey, BobidoroSettings.restKey] {
                ud.removeObject(forKey: key)
            }
        }
        clearMinutes()
        check("minutes unset", BobidoroSettings.workMinutes == 25 && BobidoroSettings.restMinutes == 5)
        ud.set(40, forKey: BobidoroSettings.workKey)
        ud.set(12, forKey: BobidoroSettings.restKey)
        check("saved minutes", BobidoroSettings.workMinutes == 40 && BobidoroSettings.restMinutes == 12)
        ud.set(180, forKey: BobidoroSettings.workKey)
        ud.set(0, forKey: BobidoroSettings.restKey)
        check("saved minutes clamp", BobidoroSettings.workMinutes == 60 && BobidoroSettings.restMinutes == 1)
        clearMinutes()
        check("pill id", BobidoroSettings.pillId == "integration_bobidoro")

        if failed > 0 {
            print("\(failed) failed")
            exit(1)
        }
        print("All Bobidoro engine checks passed")
    }
}
