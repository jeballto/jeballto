import Foundation

struct Beta1DataError: Error, LocalizedError, Equatable {
  let path: String

  var errorDescription: String? {
    "Incompatible Jeballto Beta 1 data found at \(path)."
  }
}

enum StartupDataCompatibility {
  private struct StoreHeader: Decodable {
    let version: Int
  }

  static func checkStores(_ storage: StorageConfig) throws {
    for (path, maximumSize) in [
      (storage.databasePath, PersistenceStore.maxDatabaseSize),
      (storage.imageIndexPath, ImageStore.maximumIndexSize),
    ] {
      try checkStore(at: path, maximumSize: maximumSize)
      try checkStore(at: path + ".bak", maximumSize: maximumSize)
    }
  }

  private static func checkStore(at path: String, maximumSize: Int) throws {
    guard let data = try DurableMarkerStore.readDataIfPresent(from: path, maximumSize: maximumSize) else { return }
    let header: StoreHeader
    do {
      header = try JSONDecoder().decode(StoreHeader.self, from: data)
    } catch {
      throw ConfigError.invalidFormat("Cannot determine the store version at \(path): \(error.localizedDescription)")
    }
    if header.version == 1 { throw Beta1DataError(path: path) }
  }
}
