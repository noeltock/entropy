import Foundation

extension Diagnosis {
  static func virtualDisk() -> Finding? {
    let image = home.appendingPathComponent(
      "Library/Group Containers/HUAQ24HBR6.dev.orbstack/data/data.img")
    var st = stat()
    if [image.appendingPathExtension("raw"), image].contains(where: {
      lstat($0.path, &st) == 0 && st.st_mode & S_IFMT == S_IFREG
    }) {
      return Finding(
        name: "OrbStack virtual disk", group: "On Mac",
        detail: "Allocated blocks. Includes guest data. Never add this to engine estimates.",
        gbValue: Double(st.st_blocks) * 512 / 1e9)
    }
    return nil
  }
  static func containers() -> Diagnosis {
    let rows = [virtualDisk()].compactMap { $0 }
    let docker = "/Applications/OrbStack.app/Contents/MacOS/xbin/docker"
    func query(_ args: [String], _ timeout: Double = 6) throws -> [String] {
      String(decoding: try Cleanup.probe(docker, args, timeout: timeout), as: UTF8.self).split(
        separator: "\n"
      ).map(String.init)
    }
    let local = ["--context", "orbstack"]
    do {
      guard FileManager.default.fileExists(atPath: home.path + "/.orbstack/run/docker.sock"),
        ProcessInfo.processInfo.environment["DOCKER_HOST"] == nil,
        [nil, "orbstack"].contains(ProcessInfo.processInfo.environment["DOCKER_CONTEXT"]),
        try query(["context", "show"]) == ["orbstack"],
        try query(["context", "inspect", "orbstack", "--format", "{{.Endpoints.docker.Host}}"]) == [
          "unix://" + home.path + "/.orbstack/run/docker.sock"
        ],
        try query(local + ["info", "--format", "{{.Name}}"]) == ["orbstack"]
      else { throw Hold("Context mismatch") }
      let data = try Cleanup.probe(
        "/usr/bin/curl",
        [
          "-q", "--silent", "--show-error", "--fail", "--noproxy", "*", "--max-time", "40",
          "--unix-socket", home.path + "/.orbstack/run/docker.sock", "http://localhost/system/df",
        ], timeout: 42)
      return try engine(data, hostRows: rows)
    } catch {
      return Diagnosis(
        scope: "OrbStack",
        note:
          "Live inspection unavailable. Check local OrbStack, its context and socket. No engine switched.",
        rows: rows)
    }
  }

  static func engine(_ data: Data, hostRows: [Finding]) throws -> Diagnosis {
    typealias Object = [String: Any]
    guard let payload = try JSONSerialization.jsonObject(with: data) as? Object,
      payload["Containers"] != nil
    else { throw Hold("No disk report") }
    func records(_ key: String) -> [Object] { payload[key] as? [Object] ?? [] }
    func size(_ value: Any?) -> Double? {
      guard let bytes = value as? Int64, bytes >= 0 else { return nil }
      return Double(bytes) / 1e9
    }
    var rows = [Finding]()
    for c in records("Containers") {
      guard let name = (c["Names"] as? [String])?.first else { continue }
      let project =
        (c["Labels"] as? [String: String])?["com.docker.compose.project"] ?? "Standalone"
      var links = ["image:" + (c["Image"] as? String ?? "unknown")]
      for m in c["Mounts"] as? [Object] ?? [] {
        guard let type = m["Type"] as? String,
          let source = m[type == "volume" ? "Name" : "Source"] as? String
        else { continue }
        links.append(type + ":" + source)
      }
      let ports = (c["Ports"] as? [Object] ?? []).compactMap {
        ($0["PublicPort"] as? Int).map { String($0) }
      }
      let status =
        (c["State"] as? String ?? "Unknown")
        + (ports.isEmpty ? "" : " · ports " + ports.joined(separator: ", "))
      rows.append(
        Finding(
          name: String(name.drop(while: { $0 == "/" })), group: project,
          detail: status + " · Writable layer only", gbValue: size(c["SizeRw"]), links: links))
    }
    for v in records("Volumes") {
      let usage = v["UsageData"] as? Object
      let refs = (usage?["RefCount"] as? Int).map { $0 < 0 ? "Unknown" : String($0) } ?? "Unknown"
      rows.append(
        Finding(
          name: v["Name"] as? String ?? "Unnamed", group: "Volume",
          detail: refs + " references · Protected even when detached.",
          gbValue: size(usage?["Size"])))
    }
    var uniqueTotal = 0.0
    var complete = true
    for image in records("Images") {
      let total = size(image["Size"])
      let shared = size(image["SharedSize"])
      var unique: Double?
      if let total, let shared, total >= shared { unique = total - shared }
      if let unique { uniqueTotal += unique } else { complete = false }
      let tags = image["RepoTags"] as? [String]
      let id = String((image["Id"] as? String ?? "Untagged").suffix(12))
      rows.append(
        Finding(
          name: tags?.first ?? id, group: "Image",
          detail: gb(total) + " total · " + gb(shared)
            + " shared · This row counts unique layers only.",
          gbValue: unique))
    }
    let layers = size(payload["LayersSize"])
    if let layers, layers - uniqueTotal > 0.0000000005 {
      rows.append(
        Finding(
          name: complete ? "Shared image layers" : "Shared or unassigned layers", group: "Image",
          detail: "Engine layer total minus known unique bytes. Counted once across images.",
          gbValue: layers - uniqueTotal))
    }
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let plain = ISO8601DateFormatter()
    for item in records("BuildCache") where item["Shared"] as? Bool == false {
      let last = (item["LastUsedAt"] as? String).flatMap {
        fractional.date(from: $0) ?? plain.date(from: $0)
      }
      let state = item["InUse"] as? Bool == true ? "In use" : "Unshared"
      rows.append(
        Finding(
          name: String((item["ID"] as? String ?? "Cache").prefix(12)), group: "Build cache",
          detail: state + " · Shared cache records excluded.", gbValue: size(item["Size"]),
          lastUsedAt: last.map { Int($0.timeIntervalSince1970) }))
    }
    return Diagnosis(
      scope: "OrbStack",
      note:
        "Engine estimates exclude shared build cache. The Mac virtual disk includes guest data and is shown separately."
        + ((layers ?? -1) < uniqueTotal - 0.0000000005
          ? " Shared image total unavailable."
          : complete ? "" : " Unassigned image bytes are grouped with shared layers."),
      rows: hostRows + rows.sorted { ($0.gbValue ?? -1) > ($1.gbValue ?? -1) })
  }

  static func folders(_ folder: URL, projects: Bool) throws -> Diagnosis {
    let fm = FileManager.default
    let base = folder.standardizedFileURL
    guard base.resolvingSymlinksInPath().path == base.path,
      base.path == home.path || base.path.hasPrefix(home.path + "/")
    else { throw Hold("Choose a local folder in your home directory.") }
    var vol = statfs()
    guard statfs(base.path, &vol) == 0, vol.f_flags & UInt32(MNT_LOCAL) != 0 else {
      throw Hold("Only local folders are supported.")
    }
    let entries = try fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)
    let single = projects && fm.fileExists(atPath: base.appendingPathComponent(".git").path)
    var baseStat = stat()
    guard lstat(base.path, &baseStat) == 0 else { throw Hold("Folder unavailable.") }
    let dirs =
      single
      ? [base]
      : entries.filter { url in
        var s = stat()
        guard lstat(url.path, &s) == 0, s.st_dev == baseStat.st_dev, s.st_mode & S_IFMT == S_IFDIR
        else { return false }
        return !projects || fm.fileExists(atPath: url.appendingPathComponent(".git").path)
      }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    var results = [Finding]()
    if !projects {
      for url in entries {
        var s = stat()
        guard lstat(url.path, &s) == 0, s.st_dev == baseStat.st_dev, s.st_mode & S_IFMT == S_IFREG
        else { continue }
        results.append(
          Finding(
            name: url.lastPathComponent, group: "File", detail: url.path,
            gbValue: Double(s.st_blocks) * 512 / 1e9, modifiedAt: Int(s.st_mtimespec.tv_sec)))
      }
      results = Array(results.sorted { ($0.gbValue ?? 0) > ($1.gbValue ?? 0) }.prefix(120))
    }
    let deadline = ProcessInfo.processInfo.systemUptime + 35
    for url in dirs.prefix(120) {
      if Task.isCancelled { throw CancellationError() }
      let project = url.lastPathComponent
      let targets =
        projects
        ? [".git", "node_modules", ".build", "dist", "build", "target", ".next", ".venv", "vendor"]
          .map { url.appendingPathComponent($0) }.filter { fm.fileExists(atPath: $0.path) } : [url]
      for target in targets {
        if Task.isCancelled { throw CancellationError() }
        var s = stat()
        var amount: Double?
        if ProcessInfo.processInfo.systemUptime < deadline, lstat(target.path, &s) == 0,
          s.st_dev == baseStat.st_dev,
          s.st_mode & S_IFMT == S_IFDIR,
          let data = try? Cleanup.probe("/usr/bin/du", ["-skx", target.path], timeout: 5),
          let value = Double(String(decoding: data, as: UTF8.self).components(separatedBy: "\t")[0])
        {
          amount = value * 1024 / 1e9
        }
        results.append(
          Finding(
            name: target.lastPathComponent, group: projects ? project : "Directory",
            detail: target.path, gbValue: amount,
            modifiedAt: s.st_mtimespec.tv_sec > 0 ? Int(s.st_mtimespec.tv_sec) : nil))
      }
    }
    return Diagnosis(
      scope: projects ? "Project footprint" : "Storage atlas",
      note: base.path + " · "
        + (projects
          ? "Git metadata, dependencies and common build folders only."
          : "Immediate directories and up to 120 largest files.")
        + " Allocated estimates can share blocks. Unknown includes timeouts and denied access."
        + (dirs.count > 120 ? " First 120 directories only." : ""),
      rows: results.sorted { ($0.gbValue ?? -1) > ($1.gbValue ?? -1) })
  }
}

extension Finding {
  var engineKind: String {
    if !links.isEmpty { return "Containers" }
    switch group {
    case "Image": return "Images"
    case "Volume": return "Volumes"
    default: return group
    }
  }
  var engineLabel: String {
    links.isEmpty ? engineKind : "Container · " + group
  }
  var byEngineKind: Finding {
    Finding(name: name, group: engineKind, detail: detail, gbValue: gbValue)
  }
}
