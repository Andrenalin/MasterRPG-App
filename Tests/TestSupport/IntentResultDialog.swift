// @copyright André Trettin

import AppIntents

/// The dialog inside an intent's result. `ProvidesDialog` has no public accessor, so it is read from the result's
/// reflection; `nil` for a result without one.
func intentDialog(of result: some ProvidesDialog) -> IntentDialog? {
    Mirror(reflecting: result).children.first { $0.label == "dialog" }?.value as? IntentDialog
}
