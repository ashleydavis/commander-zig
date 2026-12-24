//
// The less common option settings: hidden from help, a default described in words, choices, an
// environment variable, a preset with a parser, conflicts and implied values. It is the Zig port
// of the commander.js example options-extra.js. Output lines longer than this file allows are
// wrapped below; the program prints each on one line.
//
//   $ options_extra --help
//   Usage: options_extra [options]
//
//   Options:
//     -t, --timeout <delay>  timeout in seconds (default: one minute)
//     -d, --drink <size>     drink cup size (choices: "small", "medium", "large")
//     -p, --port <number>    port number (env: PORT)
//     --donate [amount]      optional donation in dollars (preset: "20")
//     --disable-server       disables the server
//     --free-drink           small drink included free
//     -h, --help             display help for command
//
//   $ options_extra --drink huge
//   error: option '-d, --drink <size>' argument 'huge' is invalid. Allowed choices are small,
//   medium, large.
//
//   $ options_extra --free-drink
//   Options:  { timeout: 60, freeDrink: true, drink: 'small' }
//
//   $ PORT=80 options_extra
//   Options:  { timeout: 60, port: '80' }
//
//   $ options_extra --donate
//   Options:  { timeout: 60, donate: 20 }
//
//   $ options_extra --donate 30.50
//   Options:  { timeout: 60, donate: 30.5 }
//
//   $ options_extra --donate abc
//   Options:  { timeout: 60, donate: NaN }
//
//   $ options_extra --disable-server --port 8000
//   error: option '--disable-server' cannot be used with option '-p, --port <number>'
//

const std = @import("std");
const commander = @import("commander");
const option_env = @import("option_env.zig");

const assert = std.debug.assert;

//
// Declares the options, parses the command line with the process environment and prints the
// option values. Exits with the code commander chose when the parse stops for help or an error.
//
pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const argv = try init.minimal.args.toSlice(init.arena.allocator());

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    var stderr_buffer: [4096]u8 = undefined;
    var stderr_writer = std.Io.File.stderr().writer(init.io, &stderr_buffer);

    var program: commander.Command = .{};
    defer program.deinit(gpa);

    program.output = .{
        .out = &stdout_writer.interface,
        .err = &stderr_writer.interface,
    };
    _ = program
        .option(gpa, "-s, --secret", "", .{
            .hidden = true,
        })
        .option(gpa, "-t, --timeout <delay>", "timeout in seconds", .{
            .default = .{
                .integer = 60,
            },
            .default_description = "one minute",
        })
        .option(gpa, "-d, --drink <size>", "drink cup size", .{
            .choices = &.{ "small", "medium", "large" },
        })
        .option(gpa, "-p, --port <number>", "port number", .{
            .env = "PORT",
        })
        .option(gpa, "--donate [amount]", "optional donation in dollars", .{
            .preset = .{
                .string = "20",
            },
            .parser = commander.parsers.float,
        })
        .option(gpa, "--disable-server", "disables the server", .{
            .conflicts = &.{"port"},
        })
        .option(gpa, "--free-drink", "small drink included free ", .{
            .implies = &.{
                .{
                    .name = "drink",
                    .value = .{
                        .string = "small",
                    },
                },
            },
        });

    option_env.read_option_env_values(&program, init.environ_map);
    _ = try program.parse(gpa, init.io, argv, .{});

    const stdout = &stdout_writer.interface;
    try stdout.writeAll("Options:  ");
    try write_js_options(stdout, program.opts());
    try stdout.writeByte('\n');
    try stdout.flush();
}

//
// Writes the option values the way `console.log` shows the object commander.js `opts()` returns,
// such as `{ timeout: 60, port: '80' }`, so the output matches the commander.js example.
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
        try write_js_value(writer, entry.value_ptr.*);
        index += 1;
    }
    try writer.writeAll(" }");
    assert(index == values.count());
}

//
// Writes one value the way `console.log` shows a JavaScript value: text in single quotes, and
// numbers and booleans as they are. This program's options hold text, numbers and booleans.
//
pub fn write_js_value(writer: *std.Io.Writer, value: commander.Value) std.Io.Writer.Error!void {
    switch (value) {
        .boolean => |boolean| {
            if (boolean) {
                try writer.writeAll("true");
            } else {
                try writer.writeAll("false");
            }
        },
        .string => |text| {
            try writer.print("'{s}'", .{text});
        },
        .integer => |integer| {
            try writer.print("{d}", .{integer});
        },
        .float => |float| {
            //
            // `console.log` shows negative zero as `-0`, where `String()` gives `0`.
            //
            if (float == 0) {
                if (std.math.signbit(float)) {
                    return writer.writeAll("-0");
                }
            }
            try commander.write_number_text(writer, float);
        },
        .list => unreachable,
    }
}

test {
    _ = @import("options_extra.test.zig");
}
