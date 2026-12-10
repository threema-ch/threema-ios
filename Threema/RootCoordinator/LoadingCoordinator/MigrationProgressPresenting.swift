/// Shows the progress of the database, files and app migrations during the launch
///
/// The migrations block the main thread, thus implementations must get each update on screen before they return.
@MainActor
protocol MigrationProgressPresenting: AnyObject {
    func showMigrationProgress(completedSteps: Int, totalSteps: Int)
    func hideMigrationProgress()
}
