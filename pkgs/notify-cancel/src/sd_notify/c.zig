// SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

pub extern fn sd_notify(
    unset_environment: c_int,
    state: [*:0]const u8,
) c_int;
