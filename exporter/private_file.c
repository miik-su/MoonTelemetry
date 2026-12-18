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
#endif
