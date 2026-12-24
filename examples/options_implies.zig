//
// Options that set other options when they are used, unless the user gave those options too. It
// is the Zig port of the commander.js example options-implies.js.
//
//   $ options_implies
//   { logLevel: 'info' }
//
//   $ options_implies --quiet
//   { logLevel: 'off', quiet: true }
//
//   $ options_implies --log-level=warning --quiet
//   { logLevel: 'warning', quiet: true }
//
//   $ options_implies --cheese=cheddar
//   { logLevel: 'info', cheese: 'cheddar', dairy: true }
//
//   $ options_implies --no-cheese
//   { logLevel: 'info', cheese: false, dairy: false }
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the options with the values they imply, parses the command line and prints the option
// values. Exits with the code commander chose when the parse stops for help or an error.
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
        .option(gpa, "--quiet", "", .{
            .implies = &.{
                .{
                    .name = "logLevel",
                    .value = .{
                        .string = "off",
                    },
                },
            },
        })
        .option(gpa, "--log-level <level>", "", .{
            .choices = &.{ "info", "warning", "error", "off" },
            .default = .{
                .string = "info",
            },
        })
        .option(gpa, "-c, --cheese <type>", "Add the specified type of cheese", .{
            .implies = &.{
                .{
                    .name = "dairy",
                    .value = .{
                        .boolean = true,
                    },
                },
            },
        })
        .option(gpa, "--no-cheese", "You do not want any cheese", .{
            .implies = &.{
                .{
                    .name = "dairy",
                    .value = .{
                        .boolean = false,
                    },
                },
            },
        })
        .option(gpa, "--dairy", "May contain dairy", .{});

    _ = try program.parse(gpa, init.io, argv, .{});

    const stdout = &stdout_writer.interface;
    try write_js_options(stdout, program.opts());
    try stdout.writeByte('\n');
    try stdout.flush();
}

//
// Writes the option values the way `console.log` shows the object commander.js `opts()` returns,
// such as `{ logLevel: 'off', quiet: true }`, so the output matches the commander.js example.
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
// booleans as they are. This program's options hold only text and booleans.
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
        else => unreachable,
    }
}

test {
    _ = @import("options_implies.test.zig");
}
