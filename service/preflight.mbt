// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
/// Resolve existing parents before opening any listeners. Configuration is a
/// trusted administrative input; this check is not a hostile-filesystem sandbox.
pub async fn Runtime::preflight(self : Runtime) -> Unit {
  let paths : Map[String, String] = Map([])
  for id, spec in self.config.exporters {
    if self.config.export_policies.get(id) is Some(policy) &&
      policy.ca_file is Some(path) {
      let valid = try {
        guard @fs.kind(path, follow_symlink=false) == Regular &&
          @fs.file_size(path) <= 4194304L else {
          false
        }
        let pem = @fs.read_file(path).text()
        pem.contains("-----BEGIN CERTIFICATE-----") &&
        pem.contains("-----END CERTIFICATE-----") &&
        !pem.contains("PRIVATE KEY")
      } catch {
        _ => false
      }
      if !valid {
        raise @component.Configuration(
          "expected readable PEM CA bundle (regular file up to 4 MiB): " + id,
        )
      }
    }
    let file = match spec {
      File(path) => Some((path, 1, 0))
      RotatingFile(path~, max_files~, max_bytes~) =>
        Some((path, max_files, max_bytes))
      _ => None
    }
    if file is Some((path, count, limit)) {
      for i in 0..<count {
        let path = @config.file_path(path + (if i == 0 { "" } else { ".\{i}" }))
        let pieces = path.split("/").map(s => s.to_owned()).collect()
        let name = pieces.pop().unwrap()
        let joined = pieces.join("/")
        let parent_path = if joined.is_empty() || joined.has_suffix(":") {
          joined + "/"
        } else {
          joined
        }
        let parent = @fs.realpath(parent_path) catch {
          _ =>
            raise @component.Configuration(
              "exporter parent directory unavailable: " + id,
            )
        }
        let kind = Some(@fs.kind(path, follow_symlink=false)) catch {
          @os_error.OSError(_) as err if err.is_ENOENT() => None
          _ =>
            raise @component.Configuration(
              "exporter output metadata unavailable: " + id,
            )
        }
        if kind is Some(kind) {
          if kind != Regular {
            raise @component.Configuration(
              "exporter output must be a regular non-symlink file: " + id,
            )
          }
          if limit > 0 {
            let size = @fs.file_size(path) catch {
              _ =>
                raise @component.Configuration(
                  "exporter output metadata unavailable: " + id,
                )
            }
            if size > limit.to_int64() {
              raise @component.Configuration(
                "existing exporter file exceeds rotation limit: " + id,
              )
            }
          }
          @exporter.validate_file_permissions(path) catch {
            _ =>
              raise @component.Configuration(
                "exporter file must be private with exactly one hard link: " +
                id,
              )
          }
        }
        let canonical = @config.file_path(
          parent +
          (if parent.has_suffix("/") || parent.has_suffix("\\") {
            ""
          } else {
            "/"
          }) +
          name,
        )
        if paths.contains(canonical) {
          raise @component.Configuration(
            "exporter files or rotation archives overlap: " + id,
          )
        }
        paths[canonical] = id
      }
    }
  }
}
