import Foundation

/// Settings for a test, in memory only. A test suite made with `UserDefaults(suiteName:)` leaves a small file in
/// ~/Library/Preferences on every run, also after `removePersistentDomain`. Use this in its place.
final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    override func object(forKey key: String) -> Any? { values[key] }
    override func set(_ value: Any?, forKey key: String) {
        // The real one stops the app when it is given something that it can't store. So does this one.
        if let value { precondition(PropertyListSerialization.propertyList(value, isValidFor: .binary), "not a setting: \(key)") }
        values[key] = value
    }
    override func removeObject(forKey key: String) { values[key] = nil }

    override func string(forKey key: String) -> String? { values[key] as? String ?? (values[key] as? NSNumber)?.stringValue }
    override func bool(forKey key: String) -> Bool { (values[key] as? NSNumber)?.boolValue ?? (values[key] as? NSString)?.boolValue ?? false }
    override func integer(forKey key: String) -> Int { (values[key] as? NSNumber)?.intValue ?? (values[key] as? NSString)?.integerValue ?? 0 }
    override func double(forKey key: String) -> Double { (values[key] as? NSNumber)?.doubleValue ?? (values[key] as? NSString)?.doubleValue ?? 0 }
    override func float(forKey key: String) -> Float { Float(double(forKey: key)) }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func array(forKey key: String) -> [Any]? { values[key] as? [Any] }
    override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
    override func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
    override func set(_ value: Double, forKey key: String) { values[key] = value }
    override func set(_ value: Float, forKey key: String) { values[key] = value }

    /// It has one domain, whatever its name.
    override func persistentDomain(forName name: String) -> [String: Any]? { values }
    override func removePersistentDomain(forName name: String) { values = [:] }
}
