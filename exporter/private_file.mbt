// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
priv suberror UnsafeFilePermissions

///|
#cfg(not(platform="windows"))
extern "C" fn is_private_regular_fd(fd : Int32) -> Int32 = "moontelemetry_private_file_fd"

///|
#cfg(not(platform="windows"))
fn ensure_private(file : @fs.File) -> Unit raise {
  if file.kind() == Regular && is_private_regular_fd(file.fd()) != 1 {
    raise UnsafeFilePermissions
  }
}

///|
#cfg(platform="windows")
fn ensure_private(_file : @fs.File) -> Unit {
  // File ACLs are inherited from the administrator-controlled parent.
}

///|
#cfg(not(platform="windows"))
pub async fn validate_file_permissions(path : String) -> Unit {
  let file = @fs.open(path, mode=ReadOnly, sync=NoSync)
  defer file.close()
  ensure_private(file)
}

///|
#cfg(platform="windows")
#warnings("-unused_async")
pub async fn validate_file_permissions(_path : String) -> Unit {
  // File ACLs are inherited from the administrator-controlled parent.
}

///|
async fn append_private(path : String, bytes : Bytes) -> Unit {
  let file = @fs.open(
    path,
    mode=WriteOnly,
    create_mode=OpenOrCreate,
    append=true,
    permission=0o600,
    sync=Data,
  )
  defer file.close()
  ensure_private(file)
  file.write(bytes)
}
