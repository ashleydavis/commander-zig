//
// Runs a program's `main` in a forked child, with a `std.process.Init` built from the arguments
// and environment variables a test gives, and checks what it writes and the code it ends with.
// The example tests use it to run each example as the command lines in its header comment do,
// whether the example returns from `main` or its parse ends the process.
//

const std = @import("std");
const forked_process = @import("forked_process.zig");

const Allocator = std.mem.Allocator;
const assert = std.debug.assert;
const testing = std.testing;

//
// One environment variable the program sees.
//
pub const EnvironmentVariable = struct {
    //
    // The variable's name, such as `PORT`.
    //
    name: []const u8,

    //
    // The variable's value, which may be empty.
    //
    value: []const u8,
};

//
// The command line and environment `main` is run with, and what it must write and exit with.
//
pub const MainRun = struct {
    //
    // The program's argument list: the program path, then the user's arguments.
    //
    args: []const [*:0]const u8,

    //
    // The environment variables the program sees in `init.environ_map`.
    //
    environment: []const EnvironmentVariable = &.{},

    //
    // The index of the allocation through `init.gpa` that fails with `error.OutOfMemory`, for a
    // test that `main` frees what it allocated when an allocation fails, or null for none to fail.
    //
    allocation_failure_index: ?usize = null,

    //
    // The code the program must exit with.
    //
    exit_code: u8 = 0,

    //
    // Everything the program must write to the standard output.
    //
    stdout: []const u8 = "",

    //
    // Everything the program must write to the error output.
    //
    stderr: []const u8 = "",
};

//
// Runs `main_fn` in a forked child with `main_run.args` and `main_run.environment`, and fails
// the test unless the child writes `main_run.stdout` and `main_run.stderr` and exits with
// `main_run.exit_code`. A `main` that returns must free everything it allocated, or the child
// fails with `error.MemoryLeaked`.
//
pub fn expect_main_run(comptime main_fn: anytype, main_run: *const MainRun) !void {
    const gpa = testing.allocator;
    const forked_run = try run_main_forked(gpa, main_fn, main_run);
    defer forked_process.free_forked_run(gpa, &forked_run);

    try testing.expectEqualStrings(main_run.stdout, forked_run.stdout);
    try testing.expectEqualStrings(main_run.stderr, forked_run.stderr);
    try testing.expectEqual(
        std.process.Child.Term{ .exited = main_run.exit_code },
        forked_run.term,
    );
}

//
// Runs `main_fn` in a forked child with `main_run.args` and `main_run.environment`, and returns
// how the child ended and what it wrote, for a test whose output varies from run to run, such as
// a duration. The caller frees the run's `stdout` and `stderr` with `gpa`.
//
pub fn run_main_forked(
    gpa: Allocator,
    comptime main_fn: anytype,
    main_run: *const MainRun,
) !forked_process.ForkedRun {
    assert(main_run.args.len > 0);
    return forked_process.run_forked(gpa, main_run, MainChild(main_fn).run);
}

//
// Runs `main_fn` in a forked child with `args`, with the allocation at `allocation_failure_index`
// through `init.gpa` failing, and fails the test unless `main` returns `error.OutOfMemory` having
// freed everything it allocated: the child then names the error on its error output and exits
// with `child_error_exit_code`. A leak makes the child fail with `error.MemoryLeaked` instead.
//
pub fn expect_main_allocation_failure(
    comptime main_fn: anytype,
    args: []const [*:0]const u8,
    allocation_failure_index: usize,
) !void {
    const gpa = testing.allocator;
    const forked_run = try run_main_forked(gpa, main_fn, &.{
        .args = args,
        .allocation_failure_index = allocation_failure_index,
    });
    defer forked_process.free_forked_run(gpa, &forked_run);

    try testing.expectEqualStrings("", forked_run.stdout);
    try testing.expectEqualStrings(
        "The forked child failed with OutOfMemory.\n",
        forked_run.stderr,
    );
    try testing.expectEqual(
        std.process.Child.Term{ .exited = forked_process.child_error_exit_code },
        forked_run.term,
    );
}

//
// The most allocations `expect_main_allocation_failures` fails in turn. It bounds the loop; a
// `main` that allocates more than this fails the test.
//
const allocation_failure_count_max: usize = 10000;

//
// Runs `main_fn` in a forked child once for each allocation through `init.gpa`, failing that
// allocation, as `std.testing.checkAllAllocationFailures` does in one process. Each run must
// return `error.OutOfMemory` having freed what it allocated. The first run in which no allocation
// fails must then write and exit as `main_run` says.
//
pub fn expect_main_allocation_failures(comptime main_fn: anytype, main_run: *const MainRun) !void {
    const gpa = testing.allocator;
    const out_of_memory_text = "The forked child failed with OutOfMemory.\n";
    var failing_run = main_run.*;
    var index: usize = 0;
    while (index < allocation_failure_count_max) {
        failing_run.allocation_failure_index = index;
        const forked_run = try run_main_forked(gpa, main_fn, &failing_run);
        defer forked_process.free_forked_run(gpa, &forked_run);

        const is_out_of_memory = std.mem.endsWith(u8, forked_run.stderr, out_of_memory_text);
        if (!is_out_of_memory) {
            try testing.expectEqualStrings(main_run.stdout, forked_run.stdout);
            try testing.expectEqualStrings(main_run.stderr, forked_run.stderr);
            try testing.expectEqual(
                std.process.Child.Term{ .exited = main_run.exit_code },
                forked_run.term,
            );
            return;
        }
        try testing.expectEqual(
            std.process.Child.Term{ .exited = forked_process.child_error_exit_code },
            forked_run.term,
        );
        index += 1;
    }
    return error.TooManyAllocations;
}

//
// Runs `child_fn` with `context` in a forked child and fails the test unless the child panics
// with a message that contains `panic_message`, such as `reached unreachable code`. An example
// test uses it to check that a function stops on a value its program never gives it.
//
pub fn expect_child_panic(
    context: anytype,
    comptime child_fn: fn (@TypeOf(context)) anyerror!void,
    panic_message: []const u8,
) !void {
    const gpa = testing.allocator;
    const forked_run = try forked_process.run_forked(gpa, context, child_fn);
    defer forked_process.free_forked_run(gpa, &forked_run);

    try testing.expectEqual(std.process.Child.Term{ .signal = .ABRT }, forked_run.term);
    try testing.expect(std.mem.indexOf(u8, forked_run.stderr, panic_message) != null);
}

//
// Returns the type whose `run` calls `main_fn` in the forked child. `run_forked` takes a child
// function of one argument, and `main_fn` is known only at compile time, so it is bound here.
//
pub fn MainChild(comptime main_fn: anytype) type {
    return struct {
        //
        // Builds the `std.process.Init` for `main_run` and calls `main_fn` with it. The
        // allocator checks for leaks once `main_fn` returns, with or without an error, and
        // everything built here is freed. A leak wins over the error `main_fn` returned.
        //
        pub fn run(main_run: *const MainRun) anyerror!void {
            var debug_allocator: std.heap.DebugAllocator(.{}) = .init;
            const main_result = run_main(debug_allocator.allocator(), main_fn, main_run);
            if (debug_allocator.deinit() == .leak) {
                return error.MemoryLeaked;
            }
            return main_result;
        }
    };
}

//
// Builds a `std.process.Init` as the start code does for a program, from `main_run.args` and
// `main_run.environment`, and calls `main_fn` with it. `std.process.Init` holds an arena, which
// is why this makes one. With `main_run.allocation_failure_index` set, `init.gpa` fails that
// allocation; the arena, the environment and the I/O use `gpa` directly.
//
pub fn run_main(gpa: Allocator, comptime main_fn: anytype, main_run: *const MainRun) !void {
    var failing_allocator: std.testing.FailingAllocator = .init(gpa, .{
        .fail_index = main_run.allocation_failure_index orelse std.math.maxInt(usize),
    });

    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();

    var environ_map: std.process.Environ.Map = .init(gpa);
    defer environ_map.deinit();

    for (main_run.environment) |environment_variable| {
        try environ_map.put(environment_variable.name, environment_variable.value);
    }

    var threaded: std.Io.Threaded = .init(gpa, .{
        .argv0 = .init(.{
            .vector = main_run.args,
        }),
        .environ = .empty,
    });
    defer threaded.deinit();

    try main_fn(.{
        .minimal = .{
            .args = .{
                .vector = main_run.args,
            },
            .environ = .empty,
        },
        .arena = &arena,
        .gpa = failing_allocator.allocator(),
        .io = threaded.io(),
        .environ_map = &environ_map,
        .preopens = .empty,
    });
}

test {
    _ = @import("forked_main.test.zig");
}
