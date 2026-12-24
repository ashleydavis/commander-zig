//
// Reads the environment variables of an example's options, as commander.js reads them in the
// parse. commander-zig reads no environment, so the examples with environment variables read them
// here and give each option the value of its variable in `env_value`.
//

const std = @import("std");
const commander = @import("commander");

//
// Sets `env_value` on every option of `command` and of the commands under it that has an
// environment variable, to that variable's value in `environ_map`, or null when it is not set.
// The values borrow from `environ_map`, which must outlive the parse.
//
pub fn read_option_env_values(
    command: *commander.Command,
    environ_map: *const std.process.Environ.Map,
) void {
    for (command.options.items) |each_option| {
        if (each_option.env_var) |env_var| {
            each_option.env_value = environ_map.get(env_var);
        }
    }
    for (command.commands.items) |subcommand| {
        read_option_env_values(subcommand, environ_map);
    }
}

test {
    _ = @import("option_env.test.zig");
}
