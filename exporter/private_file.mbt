// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
priv suberror UnsafeFilePermissions

///|
#cfg(not(platform="windows"))
extern "C" fn is_private_regular_fd(fd : Int32) -> Int32 = "moontelemetry_private_file_fd"

///|
priv suberror UnsafeFileLinks

///|
priv suberror UnsafeFileSlot

///|
#cfg(not(platform="windows"))
extern "C" fn has_single_link(fd : @types.Fd) -> Int32 = "moontelemetry_single_link_fd"

///|
#cfg(platform="windows")
extern "C" fn has_single_link(fd : @types.Fd) -> Int32 = "moontelemetry_single_link_handle"

///|
#cfg(not(platform="windows"))
fn ensure_private(file : @fs.File) -> Unit raise {
  if is_private_regular_fd(file.fd()) != 1 {
    raise UnsafeFilePermissions
  }
}

///|
#cfg(platform="windows")
fn ensure_private(_file : @fs.File) -> Unit {
  // File ACLs are inherited from the administrator-controlled parent.
}

///|
fn ensure_link_count(file : @fs.File) -> Unit raise {
  // Fail closed if the platform cannot establish a single link.
  if has_single_link(file.fd()) != 1 {
    raise UnsafeFileLinks
  }
}

///|
async fn file_slot_exists(path : String) -> Bool {
  let kind = @fs.kind(path, follow_symlink=false) catch {
    @os_error.OSError(_) as err if err.is_ENOENT() => return false
    err => raise err
  }
  if kind != Regular {
    raise UnsafeFileSlot
  }
  true
}

///|
pub async fn validate_file_permissions(path : String) -> Unit {
  // Check the directory entry without following links, including dangling ones.
  guard file_slot_exists(path) else { raise UnsafeFileSlot }
  let file = @fs.open(path, mode=ReadOnly, sync=NoSync)
  defer file.close()
  guard file.kind() == Regular else { raise UnsafeFileSlot }
  ensure_private(file)
  ensure_link_count(file)
}

///|
async fn append_private(
  path : String,
  bytes : Bytes,
  regular_only~ : Bool = false,
) -> Unit {
  if regular_only {
    // Reject unsafe directory entries without an extra file open; check the
    // actual opened handle below before any write.
    ignore(file_slot_exists(path))
  }
  let file = @fs.open(
    path,
    mode=WriteOnly,
    create_mode=OpenOrCreate,
    append=true,
    permission=0o600,
    sync=Data,
  )
  defer file.close()
  if file.kind() == Regular {
    ensure_private(file)
    ensure_link_count(file)
  } else if regular_only {
    raise UnsafeFileSlot
  }
  // The low-level File constructor can still report real I/O failures for
  // special devices; configured rotating destinations require regular files.
  file.write(bytes)
}
