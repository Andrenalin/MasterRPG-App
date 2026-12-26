// @copyright André Trettin

import CoreRPG
import Foundation
import Testing

@testable import GameRPG

@MainActor
struct SearchModelTests {
    @Test func initializesWithEmptyResults() async throws {
        let model = GlobalSearchModel()

        #expect(model.searchText.isEmpty)
        #expect(model.results.isEmpty)
        #expect(model.isSearching == false)
        #expect(model.selection == nil)
    }

    @Test func initializesWithSearchText() async throws {
        let model = GlobalSearchModel(searchText: "test")

        #expect(model.searchText == "test")
        #expect(model.results.isEmpty)
    }

    @Test func assigningNilCancelsCurrentTask() async throws {
        let model = GlobalSearchModel()

        // A long-running task that records whether its sleep was cancelled.
        var wasCancelled = false
        let task = Task<Void, Never> {
            do {
                try await Task.sleep(for: .seconds(10))
            } catch {
                wasCancelled = true
            }
        }

        model.currentTask = task
        model.currentTask = nil  // triggers `didSet`'s auto-cancel of the previous task

        // Without the expectation a regression slept the full 10 s and still passed.
        // See CODE_AUDIT_21 §9.15.
        await task.value
        #expect(wasCancelled, "assigning nil cancels the task that was stored")
    }

    @Test func currentTaskKeepsTheStoredTaskRunning() async {
        let model = GlobalSearchModel()
        let task = Task<Void, Never> {}

        model.currentTask = task

        #expect(model.currentTask == task)
        #expect(!task.isCancelled)
        await task.value
    }

    // Without the cancellation the sleep would outlast the time limit. No stopwatch: under a
    // full parallel run a cancelled sleep has resumed seconds late without anything being wrong.
    @Test(.timeLimit(.minutes(5)))
    func assigningNilBeforeAwaitDoesNotHang() async throws {
        let model = GlobalSearchModel()
        var wasCancelled = false
        let task = Task<Void, Never> {
            do {
                try await Task.sleep(for: .seconds(3600))
            } catch {
                wasCancelled = true
            }
        }

        model.currentTask = task
        model.currentTask = nil  // triggers `didSet`'s auto-cancel
        await task.value

        #expect(wasCancelled)
    }

    @Test func assigningNewTaskCancelsPreviousViaDidSet() async throws {
        let model = GlobalSearchModel()
        var firstCompleted = false
        var secondCompleted = false

        // First task - checks cancellation
        let firstTask = Task<Void, Never> {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            firstCompleted = true
        }
        model.currentTask = firstTask

        let secondTask = Task<Void, Never> {
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled else { return }
            secondCompleted = true
        }
        // Assigning the second task cancels the first via `didSet`.
        model.currentTask = secondTask
        await secondTask.value

        // First should be cancelled, second should complete
        #expect(firstCompleted == false)
        #expect(secondCompleted == true)
    }

    @Test func onlyTheLastAssignedTaskSurvives() {
        let model = GlobalSearchModel()
        let tasks = (0..<10).map { _ in Task<Void, Never> { try? await Task.sleep(for: .seconds(3600)) } }

        for task in tasks { model.currentTask = task }

        #expect(tasks.dropLast().filter { !$0.isCancelled }.isEmpty)
        #expect(tasks.last?.isCancelled == false)
        model.currentTask = nil
        #expect(tasks.last?.isCancelled == true)
    }
}
