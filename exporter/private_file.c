// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

#include <moonbit.h>
#include <stdint.h>

#ifndef _WIN32
#include <sys/stat.h>

MOONBIT_FFI_EXPORT int32_t moontelemetry_private_file_fd(int32_t fd) {
  struct stat info;
  if (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode)) return 0;
  return (info.st_mode & (S_IRWXG | S_IRWXO)) == 0;
}

MOONBIT_FFI_EXPORT int32_t moontelemetry_single_link_fd(int32_t fd) {
  struct stat info;
  if (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode)) return 0;
  return info.st_nlink == 1;
}
#else
#include <windows.h>

MOONBIT_FFI_EXPORT int32_t moontelemetry_single_link_handle(void *fd) {
  BY_HANDLE_FILE_INFORMATION info;
  if (GetFileType((HANDLE)fd) != FILE_TYPE_DISK ||
      !GetFileInformationByHandle((HANDLE)fd, &info)) return 0;
  return !(info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) &&
      info.nNumberOfLinks == 1;
}
#endif
