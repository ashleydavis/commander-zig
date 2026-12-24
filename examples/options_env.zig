//
// Options that read their value from an environment variable when they are not on the command
// line. It is the Zig port of the commander.js example options-env.js. Output lines longer than
// this file allows are wrapped below; the program prints each on one line.
//
//   $ options_env --help
//   Usage: options_env [options]
//
//   Options:
//     -p, --port <number>  specify port number (default: 80, env: PORT)
//     -c, --colour         turn on colour output (env: COLOUR)
//     -C, --no-colour      turn off colour output (env: NO_COLOUR)
//     -s, --size <type>    specify size of drink (choices: "small", "medium",
//                          "large", env: SIZE)
//     -h, --help           display help for command
//
//   $ options_env
//   { port: 80 }
//
//   $ PORT=9001 options_env
//   { port: '9001' }
//
//   $ PORT=9001 options_env --port 123
//   { port: '123' }
//
//   $ COLOUR= options_env
//   { port: 80, colour: true }
//
//   $ COLOUR= options_env --no-colour
//   { port: 80, colour: false }
//
//   $ NO_COLOUR= options_env
//   { port: 80, colour: false }
//
//   $ NO_COLOUR= options_env --colour
//   { port: 80, colour: true }
//
//   $ SIZE=small options_env
//   { port: 80, size: 'small' }
//
//   $ SIZE=enormous options_env
//   error: option '-s, --size <type>' value 'enormous' from env 'SIZE' is invalid. Allowed
//   choices are small, medium, large.
//
//   $ SIZE=enormous options_env --size=large
//   { port: 80, size: 'large' }
//

const std = @import("std");
const commander = @import("commander");
const option_env = @import("option_env.zig");

const assert = std.debug.assert;

//
// Declares the options with their environment variables, parses the command line with the
// process environment and prints the option values. Exits with the code commander chose when the
// parse stops for help or an error.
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
    _ = program.option(gpa, "-p, --port <number>", "specify port number", .{
        .default = .{
            .integer = 80,
        },
        .env = "PORT",
    });
    _ = program.option(gpa, "-c, --colour", "turn on colour output", .{
        .env = "COLOUR",
    });
    _ = program.option(gpa, "-C, --no-colour", "turn off colour output", .{
        .env = "NO_COLOUR",
    });
    _ = program.option(gpa, "-s, --size <type>", "specify size of drink", .{
        .choices = &.{ "small", "medium", "large" },
        .env = "SIZE",
    });

    option_env.read_option_env_values(&program, init.environ_map);
    _ = try program.parse(gpa, init.io, argv, .{});

    const stdout = &stdout_writer.interface;
    try write_js_options(stdout, program.opts());
    try stdout.writeByte('\n');
    try stdout.flush();
}

//
// Writes the option values the way `console.log` shows the object commander.js `opts()` returns,
// such as `{ port: 80, size: 'small' }`, so the output matches the commander.js example.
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
            try writer.print("{d}", .{float});
        },
        .list => unreachable,
    }
}

test {
    _ = @import("options_env.test.zig");
}
