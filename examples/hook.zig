//
// Hooks that run at points in the parse: before and after an action, and before a subcommand is
// parsed. It is the Zig port of the commander.js example hook.js.
//
//   $ hook start
//   Starting server.js on port 8080
//
//   $ hook --trace start --port 9000 test.js
//   >>>>
//   About to call action handler for subcommand: start
//   arguments: [ 'test.js' ]
//   options: { port: '9000' }
//   <<<<
//   Starting test.js on port 9000
//
//   $ hook --profile start --delay 1
//   Starting server.js on port 8080
//   command duration: 1.000s
//
//   $ hook --env=production.env start
//   Reading production.env...
//   About to call subcommand: start
//   Starting server.js on port 80
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// What the hooks and the action of this program read and change. It is passed as their context,
// because hooks and actions get only the commands involved.
//
pub const HookState = struct {
    //
    // The I/O implementation, for reading the clock and for sleeping.
    //
    io: std.Io,

    //
    // The process environment. The `--env` hook sets `PORT` in it before `start` is parsed, and
    // the parse reads `PORT` from it, so the change reaches the `--port` option.
    //
    environ_map: *std.process.Environ.Map,

    //
    // When the action started, set by the `--profile` hook before the action.
    //
    profile_start: ?std.Io.Timestamp = null,
};

//
// Declares the program options with their hooks and the `start` subcommand, parses the command
// line with the process environment and runs `start`. Exits with the code commander chose when the
// parse stops for help or an error.
//
pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const argv = try init.minimal.args.toSlice(init.arena.allocator());

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    var stderr_buffer: [4096]u8 = undefined;
    var stderr_writer = std.Io.File.stderr().writer(init.io, &stderr_buffer);

    var state: HookState = .{
        .io = init.io,
        .environ_map = init.environ_map,
    };

    var program: commander.Command = .{};
    defer program.deinit(gpa);

    program.output = .{
        .out = &stdout_writer.interface,
        .err = &stderr_writer.interface,
    };

    _ = program
        .option(gpa, "--profile", "show how long command takes", .{})
        .hook(gpa, .pre_action, .{
            .context = &state,
            .hook_fn = profile_pre_action,
        })
        .hook(gpa, .post_action, .{
            .context = &state,
            .hook_fn = profile_post_action,
        });

    _ = program
        .option(gpa, "--trace", "display trace statements for commands", .{})
        .hook(gpa, .pre_action, .{
            .hook_fn = trace_pre_action,
        });

    _ = program
        .option(gpa, "--env <filename>", "specify environment file", .{})
        .hook(gpa, .pre_subcommand, .{
            .context = &state,
            .hook_fn = env_pre_subcommand,
        });

    _ = program.command(gpa, "start", .{})
        .argument(gpa, "[script]", "script name", .{
            .default = .{
                .string = "server.js",
            },
        })
        .option(gpa, "-d, --delay <seconds>", "how long to delay before starting", .{})
        .option(gpa, "-p, --port <number>", "port number", .{
            .default = .{
                .integer = 8080,
            },
            .env = "PORT",
        })
        .action(.{
            .context = &state,
            .action_fn = start_action,
        });

    _ = try program.parse(gpa, argv, .{
        .environ_map = init.environ_map,
    });
}

//
// Before the action, records the time when `--profile` is given, so `profile_post_action` can
// print how long the action took.
//
pub fn profile_pre_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    this_command: *commander.Command,
    action_command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(this_command.parent == null);
    assert(action_command.parent == this_command);
    const state: *HookState = @ptrCast(@alignCast(context.?));
    if (this_command.get_option_value("profile") != null) {
        state.profile_start = std.Io.Timestamp.now(state.io, .awake);
    }
}

//
// After the action, prints how long it took when `--profile` is given, in the format of the
// JavaScript `console.timeEnd`: seconds from one second up, otherwise milliseconds.
//
pub fn profile_post_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    this_command: *commander.Command,
    action_command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(this_command.parent == null);
    assert(action_command.parent == this_command);
    const state: *HookState = @ptrCast(@alignCast(context.?));
    if (this_command.get_option_value("profile") == null) {
        return;
    }
    const start = state.profile_start.?;
    const duration = start.untilNow(state.io, .awake);
    const nanoseconds: f64 = @floatFromInt(duration.toNanoseconds());
    const milliseconds = nanoseconds / std.time.ns_per_ms;
    const writer = this_command.output.out.?;
    if (milliseconds < std.time.ms_per_s) {
        try writer.print("command duration: {d:.3}ms\n", .{milliseconds});
    } else {
        try writer.print("command duration: {d:.3}s\n", .{milliseconds / std.time.ms_per_s});
    }
    try writer.flush();
}

//
// Before the action, prints the subcommand's name, arguments and options when `--trace` is given.
//
pub fn trace_pre_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    this_command: *commander.Command,
    action_command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(action_command.parent == this_command);
    if (this_command.get_option_value("trace") == null) {
        return;
    }
    const writer = this_command.output.out.?;
    try writer.writeAll(">>>>\n");
    try writer.print(
        "About to call action handler for subcommand: {s}\n",
        .{action_command.get_name()},
    );
    try writer.writeAll("arguments: ");
    try write_js_strings(writer, action_command.args.items);
    try writer.writeAll("\noptions: ");
    try write_js_options(writer, action_command.opts());
    try writer.writeAll("\n<<<<\n");
    try writer.flush();
}

//
// Before a subcommand is parsed, when `--env` is given, sets `PORT` to 80 as if read from the
// environment file, so the subcommand's `--port` option picks it up.
//
pub fn env_pre_subcommand(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    this_command: *commander.Command,
    subcommand: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(subcommand.parent == this_command);
    const state: *HookState = @ptrCast(@alignCast(context.?));
    const env_file = this_command.get_option_value("env") orelse {
        return;
    };
    const writer = this_command.output.out.?;
    try writer.print("Reading {s}...\n", .{env_file.string});
    try state.environ_map.put("PORT", "80");
    try writer.print("About to call subcommand: {s}\n", .{subcommand.get_name()});
    try writer.flush();
}

//
// Runs `start`: waits for `--delay` seconds, then prints the script and port it would start.
// A delay that is not a whole number counts as no delay, as the JavaScript `setTimeout` treats
// `NaN`.
//
pub fn start_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(command.processed_args.items.len == 1);
    const state: *HookState = @ptrCast(@alignCast(context.?));
    if (command.get_option_value("delay")) |delay| {
        const seconds = std.fmt.parseInt(i64, delay.string, 10) catch 0;
        try state.io.sleep(std.Io.Duration.fromSeconds(seconds), .awake);
    }
    const script = command.processed_args.items[0].?.string;
    const writer = command.output.out.?;
    try writer.print("Starting {s} on port ", .{script});
    switch (command.get_option_value("port").?) {
        .integer => |port| {
            try writer.print("{d}\n", .{port});
        },
        .string => |port| {
            try writer.print("{s}\n", .{port});
        },
        else => unreachable,
    }
    try writer.flush();
}

//
// Writes the option values the way `console.log` shows the object commander.js `opts()` returns,
// such as `{ port: '9000' }`, so the output matches the commander.js example.
//
pub fn write_js_options(
    writer: *std.Io.Writer,
    values: *const commander.OptionValueMap,
) std.Io.Writer.Error!void {
    if (values.count() == 0) {
        return writer.writeAll("{}");
    }
    try writer.writeAll("{ ");
    var iterator = values.iterator();
    var index: usize = 0;
    while (iterator.next()) |entry| {
        if (index > 0) {
            try writer.writeAll(", ");
        }
        try writer.print("{s}: ", .{entry.key_ptr.*});
        switch (entry.value_ptr.*) {
            .string => |text| {
                try writer.print("'{s}'", .{text});
            },
            .integer => |integer| {
                try writer.print("{d}", .{integer});
            },
            else => unreachable,
        }
        index += 1;
    }
    try writer.writeAll(" }");
    assert(index == values.count());
}

//
// Writes a list of strings the way `console.log` shows a JavaScript array of strings, such as
// `[ 'test.js' ]`, or `[]` when it is empty.
//
pub fn write_js_strings(
    writer: *std.Io.Writer,
    items: []const []const u8,
) std.Io.Writer.Error!void {
    if (items.len == 0) {
        return writer.writeAll("[]");
    }
    try writer.writeAll("[ ");
    for (items, 0..) |item, index| {
        if (index > 0) {
            try writer.writeAll(", ");
        }
        try writer.print("'{s}'", .{item});
    }
    try writer.writeAll(" ]");
}

test {
    _ = @import("hook.test.zig");
}
