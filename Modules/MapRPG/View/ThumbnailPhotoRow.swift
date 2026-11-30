// @copyright André Trettin

import CoreRPG
import PhotoRPG
import SwiftUI

struct ThumbnailPhotoRow: View, Equatable {
    let itemId: UUID
    var item: MapModel? = nil

    @Environment(MapRootModel.self) private var root

    var body: some View {
        if let photoId = model?.photoId {
            root.photoRoot.viewController.thumbnailRow(root: root.photoRoot, for: photoId, listDisplayModel: root.listDisplayModel)
        }
    }

    private var model: MapModel? {
        item ?? root.itemController.itemSync(for: itemId)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        // The row shows only the photo: comparing whole maps (every room of a hex grid) on each
        // list update was the cost. See CODE_AUDIT_31 §7.4.
        lhs.itemId == rhs.itemId && lhs.item?.photoId == rhs.item?.photoId && (lhs.item == nil) == (rhs.item == nil)
    }
}

#Preview(traits: .mockData) {
    ThumbnailPhotoRow(itemId: MockData.previewId)
}
