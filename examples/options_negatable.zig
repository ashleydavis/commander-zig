//
// Negatable boolean options: a long name that starts with `no-` makes the option true by default
// and false when given. It is the Zig port of the commander.js example options-negatable.js.
//
//   $ options_negatable
//   You ordered a pizza with sauce and mozzarella cheese
//
//   $ options_negatable --no-sauce
//   You ordered a pizza with no sauce and mozzarella cheese
//
//   $ options_negatable --cheese=blue
//   You ordered a pizza with sauce and blue cheese
//
//   $ options_negatable --no-sauce --no-cheese
//   You ordered a pizza with no sauce and no cheese
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the options, parses the command line and prints the order. Exits with the code
// commander chose when the parse stops for help or an error.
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
        .option(gpa, "--no-sauce", "Remove sauce", .{})
        .option(gpa, "--cheese <flavour>", "cheese flavour", .{
            .default = .{
                .string = "mozzarella",
            },
        })
        .option(gpa, "--no-cheese", "plain with no cheese", .{});

    _ = try program.parse(gpa, init.io, argv, .{});

    //
    // `--no-sauce` alone makes `sauce` true by default; the default of `--cheese` makes `cheese`
    // a flavour, which `--no-cheese` replaces with false.
    //
    const sauce = program.get_option_value("sauce").?;
    const cheese = program.get_option_value("cheese").?;
    assert(sauce == .boolean);
    var sauce_text: []const u8 = "no sauce";
    if (sauce.boolean) {
        sauce_text = "sauce";
    }
    const stdout = &stdout_writer.interface;
    try stdout.print("You ordered a pizza with {s} and ", .{sauce_text});
    switch (cheese) {
        .string => |flavour| {
            try stdout.print("{s} cheese\n", .{flavour});
        },
        else => {
            assert(cheese == .boolean);
            assert(!cheese.boolean);
            try stdout.writeAll("no cheese\n");
        },
    }
    try stdout.flush();
}

test {
    _ = @import("options_negatable.test.zig");
}
