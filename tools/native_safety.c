// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

extern int32_t moontelemetry_private_file_fd(int32_t);
extern int64_t moontelemetry_current_rss(void);

int main(void) {
  FILE *fp = tmpfile();
  assert(fp);
  int fd = fileno(fp);
  assert(fchmod(fd, 0600) == 0);
  assert(moontelemetry_private_file_fd(fd) == 1);
  assert(fchmod(fd, 0640) == 0);
  assert(moontelemetry_private_file_fd(fd) == 0);
  assert(fclose(fp) == 0);
  assert(moontelemetry_private_file_fd(-1) == 0);
  assert(moontelemetry_current_rss() > 0);
  return 0;
}
