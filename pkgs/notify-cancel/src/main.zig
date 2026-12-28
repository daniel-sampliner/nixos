// SPDX-FileCopyrightText: 2025, 2026 Daniel Sampliner <samplinerD@gmail.com>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

const std = @import("std");
const builtin = @import("builtin");

const config = @import("config");
const scoped = @import("logger").logger;
const sd_bus = @import("sd_bus");
const sd_notify = @import("sd_notify");

pub const std_options: std.Options = .{
    .log_level = if (config.log_level) |ll| @fromBackingInt(@intCast(ll)) else std.log.default_level,
    .logFn = switch (builtin.is_test) {
        true => std.log.defaultLog,
        false => switch (builtin.mode) {
            .debug => std.log.defaultLog,
            .fast => syslogFn,
            .safe => syslogFn,
            .small => syslogFn,
        },
    },
};

/// Print log in syslog(3) format. Adapated from std.log.defaultLog.
pub fn syslogFn(
    comptime level: std.log.Level,
    comptime scope: @EnumLiteral(),
    comptime format: []const u8,
    args: anytype,
) void {
    const io = std.Options.debug_io;
    const prev = io.swapCancelProtection(.blocked);
    defer _ = io.swapCancelProtection(prev);

    var buffer: [64]u8 = undefined;
    const stderr = std.debug.lockStderr(&buffer).terminal();
    defer std.debug.unlockStderr();

    return syslogFnFileTerminal(level, scope, format, args, stderr) catch {};
}

/// Adapted from std.log.defaultLogFileTerminal.
pub fn syslogFnFileTerminal(
    comptime level: std.log.Level,
    comptime scope: @EnumLiteral(),
    comptime format: []const u8,
    args: anytype,
    t: std.Io.Terminal,
) std.Io.Writer.Error!void {
    try t.writer.writeAll(switch (level) {
        .err => "<3>",
        .warn => "<4>",
        .info => "<6>",
        .debug => "<7>",
    });
    if (scope != .default) try t.writer.print("({t})", .{scope});
    try t.writer.writeAll(": ");
    try t.writer.print(format ++ "\n", args);
}

test {
    std.testing.log_level = if (config.log_level) |ll| @fromBackingInt(@intCast(ll)) else .warn;
    std.testing.refAllDecls(@This());
}

pub fn main(init: std.process.Init) !void {
    const logger = scoped(.default);
    const allocator = std.heap.c_allocator;

    const dbus_addr = blk: {
        const env = "DBUS_SESSION_BUS_ADDRESS";
        const msg = "{s} env var not set";
        const addr = init.minimal.environ.getPosix(env) orelse {
            logger.err(msg, .{env});
            return error.DBusMissingEnvVar;
        };
        if (addr.len < 1) {
            logger.err(msg, .{env});
            return error.DBusMissingEnvVar;
        }
        break :blk addr;
    };

    var monitor = sd_bus.Bus{};
    try monitor.init(.monitor, dbus_addr);
    defer monitor.free();

    try sd_notify.notify(false, "READY=1");

    var call_cookies = std.AutoHashMap(u64, void).init(allocator);
    defer call_cookies.deinit();

    while (true) {
        errdefer if (config.use_debugger) @breakpoint();

        var message = sd_bus.Message{};
        defer message.free();

        const more = try monitor.process(&message);
        if (!message.isNull()) {
            switch (try message.getType()) {
                .method_call => handleCall(
                    &message,
                    &call_cookies,
                    config.app_filter,
                ) catch |err| logger.err("{}", .{err}),

                .method_return => handleReturn(
                    &message,
                    &call_cookies,
                    dbus_addr,
                ) catch |err| {
                    logger.err("{}", .{err});
                    switch (err) {
                        error.DBusCallFailed => return err,
                        else => {},
                    }
                },

                else => {},
            }
        }

        if (more) {
            continue;
        }

        try monitor.wait(std.math.maxInt(u64));
    }
}

fn handleCall(
    message: *sd_bus.Message,
    cookies: *std.AutoHashMap(u64, void),
    app: []const u8,
) !void {
    const logger = scoped(.handleCall);
    const cookie = try message.getCookie();
    const nullptr = @as(isize, 0);

    var app_buf: [*:0]u8 = undefined;
    var subject_buf: [*:0]u8 = undefined;
    var body_buf: [*:0]u8 = undefined;

    try message.read(
        "susss",
        .{
            &app_buf,
            nullptr,
            nullptr,
            &subject_buf,
            &body_buf,
        },
    );

    if (!std.mem.eql(u8, std.mem.span(app_buf), app)) {
        return;
    }

    var should_close = false;

    try message.skip("as");
    try message.enterContainer('a', "{sv}");
    while (!try message.atEnd(false)) {
        try message.enterContainer('e', "sv");

        const key = try message.readString();
        if (!std.mem.eql(u8, key, "x-kde-origin-name")) {
            try message.skip("v");
            try message.exitContainer();
            continue;
        }

        var origin: [*:0]u8 = undefined;
        try message.read("v", .{ "s", &origin });
        should_close = std.mem.startsWith(u8, std.mem.span(origin), " ");
        try message.exitContainer();
    }
    try message.exitContainer();

    if (!should_close) {
        return;
    }

    logger.debug(
        "cookie: {d}, app: {s}, subject: \"{f}\", body: \"{f}\"",
        .{
            cookie,
            app_buf,
            std.ascii.hexEscape(std.mem.span(subject_buf), .lower),
            std.ascii.hexEscape(std.mem.span(body_buf), .lower),
        },
    );

    try cookies.put(cookie, {});
    if (builtin.mode == .debug) {
        var iter = cookies.keyIterator();
        while (iter.next()) |k| {
            logger.debug("cookie: {d}", .{k.*});
        }
    }
}

fn handleReturn(
    message: *sd_bus.Message,
    cookies: *std.AutoHashMap(u64, void),
    dbus_addr: [:0]const u8,
) !void {
    const logger = scoped(.handleReturn);
    const reply_cookie = try message.getReplyCookie();
    if (builtin.mode == .debug) {
        var iter = cookies.keyIterator();
        while (iter.next()) |k| {
            logger.debug("cookie: {d}", .{k.*});
        }
    }

    if (!cookies.remove(reply_cookie)) {
        return;
    }
    const id = try message.readUint();
    logger.debug("reply_cookie: {d}, id: {d}", .{ reply_cookie, id });

    var bus = sd_bus.Bus{};
    try bus.init(.client, dbus_addr);
    defer bus.free();

    try bus.callMethod(
        "org.freedesktop.Notifications",
        "/org/freedesktop/Notifications",
        "org.freedesktop.Notifications",
        "CloseNotification",
        null,
        "u",
        .{id},
    );
}
