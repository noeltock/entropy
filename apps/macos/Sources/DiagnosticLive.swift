import Foundation

extension Diagnosis {
  static func containers() -> Diagnosis {
    var rows = [Finding]()
    let image = home.appendingPathComponent(
      "Library/Group Containers/HUAQ24HBR6.dev.orbstack/data/data.img")
    var st = stat()
    if [image.appendingPathExtension("raw"), image].contains(where: {
      lstat($0.path, &st) == 0 && st.st_mode & S_IFMT == S_IFREG
    }) {
      rows.append(
        Finding(
          name: "OrbStack virtual disk", group: "On Mac",
          detail: "Allocated blocks. Includes guest data. Never add this to engine estimates.",
          gbValue: Double(st.st_blocks) * 512 / 1e9))
    }
    let docker = "/Applications/OrbStack.app/Contents/MacOS/xbin/docker"
    func query(_ args: [String], _ timeout: Double = 6) throws -> [String] {
      String(decoding: try Cleanup.probe(docker, args, timeout: timeout), as: UTF8.self).split(
        separator: "\n"
      ).map(String.init)
    }
    let local = ["--context", "orbstack"]
    do {
      guard ProcessInfo.processInfo.environment["DOCKER_HOST"] == nil,
        [nil, "orbstack"].contains(ProcessInfo.processInfo.environment["DOCKER_CONTEXT"]),
        try query(["context", "show"]) == ["orbstack"],
        try query(["context", "inspect", "orbstack", "--format", "{{.Endpoints.docker.Host}}"]) == [
          "unix://" + home.path + "/.orbstack/run/docker.sock"
        ],
        try query(local + ["info", "--format", "{{.Name}}"]) == ["orbstack"]
      else { throw Hold("Context mismatch") }
      let format =
        #"{{.Label "com.docker.compose.project"}}|{{.Names}}|{{.State}}|{{.Image}}|{{.Ports}}"#
      let list = try query(local + ["ps", "-a", "--format", format])
      let names = list.compactMap { line -> String? in
        let f = line.components(separatedBy: "|")
        return f.count == 5 ? f[1] : nil
      }
      let mounts =
        names.isEmpty
        ? []
        : try query(
          local + [
            "container", "inspect", "--format",
            #"{{.Name}}|{{range .Mounts}}{{.Type}}:{{if .Name}}{{.Name}}{{else}}{{.Source}}{{end}}|{{end}}"#,
            "--",
          ] + Array(names.prefix(250)))
      var refs = [String: [String]]()
      for mount in mounts {
        let a = mount.components(separatedBy: "|")
        refs[String(a[0].dropFirst())] = a.dropFirst().filter { !$0.isEmpty }
      }
      for line in list {
        let f = line.components(separatedBy: "|")
        guard f.count == 5 else { continue }
        let links = ["image:" + f[3]] + (refs[f[1]] ?? [])
        rows.append(
          Finding(
            name: f[1], group: f[0].isEmpty ? "Standalone" : f[0],
            detail: f[2] + "  " + f[4] + (refs[f[1]] == nil ? " · Mounts unknown" : ""),
            links: links))
      }
      let usage = try? query(
        local + ["system", "df", "--format", "{{.Type}}|{{.Size}}|{{.Reclaimable}}"], 30)
      for item in usage ?? [] {
        let f = item.components(separatedBy: "|")
        if f.count == 3 {
          rows.insert(
            Finding(
              name: f[0] + "  ·  " + f[1], group: "Engine",
              detail: f[0].contains("Volumes")
                ? "Volumes protected, including unattached data."
                : "Engine estimate " + f[2] + " reclaimable. Shared layers can overlap."), at: 0)
        }
      }
      return Diagnosis(
        scope: "OrbStack",
        note: "Local engine · " + String(list.count)
          + " containers. Links show references, never permission to remove."
          + (usage == nil ? " Disk usage unavailable." : ""), rows: rows)
    } catch {
      return Diagnosis(
        scope: "OrbStack",
        note:
          "Live inspection unavailable. Check local OrbStack, its context and socket. No engine switched.",
        rows: rows)
    }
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
            detail: target.path, gbValue: amount))
      }
    }
    return Diagnosis(
      scope: projects ? "Project footprint" : "Storage atlas",
      note: base.path + " · "
        + (projects
          ? "Git metadata, dependencies and common build folders only."
          : "Immediate directories only.")
        + " Allocated estimates can share blocks. Unknown includes timeouts and denied access."
        + (dirs.count > 120 ? " First 120 directories only." : ""),
      rows: results.sorted { ($0.gbValue ?? -1) > ($1.gbValue ?? -1) })
  }
}
