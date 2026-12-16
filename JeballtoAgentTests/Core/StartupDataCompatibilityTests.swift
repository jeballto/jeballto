import Darwin
import Foundation
import Testing
@testable import JeballtoAgent

@Suite(.tags(.core))
struct StartupDataCompatibilityTests {
  @Test
  @MainActor
  func shutdownWaitsForStartupToFinishAfterCancellation() async {
    var startupFinished = false
    var cleanupRan = false
    let startup = Task {
      defer { startupFinished = true }
      while !Task.isCancelled {
        await Task.yield()
      }
      await Task.yield()
    }
    let cleanup = JeballtoAgent.startShutdownCleanup(afterCancelling: startup) {
      #expect(startupFinished)
      cleanupRan = true
    }
    await cleanup.value
    #expect(startup.isCancelled)
    #expect(cleanupRan)
  }

  @Test(arguments: [
    "config.json",
    "vms.json",
    "vms.json.bak",
    "images.json",
    "images.json.bak",
  ])
  func incompatibleStartupPreservesFiles(legacyFile: String) throws {
    try withTemporaryDirectory(prefix: "startup-compatibility") { root in
      let configURL = URL(fileURLWithPath: root).appendingPathComponent("config.json")
      let config = makeTestConfig(root: root)
      try config.save(to: configURL.path)
      var configBytes = try Data(contentsOf: configURL)
      if legacyFile == "config.json" {
        var oldConfig = try #require(JSONSerialization.jsonObject(with: configBytes) as? [String: Any])
        var api = try #require(oldConfig["api"] as? [String: Any])
        api["token"] = "beta1-token-kept-for-rollback"
        api["enableHTTPS"] = false
        oldConfig["api"] = api
        oldConfig.removeValue(forKey: "version")
        configBytes = try JSONSerialization.data(withJSONObject: oldConfig, options: [.prettyPrinted, .sortedKeys])
      }

      let directory = configURL.deletingLastPathComponent()
      var originalFiles = [configURL: configBytes]
      for (name, key) in [
        ("vms.json", "vms"), ("vms.json.bak", "vms"),
        ("images.json", "images"), ("images.json.bak", "images"),
      ] {
        let version = legacyFile == name || legacyFile == "config.json" ? 1 : 2
        originalFiles[directory.appendingPathComponent(name)] = Data("{\"\(key)\":[],\"version\":\(version)}\n".utf8)
      }
      for (url, bytes) in originalFiles {
        try bytes.write(to: url)
      }

      let detectedPath = directory.appendingPathComponent(legacyFile).path
      #expect(throws: Beta1DataError(path: detectedPath)) {
        _ = try Config.loadForStartup(from: configURL.path)
      }
      for (url, bytes) in originalFiles {
        #expect(try Data(contentsOf: url) == bytes)
      }
    }
  }

  @Test
  func missingConfigDoesNotCreateAnythingDuringPreflight() throws {
    try withTemporaryDirectory(prefix: "startup-compatibility") { root in
      let path = "\(root)/support/config.json"
      _ = try Config.loadForStartup(from: path, defaults: makeTestConfig(root: root))
      #expect(!FileManager.default.fileExists(atPath: "\(root)/support"))
    }
  }

  @Test(arguments: ["oversized", "malformed", "fifo"])
  func uncheckableStoreStopsPreflight(kind: String) throws {
    try withTemporaryDirectory(prefix: "startup-compatibility") { root in
      let config = makeTestConfig(root: root)
      let configPath = "\(root)/config.json"
      try config.save(to: configPath)
      let file = URL(fileURLWithPath: config.storage.imageIndexPath)
      switch kind {
      case "oversized":
        try Data(#"{"version":1,"images":[]}"#.utf8).write(to: file)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.truncate(atOffset: UInt64(ImageStore.maximumIndexSize + 1))
      case "fifo":
        try #require(file.path.withCString { mkfifo($0, 0o600) } == 0)
      default:
        try Data("{".utf8).write(to: file)
      }

      #expect(throws: (any Error).self) { try Config.loadForStartup(from: configPath) }
      #expect(FileManager.default.fileExists(atPath: file.path))
    }
  }

  @Test
  func savingAfterTokenResolutionUsesCurrentConfig() throws {
    try withTemporaryDirectory(prefix: "startup-compatibility") { root in
      let path = "\(root)/config.json"
      var config = makeTestConfig(root: root)
      try config.save(to: path)
      let initial = try Config.loadForStartup(from: path)

      config.api.port += 1
      try config.save(to: path)
      let activated = try Config.saveForStartup(token: initial.api.token, at: path)
      #expect(activated.api.port == config.api.port)
      #expect(activated.api.token == initial.api.token)
      #expect(try Config.load(from: path).api.port == config.api.port)
    }
  }

  @Test
  func versionedConfigLoadsAndUnknownVersionIsRejected() throws {
    try withTemporaryDirectory(prefix: "startup-compatibility") { root in
      let url = URL(fileURLWithPath: "\(root)/config.json")
      let config = makeTestConfig(root: root)
      try config.save(to: url.path)
      let loaded = try Config.loadForStartup(from: url.path)
      #expect(loaded.storage.databasePath == config.storage.databasePath)

      let bytes = try Data(contentsOf: url)
      var fields = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
      #expect(fields["version"] as? Int == Config.currentFileVersion)

      fields.removeValue(forKey: "version")
      let unversioned = try JSONSerialization.data(withJSONObject: fields)
      try unversioned.write(to: url)
      _ = try Config.loadForStartup(from: url.path)
      #expect(try Data(contentsOf: url) == unversioned)

      fields["version"] = 99
      let unsupported = try JSONSerialization.data(withJSONObject: fields)
      try unsupported.write(to: url)
      #expect(throws: ConfigError.self) {
        _ = try Config.loadForStartup(from: url.path)
      }
      #expect(try Data(contentsOf: url) == unsupported)
    }
  }
}
