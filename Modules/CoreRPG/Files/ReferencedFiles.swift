// @copyright André Trettin

import CoreData
import Foundation

/// The item files a database references, for the one-time migration into the App Group.
public enum ReferencedFiles {
    /// The entities that hold a `fileUrl`, and the module that stores their files.
    static let modules: [String: NetworkModules] = [
        "RPGAudio": .audio,
        "RPGPdf": .pdf,
        "RPGPhoto": .photo,
        "RPGSpace": .space
    ]

    /// The paths below `Documents` of the referenced files, or `nil` when the database cannot be
    /// read.
    public static func paths(in context: NSManagedObjectContext) async -> [String]? {
        await context.perform {
            var paths: [String] = []
            for (entity, module) in modules {
                guard context.persistentStoreCoordinator?.managedObjectModel.entitiesByName[entity] != nil else { continue }
                let request = NSFetchRequest<NSDictionary>(entityName: entity)
                request.resultType = .dictionaryResultType
                request.propertiesToFetch = ["fileUrl"]
                guard let rows = try? context.fetch(request) else { return nil }
                paths += rows.compactMap { row in
                    (row["fileUrl"] as? String)
                        .flatMap { FileUrl(string: $0) }
                        .flatMap { path(of: $0, module: module.token) }
                }
            }
            return paths
        }
    }

    /// Where `fileUrl` is below `Documents`, or `nil` for a file the app does not keep in its
    /// own iCloud Drive folder (a web address, or a file of the user's).
    static func path(of fileUrl: FileUrl, module: String) -> String? {
        switch fileUrl.location {
        case .newCloud:
            let controller = CloudDocumentController(modulePath: module)
            return controller.relativeComponents(of: fileUrl.rawUrl)
                .map { ([controller.modulePath] + $0).joined(separator: "/") }
        case .appCloud:
            // A legacy reference: its path starts at `Documents`.
            let components = CloudDocumentController.safeComponents(fileUrl.rawUrl.pathComponents)
            return components.isEmpty ? nil : components.joined(separator: "/")
        case .local, .icloud, .other, .url:
            return nil
        }
    }
}
