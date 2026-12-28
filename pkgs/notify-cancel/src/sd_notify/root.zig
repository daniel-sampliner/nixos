// SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

const std = @import("std");
const config = @import("config");
const scoped = @import("logger").logger;
const c = @import("c.zig");

test {
    std.testing.log_level = if (config.log_level) |ll| @fromBackingInt(@intCast(ll)) else .warn;
    std.testing.refAllDecls(@This());
}

pub fn notify(unset_environment: bool, state: [:0]const u8) !void {
    const logger = scoped(.sd_notify);
    const r = c.sd_notify(@intFromBool(unset_environment), state.ptr);
    if (r < 0) {
        logger.err("sd_notify failed: {f}", .{fmtSdRetCode(r)});
        return error.SdNotifyFailed;
    }
}

fn fmtSdRetCode(rc: c_int) std.fmt.Alt(SdRetCode, SdRetCode.format) {
    return .{ .data = .{ .rc = rc } };
}

const SdRetCode = union {
    rc: c_int,

    pub fn format(sd: SdRetCode, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        const s = blk: {
            const E = std.posix.E;
            const e = std.enums.fromInt(E, -sd.rc) orelse break :blk "UNKNOWN";
            break :blk std.enums.tagName(E, e) orelse "UNKNOWN";
        };
        try writer.print("{s}", .{s});
    }
};
