import Foundation
import BackgroundTasks

// MARK: - Background Sync Manager
//
// Info.plist must contain:
// BGTaskSchedulerPermittedIdentifiers → com.healthsync.midnight

class BackgroundSyncManager {

    static let taskIdentifier = "com.healthsync.midnight"
    private static var isRegistered = false

    static func registerBackgroundTask() {
        guard !isRegistered else { return }
        isRegistered = true
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            guard let processingTask = task as? BGProcessingTask else { return }
            handleMidnightSync(task: processingTask)
        }
        scheduleMidnightSync()
    }

    static func scheduleMidnightSync() {
        let request = BGProcessingTaskRequest(identifier: taskIdentifier)

        var components = DateComponents()
        components.hour = 0
        components.minute = 5

        guard let nextMidnight = Calendar.current.nextDate(
            after: Date(),
            matching: components,
            matchingPolicy: .nextTime
        ) else { return }

        request.earliestBeginDate = nextMidnight
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false

        try? BGTaskScheduler.shared.submit(request)
        print("✔ Midnight sync scheduled for \(nextMidnight)")
    }

    private static func handleMidnightSync(task: BGProcessingTask) {
        scheduleMidnightSync()

        let syncTask = Task {
            let healthManager = await HealthKitManager()
            await healthManager.requestAuthorization()

            let viewModel = await MainActor.run { DashboardViewModel() }
            await viewModel.loadHealthKit(using: healthManager)
            await MainActor.run { viewModel.checkTargetsAndNotify() }

            task.setTaskCompleted(success: true)
        }

        task.expirationHandler = {
            syncTask.cancel()
            task.setTaskCompleted(success: false)
        }
    }          
}

