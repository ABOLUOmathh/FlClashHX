import Foundation

/// As FlClash's `initGeo`: without these a first start waits on a download that often fails direct.
enum GeoData {
    private static let files: [(bundled: String, known: [String])] = [
        ("GEOIP.metadb", ["Country.mmdb", "geoip.db", "geoip.metadb", "GEOIP.metadb"]),
        ("GEOSITE.dat", ["GeoSite.dat", "GEOSITE.dat"]),
    ]

    static func install(into home: URL) {
        let manager = FileManager.default
        for (bundled, known) in files {
            if let present = known.first(where: {
                manager.fileExists(atPath: home.appendingPathComponent($0).path)
            }) {
                ProbeLog.write("geo \(present) present")
                continue
            }
            guard let source = Bundle.main.url(forResource: bundled, withExtension: nil) else {
                ProbeLog.write("geo \(bundled) missing from the bundle")
                continue
            }
            do {
                try manager.copyItem(at: source, to: home.appendingPathComponent(bundled))
                ProbeLog.write("geo \(bundled) installed from the bundle")
            } catch {
                ProbeLog.write("geo \(bundled) install failed: \(error)")
            }
        }
    }
}
