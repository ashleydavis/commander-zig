//
// Tests for option_env.zig. Each test builds its own environment map, so the tests never read or
// change the process environment.
//

const std = @import("std");
const commander = @import("commander");
const option_env = @import("option_env.zig");

const testing = std.testing;

//
// Goal: an option of the program and one of a subcommand get the value of their variable, an
// option whose variable is not set gets null, and an option without a variable is left alone.
// Method: declare the options, read an environment holding two of the variables, and check each
// option's `env_value`.
//
test "read_option_env_values reads the variables of every command" {
    const gpa = testing.allocator;
    var environ_map: std.process.Environ.Map = .init(gpa);
    defer environ_map.deinit();

    try environ_map.put("PORT", "9001");
    try environ_map.put("SIZE", "small");

    var program: commander.Command = .{};
    defer program.deinit(gpa);

    _ = program.option(gpa, "-p, --port <number>", "port", .{
        .env = "PORT",
    });
    _ = program.option(gpa, "-c, --colour", "colour", .{
        .env = "COLOUR",
    });
    _ = program.option(gpa, "-q, --quiet", "quiet", .{});
    const sub = program.command(gpa, "sub", .{});
    _ = sub.option(gpa, "-s, --size <type>", "size", .{
        .env = "SIZE",
    });
    try program.check_definition();

    program.find_option("--quiet").?.env_value = "kept";
    option_env.read_option_env_values(&program, &environ_map);
    try testing.expectEqualStrings("9001", program.find_option("--port").?.env_value.?);
    try testing.expect(program.find_option("--colour").?.env_value == null);
    try testing.expectEqualStrings("kept", program.find_option("--quiet").?.env_value.?);
    try testing.expectEqualStrings("small", sub.find_option("--size").?.env_value.?);
}
