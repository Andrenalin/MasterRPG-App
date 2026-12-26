// @copyright André Trettin

#if canImport(Testing)
import Testing

extension Collection {
    /// The element at `offset` from the start. A shorter collection fails the test that asks,
    /// where a subscript would end the whole run and hide every other result.
    func required(_ offset: Int, sourceLocation: SourceLocation = #_sourceLocation) throws -> Element {
        try #require(dropFirst(offset).first, "no element at \(offset)", sourceLocation: sourceLocation)
    }
}
#endif
