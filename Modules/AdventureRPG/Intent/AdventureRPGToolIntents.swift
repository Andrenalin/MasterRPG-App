// @copyright André Trettin

#if !os(tvOS)

import AppIntents

// Siri can choose and fill these intents as tools (iOS 27.3). The conformance is added in an
// extension and not with `@AppIntent(.tool)`, because the intents ship on the 26 releases and stay
// in Shortcuts and Spotlight there. A tool has no requirements beyond `AppIntent`, so the intent
// itself is unchanged. At most 40 intents of the whole app may be tools: see
// `Docu/Siri_Integration.md` for the list.

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
extension CreateAdventureIntent: ToolIntent {}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
extension AppendAdventureSectionIntent: ToolIntent {}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
extension UpdateAdventureIntent: ToolIntent {}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
extension StartAdventureGameIntent: ToolIntent {}

#endif
