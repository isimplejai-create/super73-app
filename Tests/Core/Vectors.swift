import Foundation
import XCTest

// Named CoreVectors because VectorTests.swift, in the same Xcode test bundle, already has a `Vectors`.
enum CoreVectors {
    private final class BundleToken {}

    /// Linux reads the folder ci/linux_tests.sh names; in Xcode the files are resources of the test bundle.
    static func load<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
        let url: URL
        if let dir = ProcessInfo.processInfo.environment["RX_VECTORS"] {
            url = URL(fileURLWithPath: dir).appendingPathComponent(name + ".json")
        } else {
            url = try XCTUnwrap(Bundle(for: BundleToken.self).url(forResource: name, withExtension: "json"))
        }
        return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }
}
