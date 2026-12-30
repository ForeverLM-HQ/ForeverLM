import CryptoKit
import Foundation

extension Sequence where Element == UInt8 {
    /// Lowercase hexadecimal, two digits a byte: the form every stored digest,
    /// cache key and content hash in the app uses.
    var hexString: String {
        // Not a format string per byte: the card counts make an id for each
        // card, and most of that time went into formatting.
        let digits = Array("0123456789abcdef".utf8)
        var text: [UInt8] = []
        for byte in self {
            text.append(digits[Int(byte >> 4)])
            text.append(digits[Int(byte & 15)])
        }
        return String(decoding: text, as: UTF8.self)
    }
}

extension Data {
    /// The SHA-256 of these bytes, as lowercase hexadecimal.
    var sha256Hex: String {
        SHA256.hash(data: self).hexString
    }
}

extension String {
    /// The SHA-256 of this text's UTF-8 bytes, as lowercase hexadecimal.
    var sha256Hex: String {
        Data(utf8).sha256Hex
    }
}
