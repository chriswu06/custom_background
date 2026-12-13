import Foundation
import Testing
import os
@testable import UnderlayCore

/// What a request for a photo does on other threads.
@MainActor
@Suite struct PhotosAnswerTests {
    private final class Flag: Sendable {
        private let state = OSAllocatedUnfairLock(initialState: 0)
        var count: Int { state.withLock { $0 } }
        func raise() { state.withLock { $0 += 1 } }
    }

    @Test func anAnswerFromAnotherThreadArrives() async throws {
        let value = try await PhotoAnswer<Int>().value { answer in
            DispatchQueue.global().async { answer.finish(.success(7)) }
            return {}
        }
        #expect(value == 7)
    }

    @Test func onlyTheFirstAnswerCountsEvenIfItComesAtOnce() async throws {
        let cancelled = Flag()
        let value = try await PhotoAnswer<Int>().value { answer in
            answer.finish(.success(1))
            answer.finish(.failure(.offline))
            return { cancelled.raise() }
        }
        #expect(value == 1)
        #expect(cancelled.count == 0)
    }

    /// For example when the disk is full: nobody wants the rest.
    @Test func aFailureEndsTheRequest() async {
        let cancelled = Flag()
        await #expect(throws: PhotoError.diskFull) {
            try await PhotoAnswer<Int>().value { answer in
                DispatchQueue.global().async { answer.finish(.failure(.diskFull)) }
                return { cancelled.raise() }
            }
        }
        #expect(cancelled.count == 1)
    }

    @Test func cancellingAnswersAndEndsTheRequest() async {
        let started = Flag(), cancelled = Flag()
        let task = Task {
            try await PhotoAnswer<Int>().value { _ in
                started.raise()
                return { cancelled.raise() }
            }
        }
        await eventuallyWithPhotos { started.count == 1 }
        task.cancel()
        #expect(await task.result.isFailure)
        #expect(cancelled.count == 1)
    }

    @Test func nothingIsStartedForACancelledTask() async {
        let started = Flag()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await PhotoAnswer<Int>().value { answer in
                started.raise()
                answer.finish(.success(1))
                return {}
            }
        }
        #expect(await task.result.isFailure)
        #expect(started.count == 0)
    }

    @Test func progressIsToldOnlyUntilTheAnswer() async throws {
        let answer = PhotoAnswer<Int>()
        var told: [Double] = []
        let report = answer.reporting { told.append($0) }
        DispatchQueue.global().async { report(0.5) }
        await eventuallyWithPhotos { told == [0.5] }
        answer.finish(.success(1))
        report(0.9)
        try await Task.sleep(for: .milliseconds(50))
        #expect(told == [0.5])
    }
}

private extension Result {
    var isFailure: Bool { if case .failure = self { true } else { false } }
}

@Suite final class PhotoFileWriterTests {
    let files = PhotoFiles()
    deinit { files.removeAll() }

    @Test func piecesAreJoined() throws {
        let file = try files.place(for: "A.jpg")
        let writer = try PhotoFileWriter(file)
        try writer.write(Data([1, 2]))
        try writer.write(Data([3]))
        writer.close()
        #expect(try Data(contentsOf: file) == Data([1, 2, 3]))
    }

    @Test func aPieceThatComesTooLateIsRefused() throws {
        let file = try files.place(for: "A.jpg")
        let writer = try PhotoFileWriter(file)
        writer.close()
        writer.close()
        #expect(throws: (any Error).self) { try writer.write(Data([1])) }
        #expect(try Data(contentsOf: file).isEmpty)
    }

    @Test func aFolderThatIsGoneIsAnError() {
        #expect(throws: (any Error).self) { try PhotoFileWriter(files.folder.appending(path: "gone/A.jpg")) }
    }
}
