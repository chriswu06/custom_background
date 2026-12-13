import Darwin
import Foundation
import Testing
@testable import UnderlayCore

@Suite struct ProcessSessionTests {
    /// Starts `sh` in a session of its own, as a terminal does. It is ready once it has printed a line.
    func start(_ script: String, folder: String = "/") throws -> pid_t {
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGMASK))
        // The threads that run tests block signals, and the program would go on doing that.
        var none = sigset_t()
        sigemptyset(&none)
        posix_spawnattr_setsigmask(&attributes, &none)
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawn_file_actions_addchdir_np(&actions, folder)
        var ends: [Int32] = [0, 0]
        #expect(pipe(&ends) == 0)
        posix_spawn_file_actions_adddup2(&actions, ends[1], 1)
        posix_spawn_file_actions_addclose(&actions, ends[0])
        defer {
            posix_spawnattr_destroy(&attributes)
            posix_spawn_file_actions_destroy(&actions)
            close(ends[0])
        }
        var pid: pid_t = 0
        let arguments = ["sh", "-c", script].map { strdup($0) } + [nil]
        defer { arguments.forEach { free($0) } }
        #expect(posix_spawn(&pid, "/bin/sh", &actions, &attributes, arguments, nil) == 0)
        close(ends[1])
        var byte: UInt8 = 0
        while read(ends[0], &byte, 1) == 1, byte != 10 {}
        return pid
    }

    func reap(_ pid: pid_t) -> Int32 {
        var status: Int32 = 0
        waitpid(pid, &status, 0)
        return status & 0x7f
    }

    @Test func everyGroupOfTheSessionEnds() throws {
        // `set -m` puts the background job into a group of its own.
        let pid = try start("set -m; sleep 60 & echo; wait")
        let members = ProcessSession(id: pid).members
        #expect(members.count == 2)
        #expect(Set(members.map { getpgid($0) }).count == 2)
        let began = ContinuousClock.now
        ProcessSession.end([.init(id: pid)], grace: .seconds(3))
        // It doesn't wait for this program to take note of the end.
        #expect(began.duration(to: .now) < .seconds(2))
        // The job was asked to end as well, but nobody waits for it.
        let deadline = ContinuousClock.now + .seconds(2)
        while !ProcessSession(id: pid).members.isEmpty, ContinuousClock.now < deadline { usleep(10_000) }
        #expect(ProcessSession(id: pid).members.isEmpty)
        #expect(reap(pid) == SIGHUP)
    }

    @Test func oneThatIgnoresTheRequestIsKilled() throws {
        let pid = try start("trap '' HUP; echo; while :; do sleep 0.05; done")
        let began = ContinuousClock.now
        ProcessSession.end([.init(id: pid)], grace: .milliseconds(200))
        #expect(began.duration(to: .now) < .seconds(2))
        #expect(reap(pid) == SIGKILL)
    }

    /// As `nohup` does, and as in macOS's own Terminal.
    @Test func aBackgroundJobThatIgnoresTheRequestGoesOn() throws {
        // Ready only once the job ignores the request.
        let pid = try start("exec 2>/dev/null; set -m; (trap '' HUP; echo; while :; do sleep 0.05; done) & wait")
        // The group, since its `sleep` is a new process each time.
        let job = try #require(ProcessSession(id: pid).members.map { getpgid($0) }.first { $0 != pid && $0 > 1 })
        defer { kill(-job, SIGKILL) }
        let began = ContinuousClock.now
        ProcessSession.end([.init(id: pid)], grace: .seconds(3))
        #expect(began.duration(to: .now) < .seconds(2))
        #expect(reap(pid) == SIGHUP)
        #expect(kill(-job, 0) == 0)
    }

    @Test func endingNothingReturnsAtOnce() {
        let began = ContinuousClock.now
        ProcessSession.end([], grace: .seconds(5))
        // Never this program's own session, or that of everything else.
        ProcessSession.end([.init(id: 0), .init(id: -1), .init(id: getsid(0))], grace: .seconds(5))
        #expect(began.duration(to: .now) < .seconds(1))
    }

    @Test func theFolderAndNameOfAProcessCanBeRead() throws {
        let pid = try start("echo; sleep 60; :", folder: "/private/var")
        #expect(RunningProcess(id: pid).folder?.path == "/private/var")
        #expect(RunningProcess(id: pid).name != nil)
        ProcessSession.end([.init(id: pid)], grace: .milliseconds(300))
        _ = reap(pid)
        #expect(RunningProcess(id: pid).folder == nil)
    }
}
