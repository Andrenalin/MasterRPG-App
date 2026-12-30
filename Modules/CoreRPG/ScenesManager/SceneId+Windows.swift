// @copyright André Trettin

import Foundation

extension SceneId {
    public static var additionalEditor: Self { .init(rawValue: "additionalEditor") }
    public static var adventureViewer: Self { .init(rawValue: "adventureViewer") }
    public static var battleRound: Self { .init(rawValue: "battleRound") }
    /// visionOS: the story of a Solo Game, a window next to the table.
    public static var coMasterStory: Self { .init(rawValue: "coMasterStory") }
    public static var editor: Self { .init(rawValue: "editor") }
    public static var game: Self { .init(rawValue: "game") }
    
    public static var gameStatistics: Self { .init(rawValue: "gameStatistics") }
    public static var gameTable: Self { .init(rawValue: "gameTable") }
    public static var gamePlayer: Self { .init(rawValue: "gamePlayer") }
    public static var imageSpaceViewer: Self { .init(rawValue: "imageSpaceViewer") }
    public static var mapEditor: Self { .init(rawValue: "mapEditor") }
    public static var mapTileEditor: Self { .init(rawValue: "mapTileEditor") }
    /// visionOS: the map editor's 3D preview, a volume next to the editor.
    public static var mapTablePreview: Self { .init(rawValue: "mapTablePreview") }
    public static var pdfViewer: Self { .init(rawValue: "pdfViewer") }
    public static var photoViewer: Self { .init(rawValue: "photoViewer") }
    public static var search: Self { .init(rawValue: "search") }
    public static var settings: Self { .init(rawValue: "settings") }
    /// macOS, visionOS: the game master's players / a player's companions, as a window instead of a popover.
    public static var tablePlayers: Self { .init(rawValue: "tablePlayers") }
    public static var spaceViewer: Self { .init(rawValue: "spaceViewer") }
    public static var tableViewer: Self { .init(rawValue: "tableViewer") }
    public static var tableGenerator: Self { .init(rawValue: "tableGenerator") }
    /// macOS, visionOS: "New Adventure from PDF": choosing the PDF, reading it and the review of the result.
    public static var adventurePdfImport: Self { .init(rawValue: "adventurePdfImport") }
    /// macOS, visionOS: "New Rule from PDF": choosing the PDF, reading it and the review of the result.
    public static var rulePdfImport: Self { .init(rawValue: "rulePdfImport") }
    public static var valueViewer: Self { .init(rawValue: "valueViewer") }
    public static var weatherViewer: Self { .init(rawValue: "weatherViewer") }
    /// visionOS: a weather's photo in spatial 3D with the weather in front of it.
    public static var weatherSpaceViewer: Self { .init(rawValue: "weatherSpaceViewer") }
    
    
    public static func sceneId(for networkModule: NetworkModules) -> SceneId {
        SceneId(rawValue: networkModule.linkWindowId)
    }
    
    public static func viewerId(for networkModule: NetworkModules) -> SceneId {
        SceneId(rawValue: networkModule.viewerWindowId)
    }
}
