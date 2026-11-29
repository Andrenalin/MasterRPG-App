// @copyright André Trettin

import Foundation

/// A short sound played at once on every device of a game, unsynchronized with the music: the
/// dice roll, and an audio track small enough to be a sound effect.
///
/// A sound effect that a player lacks travels inline with its play command, as one SharePlay
/// Messenger message of at most `maximumChunkCount` chunks. The message is the audio's package
/// (the file plus its item, about 1.8 kB) in Base64 (4/3), inside the game envelope (about
/// 1.1 kB for three players; it grows with the roster).
public enum GameSoundEffect {
    /// The most SharePlay chunks a sound effect message takes.
    public static let maximumChunkCount = 3
    /// The bytes of one SharePlay chunk: `SharePlaySingleQueuePackageSender.packageSize`, pinned
    /// to it by a test.
    public static let chunkByteCount = 64_000
    /// The largest encoded sound effect message: exactly `maximumChunkCount` chunks.
    public static let maximumMessageByteCount = maximumChunkCount * chunkByteCount

    /// What the envelope may take of `maximumMessageByteCount` for `maximumByteCount`: enough for
    /// a table of about two dozen players. A larger roster is caught when the message is sent.
    static let envelopeReserve = 8 * ByteUnit.kilobyte
    /// What the package adds to the file: the audio item and the package framing.
    static let packageOverhead = 2 * ByteUnit.kilobyte

    /// The largest audio file that is played as a sound effect: 136,000 bytes, the file whose
    /// package fits `maximumChunkCount` chunks beside an envelope of `envelopeReserve`.
    public static let maximumByteCount =
        (maximumMessageByteCount - envelopeReserve) / 4 * 3 - packageOverhead

    /// The playback volume of a sound effect, under the system volume. The music volume of the
    /// audio player does not apply.
    public static let volume: Float = 0.33

    /// Whether a file of `byteCount` bytes is small enough to be a sound effect.
    public static func fits(byteCount: Int?) -> Bool {
        guard let byteCount else { return false }
        return byteCount > 0 && byteCount <= maximumByteCount
    }

    /// Whether a message whose envelope encodes to `envelopeByteCount` bytes without data still
    /// takes at most `maximumChunkCount` chunks with a payload of `payloadByteCount` bytes, which
    /// it carries in Base64.
    public static func fitsChunks(payloadByteCount: Int, envelopeByteCount: Int) -> Bool {
        let base64ByteCount = (payloadByteCount + 2) / 3 * 4
        return envelopeByteCount + base64ByteCount <= maximumMessageByteCount
    }
}
