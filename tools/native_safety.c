// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

extern int32_t moontelemetry_private_file_fd(int32_t);
extern int32_t moontelemetry_single_link_fd(int32_t);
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
  char path[] = "/tmp/moontelemetry-native-safety-XXXXXX";
  int file = mkstemp(path);
  assert(file >= 0);
  char linked[sizeof(path) + 5];
  assert(snprintf(linked, sizeof(linked), "%s.link", path) > 0);
  assert(moontelemetry_single_link_fd(file) == 1);
  assert(link(path, linked) == 0);
  assert(moontelemetry_single_link_fd(file) == 0);
  assert(unlink(linked) == 0);
  assert(moontelemetry_single_link_fd(file) == 1);
  assert(unlink(path) == 0);
  assert(moontelemetry_single_link_fd(file) == 0);
  assert(close(file) == 0);
  assert(moontelemetry_single_link_fd(-1) == 0);
  assert(moontelemetry_current_rss() > 0);
  return 0;
}
