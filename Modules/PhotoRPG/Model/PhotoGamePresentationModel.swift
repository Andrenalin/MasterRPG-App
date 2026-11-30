// @copyright André Trettin

import Foundation
import Observation

/// The photo the running game actively shows. Only a show-photo event sets it; a photo that
/// was merely stored (a map's pin photos, an asset repair, a saved-game load) never does.
///
/// The visionOS 3D image viewer follows this model instead of `ItemGameModel.currentItemId`:
/// that is just the first cached game item, so a stored photo landing in an empty list became
/// "current" and popped the viewer open for a photo nobody revealed.
@MainActor @Observable
public final class PhotoGamePresentationModel {
    public init() {}

    public private(set) var presentedItemId: UUID?
    /// Counts the show-photo events. Showing the same photo again changes it, so the viewer
    /// reopens a closed window and loads a replaced file; following only the id did neither.
    /// See CODE_AUDIT_31 §5.38.
    public private(set) var presentationCount = 0

    public func present(itemId: UUID) {
        presentedItemId = itemId
        presentationCount &+= 1
    }

    public func reset() {
        presentedItemId = nil
    }
}
