// SPDX-FileCopyrightText: 2026 MoonTelemetry contributors
// SPDX-License-Identifier: Apache-2.0

///|
pub extend Signal with Eq::{equal, not_equal}

///|
pub extend Signal with @debug.Debug::{to_repr}

///|
pub extend DataError with @debug.Debug::{to_repr}
