//
// Tests the coverage check: each function on small Cobertura reports written in the test, and
// `main` in a forked child, since `main` writes to the standard output, which the test runner
// uses for its messages to the build runner.
//

const std = @import("std");
const builtin = @import("builtin");
const coverage_check = @import("coverage_check.zig");

const linux = std.os.linux;
const testing = std.testing;

//
// A report as kcov writes it, with the project root as its one source. The second `<line>` of
// `src/parse.zig` is line 4 again, once without and once with a hit, as kcov lists a line with
// more than one block of machine code.
//
const complete_report =
    \\<?xml version="1.0" ?>
    \\<coverage line-rate="1.000">
    \\    <sources>
    \\        <source>/project/</source>
    \\    </sources>
    \\    <packages>
    \\        <package name="">
    \\            <classes>
    \\                <class name="parse_zig__1" filename="src/parse.zig" line-rate="1.000">
    \\                    <lines>
    \\                        <line number="3" hits="1"/>
    \\                        <line number="4" hits="0"/>
    \\                        <line number="4" hits="2"/>
    \\                    </lines>
    \\                </class>
    \\                <class name="pizza_zig__2" filename="examples/pizza.zig" line-rate="1.000">
    \\                    <lines>
    \\                        <line number="9" hits="5"/>
    \\                    </lines>
    \\                </class>
    \\            </classes>
    \\        </package>
    \\    </packages>
    \\</coverage>
    \\
;

//
// A report with two sources, one under the project root and one outside it, whose file names
// are relative to the source under the root. Line 7 of `src/main.zig` is listed twice and never
// run, and line 2 of `examples/split.zig` is not run.
//
const incomplete_report =
    \\<coverage>
    \\    <sources>
    \\        <source>/elsewhere/</source>
    \\        <source>/project/</source>
    \\    </sources>
    \\    <packages>
    \\        <class name="main_zig__1" filename="src/main.zig">
    \\            <line number="6" hits="1"/>
    \\            <line number="7" hits="0"/>
    \\            <line number="7" hits="0"/>
    \\        </class>
    \\        <class name="split_zig__2" filename="examples/split.zig">
    \\            <line number="1" hits="1"/>
    \\            <line number="2" hits="0"/>
    \\        </class>
    \\    </packages>
    \\</coverage>
    \\
;

//
// The layout of the reports above: the project at `/project`, counting `src` and `examples`.
//
const project_layout: coverage_check.ReportLayout = .{
    .project_root = "/project",
    .counted_directories = &.{
        "src",
        "examples",
    },
};

//
// Goal: a complete report gives one state per line, run when any entry for it has a hit, with
// the path relative to the project root and the directory that holds it.
// Method: read `complete_report`, whose line 4 is listed twice, and check every state.
//
test "read_report_lines keeps one state per line, run when any entry has a hit" {
    var report_lines = try coverage_check.read_report_lines(
        testing.allocator,
        complete_report,
        project_layout,
    );
    defer coverage_check.free_report_lines(testing.allocator, &report_lines);

    try testing.expectEqual(@as(usize, 3), report_lines.count());
    try testing.expectEqualStrings("src/parse.zig:3", report_lines.keys()[0]);
    try testing.expectEqualStrings("src/parse.zig:4", report_lines.keys()[1]);
    try testing.expectEqualStrings("examples/pizza.zig:9", report_lines.keys()[2]);
    try testing.expectEqual(coverage_check.LineState{
        .directory_index = 0,
        .is_run = true,
    }, report_lines.values()[1]);
    try testing.expectEqual(coverage_check.LineState{
        .directory_index = 1,
        .is_run = true,
    }, report_lines.values()[2]);
}

//
// Goal: with two sources, file names resolve against the source under the project root, and a
// line listed twice with no hit stays not run.
// Method: read `incomplete_report` and check the keys and the states of the lines not run.
//
test "read_report_lines resolves file names against the source under the project root" {
    var report_lines = try coverage_check.read_report_lines(
        testing.allocator,
        incomplete_report,
        project_layout,
    );
    defer coverage_check.free_report_lines(testing.allocator, &report_lines);

    try testing.expectEqual(@as(usize, 4), report_lines.count());
    try testing.expectEqualStrings("src/main.zig:7", report_lines.keys()[1]);
    try testing.expect(!report_lines.values()[1].is_run);
    try testing.expectEqualStrings("examples/split.zig:2", report_lines.keys()[3]);
    try testing.expect(!report_lines.values()[3].is_run);
    try testing.expectEqual(@as(u32, 1), report_lines.values()[3].directory_index);
}

//
// Goal: reports this cannot read fail with an error that names the problem.
// Method: read reports with a line before any class, a number that is not one, a file outside
// the counted directories and a source with no end tag.
//
test "read_report_lines fails on a report it cannot read" {
    try testing.expectError(error.LineOutsideClass, coverage_check.read_report_lines(
        testing.allocator,
        "<line number=\"1\" hits=\"1\"/>\n",
        project_layout,
    ));
    try testing.expectError(error.InvalidCharacter, coverage_check.read_report_lines(
        testing.allocator,
        "<source>/project/</source>\n<class filename=\"src/a.zig\">\n" ++
            "<line number=\"one\" hits=\"1\"/>\n",
        project_layout,
    ));
    try testing.expectError(
        error.FileOutsideCountedDirectories,
        coverage_check.read_report_lines(
            testing.allocator,
            "<source>/project/</source>\n<class filename=\"build.zig\">\n",
            project_layout,
        ),
    );
    try testing.expectError(error.MissingEndTag, coverage_check.read_report_lines(
        testing.allocator,
        "<source>/project/\n",
        project_layout,
    ));
}

//
// Goal: `read_report_lines` frees everything it allocated when an allocation fails.
// Method: fail each allocation in turn with `checkAllAllocationFailures`.
//
test "read_report_lines frees what it allocated when an allocation fails" {
    try testing.checkAllAllocationFailures(
        testing.allocator,
        read_and_free_report_lines,
        .{incomplete_report},
    );
}

//
// Reads `report_text` with `project_layout` and frees the result, for
// `checkAllAllocationFailures`.
//
fn read_and_free_report_lines(gpa: std.mem.Allocator, report_text: []const u8) !void {
    var report_lines = try coverage_check.read_report_lines(gpa, report_text, project_layout);
    coverage_check.free_report_lines(gpa, &report_lines);
}

//
// Goal: a line seen again is marked run when the new entry has a hit, and kept otherwise.
// Method: add line 5 with no hit, again with no hit, then with a hit, checking its state.
//
test "add_report_line marks a line run when any entry has a hit" {
    var report_lines: coverage_check.ReportLines = .empty;
    defer coverage_check.free_report_lines(testing.allocator, &report_lines);

    const report_line: coverage_check.ReportLine = .{
        .file_path = "src/a.zig",
        .line_number = 5,
        .hit_count = 0,
        .directory_index = 0,
    };
    try coverage_check.add_report_line(testing.allocator, &report_lines, report_line);
    try coverage_check.add_report_line(testing.allocator, &report_lines, report_line);
    try testing.expectEqual(@as(usize, 1), report_lines.count());
    try testing.expect(!report_lines.get("src/a.zig:5").?.is_run);

    var report_line_run = report_line;
    report_line_run.hit_count = 3;
    try coverage_check.add_report_line(testing.allocator, &report_lines, report_line_run);
    try testing.expectEqual(@as(usize, 1), report_lines.count());
    try testing.expect(report_lines.get("src/a.zig:5").?.is_run);
}

//
// Goal: `add_report_line` frees the key it made when the map cannot grow.
// Method: fail each allocation in turn with `checkAllAllocationFailures`.
//
test "add_report_line frees its key when an allocation fails" {
    try testing.checkAllAllocationFailures(testing.allocator, add_one_report_line, .{});
}

//
// Adds one line to an empty map and frees it, for `checkAllAllocationFailures`.
//
fn add_one_report_line(gpa: std.mem.Allocator) !void {
    var report_lines: coverage_check.ReportLines = .empty;
    defer coverage_check.free_report_lines(gpa, &report_lines);

    try coverage_check.add_report_line(gpa, &report_lines, .{
        .file_path = "src/a.zig",
        .line_number = 1,
        .hit_count = 1,
        .directory_index = 0,
    });
}

//
// Goal: `free_report_lines` frees every key and the map, so the test allocator sees no leak.
// Method: add two lines and free the map.
//
test "free_report_lines frees every key" {
    var report_lines: coverage_check.ReportLines = .empty;
    for ([_]u32{
        1,
        2,
    }) |line_number| {
        try coverage_check.add_report_line(testing.allocator, &report_lines, .{
            .file_path = "src/a.zig",
            .line_number = line_number,
            .hit_count = 0,
            .directory_index = 0,
        });
    }
    try testing.expectEqual(@as(usize, 2), report_lines.count());
    coverage_check.free_report_lines(testing.allocator, &report_lines);
}

//
// Goal: a file name maps to the first source under the project root that puts it in a counted
// directory; a source outside the root or beside it is skipped.
// Method: map file names against sources of each kind and check the path and directory.
//
test "project_path maps a file name to a path under the project root" {
    const sources = [_][]const u8{
        "/elsewhere/src/",
        "/project-old/",
        "/project/",
        "/project/examples/",
    };
    const in_root = try coverage_check.project_path(
        testing.allocator,
        project_layout,
        &sources,
        "src/parse.zig",
    );
    defer testing.allocator.free(in_root.path);

    try testing.expectEqualStrings("src/parse.zig", in_root.path);
    try testing.expectEqual(@as(u32, 0), in_root.directory_index);

    const in_examples = try coverage_check.project_path(
        testing.allocator,
        project_layout,
        &sources,
        "pizza.zig",
    );
    defer testing.allocator.free(in_examples.path);

    try testing.expectEqualStrings("examples/pizza.zig", in_examples.path);
    try testing.expectEqual(@as(u32, 1), in_examples.directory_index);

    try testing.expectError(
        error.FileOutsideCountedDirectories,
        coverage_check.project_path(testing.allocator, project_layout, sources[0..3], "build.zig"),
    );
}

//
// Goal: `project_path` frees each path it tried when an allocation fails.
// Method: fail each allocation in turn with `checkAllAllocationFailures`.
//
test "project_path frees what it allocated when an allocation fails" {
    try testing.checkAllAllocationFailures(testing.allocator, map_and_free_project_path, .{});
}

//
// Maps a file name that only the second source puts in a counted directory, then frees the
// path, for `checkAllAllocationFailures`.
//
fn map_and_free_project_path(gpa: std.mem.Allocator) !void {
    const project_file = try coverage_check.project_path(gpa, project_layout, &.{
        "/project/",
        "/project/src/",
    }, "parse.zig");
    gpa.free(project_file.path);
}

//
// Goal: a path is in a counted directory only when it starts with the directory and a slash.
// Method: check paths inside, beside and equal to a counted directory.
//
test "counted_directory_index finds the directory that holds a path" {
    const directories = project_layout.counted_directories;
    try testing.expectEqual(@as(?u32, 0), coverage_check.counted_directory_index(
        "src/a.zig",
        directories,
    ));
    try testing.expectEqual(@as(?u32, 1), coverage_check.counted_directory_index(
        "examples/b/c.zig",
        directories,
    ));
    try testing.expectEqual(@as(?u32, null), coverage_check.counted_directory_index(
        "srcs/a.zig",
        directories,
    ));
    try testing.expectEqual(@as(?u32, null), coverage_check.counted_directory_index(
        "src",
        directories,
    ));
}

//
// Goal: an attribute's value is read from a start tag, and a missing or unclosed one fails.
// Method: read attributes present, absent, unclosed and with a name that ends another's.
//
test "attribute_value reads an attribute of a start tag" {
    const element = "<line number=\"12\" hits=\"0\"/>";
    try testing.expectEqualStrings("12", try coverage_check.attribute_value(element, "number"));
    try testing.expectEqualStrings("0", try coverage_check.attribute_value(element, "hits"));
    try testing.expectError(
        error.MissingAttribute,
        coverage_check.attribute_value(element, "filename"),
    );
    try testing.expectError(
        error.MissingAttribute,
        coverage_check.attribute_value("<line number=\"12", "number"),
    );
    try testing.expectError(
        error.MissingAttribute,
        coverage_check.attribute_value("<class xfilename=\"a.zig\">", "filename"),
    );
}

//
// Goal: an element's text is read, and an element with no end tag fails.
// Method: read a source with text, an empty source and an unclosed source.
//
test "element_text reads the text of an element on one line" {
    try testing.expectEqualStrings(
        "/project/",
        try coverage_check.element_text("<source>/project/</source>", "source"),
    );
    try testing.expectEqualStrings(
        "",
        try coverage_check.element_text("<source></source>", "source"),
    );
    try testing.expectError(
        error.MissingEndTag,
        coverage_check.element_text("<source>/project/", "source"),
    );
}

//
// Goal: the totals of each directory are printed, then each line not run and the report path,
// and the result is false when a line is not run.
// Method: print the lines of `incomplete_report` and compare the whole output.
//
test "print_coverage lists each line no test runs" {
    var report_lines = try coverage_check.read_report_lines(
        testing.allocator,
        incomplete_report,
        project_layout,
    );
    defer coverage_check.free_report_lines(testing.allocator, &report_lines);

    var output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer output.deinit();

    const is_complete = try coverage_check.print_coverage(
        &output.writer,
        &report_lines,
        project_layout.counted_directories,
        "/coverage/merged/kcov-merged/index.html",
    );
    try testing.expect(!is_complete);
    try testing.expectEqualStrings(
        \\Lines of src/ run by the unit tests: 1 of 2.
        \\Lines of examples/ run by the unit tests: 1 of 2.
        \\Lines no test runs:
        \\  src/main.zig:7
        \\  examples/split.zig:2
        \\Report: /coverage/merged/kcov-merged/index.html
        \\
    , output.written());
}

//
// Goal: a report whose lines are all run prints the totals and the report path and returns true.
// Method: print the lines of `complete_report` and compare the whole output.
//
test "print_coverage returns true when every line is run" {
    var report_lines = try coverage_check.read_report_lines(
        testing.allocator,
        complete_report,
        project_layout,
    );
    defer coverage_check.free_report_lines(testing.allocator, &report_lines);

    var output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer output.deinit();

    const is_complete = try coverage_check.print_coverage(
        &output.writer,
        &report_lines,
        project_layout.counted_directories,
        "index.html",
    );
    try testing.expect(is_complete);
    try testing.expectEqualStrings(
        \\Lines of src/ run by the unit tests: 2 of 2.
        \\Lines of examples/ run by the unit tests: 1 of 1.
        \\Report: index.html
        \\
    , output.written());
}

//
// Goal: a report with no lines fails, since kcov then counted no code.
// Method: print an empty map and check the result and the last line of the output.
//
test "print_coverage fails a report with no lines" {
    var report_lines: coverage_check.ReportLines = .empty;
    var output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer output.deinit();

    const is_complete = try coverage_check.print_coverage(
        &output.writer,
        &report_lines,
        project_layout.counted_directories,
        "index.html",
    );
    try testing.expect(!is_complete);
    try testing.expect(std.mem.endsWith(
        u8,
        output.written(),
        "Report: index.html\nThe report lists no lines, so kcov counted no code.\n",
    ));
}

//
// A coverage directory under the test's temporary directory, with `report_text` as its merged
// report.
//
const CoverageDirectory = struct {
    //
    // The temporary directory, removed by `cleanup`.
    //
    tmp_dir: testing.TmpDir,

    //
    // The coverage directory's path relative to the working directory.
    //
    path: []const u8,

    //
    // Removes the temporary directory and frees `path`.
    //
    fn cleanup(coverage_directory: *CoverageDirectory) void {
        testing.allocator.free(coverage_directory.path);
        coverage_directory.tmp_dir.cleanup();
    }
};

//
// Makes a coverage directory whose merged report holds `report_text`, as kcov leaves it.
//
fn make_coverage_directory(report_text: []const u8) !CoverageDirectory {
    var tmp_dir = testing.tmpDir(.{});
    errdefer tmp_dir.cleanup();

    try tmp_dir.dir.createDirPath(testing.io, "merged/kcov-merged");
    try tmp_dir.dir.writeFile(testing.io, .{
        .sub_path = "merged/kcov-merged/cobertura.xml",
        .data = report_text,
    });
    return .{
        .tmp_dir = tmp_dir,
        .path = try std.fmt.allocPrint(testing.allocator, ".zig-cache/tmp/{s}", .{
            tmp_dir.sub_path,
        }),
    };
}

//
// Runs `check_coverage` with `arguments` and returns the exit code and the output, which the
// caller frees.
//
fn run_check_coverage(arguments: []const []const u8, output: *std.Io.Writer.Allocating) !u8 {
    return coverage_check.check_coverage(
        testing.allocator,
        testing.io,
        arguments,
        &output.writer,
    );
}

//
// Goal: a coverage directory whose report has every line run gives 0, one with a line not run
// gives 1, and both print the report path under the coverage directory.
// Method: write each report to a temporary coverage directory and check the result.
//
test "check_coverage returns 0 only when every line is run" {
    var complete_directory = try make_coverage_directory(complete_report);
    defer complete_directory.cleanup();

    var complete_output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer complete_output.deinit();

    try testing.expectEqual(@as(u8, 0), try run_check_coverage(&.{
        "/project",
        complete_directory.path,
        "src",
        "examples",
    }, &complete_output));
    try testing.expect(std.mem.endsWith(
        u8,
        complete_output.written(),
        "/merged/kcov-merged/index.html\n",
    ));

    var incomplete_directory = try make_coverage_directory(incomplete_report);
    defer incomplete_directory.cleanup();

    var incomplete_output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer incomplete_output.deinit();

    try testing.expectEqual(@as(u8, 1), try run_check_coverage(&.{
        "/project",
        incomplete_directory.path,
        "src",
        "examples",
    }, &incomplete_output));
    try testing.expect(
        std.mem.indexOf(u8, incomplete_output.written(), "  src/main.zig:7\n") != null,
    );
}

//
// Goal: too few arguments, a missing report and a report this cannot read each give 1 and a
// message.
// Method: run the check on each and compare the output.
//
test "check_coverage reports arguments and reports it cannot use" {
    var usage_output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer usage_output.deinit();

    try testing.expectEqual(@as(u8, 1), try run_check_coverage(&.{
        "/project",
        "coverage",
    }, &usage_output));
    try testing.expectEqualStrings(
        "Usage: coverage_check <project-root> <coverage-directory> <counted-directory>...\n",
        usage_output.written(),
    );

    var missing_output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer missing_output.deinit();

    try testing.expectEqual(@as(u8, 1), try run_check_coverage(&.{
        "/project",
        "no-such-directory",
        "src",
    }, &missing_output));
    try testing.expectEqualStrings(
        "Could not read the kcov report no-such-directory/merged/kcov-merged/cobertura.xml: " ++
            "FileNotFound.\n",
        missing_output.written(),
    );

    var outside_directory = try make_coverage_directory(complete_report);
    defer outside_directory.cleanup();

    var outside_output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer outside_output.deinit();

    try testing.expectEqual(@as(u8, 1), try run_check_coverage(&.{
        "/project",
        outside_directory.path,
        "src",
    }, &outside_output));
    try testing.expect(std.mem.endsWith(
        u8,
        outside_output.written(),
        "cobertura.xml: FileOutsideCountedDirectories.\n",
    ));
}

//
// Goal: `check_coverage` frees everything it allocated when an allocation fails, and returns
// the failure instead of reporting it as a report it cannot read.
// Method: fail each allocation in turn with `checkAllAllocationFailures`.
//
test "check_coverage frees what it allocated when an allocation fails" {
    var coverage_directory = try make_coverage_directory(incomplete_report);
    defer coverage_directory.cleanup();

    try testing.checkAllAllocationFailures(
        testing.allocator,
        check_coverage_discarding_output,
        .{coverage_directory.path},
    );
}

//
// Runs `check_coverage` on `coverage_path` with the output discarded, for
// `checkAllAllocationFailures`.
//
fn check_coverage_discarding_output(gpa: std.mem.Allocator, coverage_path: []const u8) !void {
    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const exit_code = try coverage_check.check_coverage(gpa, testing.io, &.{
        "/project",
        coverage_path,
        "src",
        "examples",
    }, &discarding.writer);
    try testing.expectEqual(@as(u8, 1), exit_code);
}

//
// Goal: `main` passes its arguments to the check, writes the result to the standard output and
// exits with the check's code.
// Method: run `main` in a forked child with its standard output sent to a pipe, on a coverage
// directory whose report has a line not run, and check the output and the exit code.
//
test "main prints the check and exits with its code" {
    if (builtin.os.tag != .linux) {
        return error.SkipZigTest;
    }
    var coverage_directory = try make_coverage_directory(incomplete_report);
    defer coverage_directory.cleanup();

    const coverage_path = try testing.allocator.dupeZ(u8, coverage_directory.path);
    defer testing.allocator.free(coverage_path);

    const arguments = [_][*:0]const u8{
        "coverage_check",
        "/project",
        coverage_path,
        "src",
        "examples",
    };
    var pipe: [2]i32 = undefined;
    try testing.expectEqual(linux.E.SUCCESS, linux.errno(linux.pipe2(&pipe, .{
        .CLOEXEC = true,
    })));
    const fork_result = linux.fork();
    if (fork_result == 0) {
        run_main_child(&arguments, pipe);
    }
    close_pipe_end(pipe[1]);
    defer close_pipe_end(pipe[0]);

    try testing.expectEqual(linux.E.SUCCESS, linux.errno(fork_result));

    var output: std.ArrayList(u8) = .empty;
    defer output.deinit(testing.allocator);

    var buffer: [4096]u8 = undefined;
    var byte_count = try std.posix.read(pipe[0], &buffer);
    while (byte_count > 0) {
        try output.appendSlice(testing.allocator, buffer[0..byte_count]);
        byte_count = try std.posix.read(pipe[0], &buffer);
    }
    var status: u32 = 0;
    try testing.expectEqual(linux.E.SUCCESS, linux.errno(linux.waitpid(
        @intCast(fork_result),
        &status,
        0,
    )));
    try testing.expect(linux.W.IFEXITED(status));
    try testing.expectEqual(@as(u32, 1), linux.W.EXITSTATUS(status));
    try testing.expect(std.mem.startsWith(
        u8,
        output.items,
        "Lines of src/ run by the unit tests: 1 of 2.\n",
    ));
    try testing.expect(std.mem.indexOf(u8, output.items, "  examples/split.zig:2\n") != null);
}

//
// Runs in the forked child: sends the standard output to the pipe, builds the
// `std.process.Init` the start code would give `main` for `arguments`, calls `main` and exits
// with its code. It exits with 100 when `main` fails and 101 when it leaks.
//
fn run_main_child(arguments: []const [*:0]const u8, pipe: [2]i32) noreturn {
    const dup2_error = linux.errno(linux.dup2(pipe[1], linux.STDOUT_FILENO));
    if (dup2_error != .SUCCESS) {
        std.debug.print("The child could not send its output to the pipe: {s}.\n", .{
            @tagName(dup2_error),
        });
        std.process.exit(100);
    }
    var debug_allocator: std.heap.DebugAllocator(.{}) = .init;
    const gpa = debug_allocator.allocator();
    var exit_code: u8 = 100;
    {
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();

        var environ_map: std.process.Environ.Map = .init(gpa);
        defer environ_map.deinit();

        var threaded: std.Io.Threaded = .init(gpa, .{
            .argv0 = .init(.{
                .vector = arguments,
            }),
            .environ = .empty,
        });
        defer threaded.deinit();

        const main_result = coverage_check.main(.{
            .minimal = .{
                .args = .{
                    .vector = arguments,
                },
                .environ = .empty,
            },
            .arena = &arena,
            .gpa = gpa,
            .io = threaded.io(),
            .environ_map = &environ_map,
            .preopens = .empty,
        });
        if (main_result) |code| {
            exit_code = code;
        } else |err| {
            std.debug.print("The coverage check failed with {s}.\n", .{@errorName(err)});
        }
    }
    if (debug_allocator.deinit() == .leak) {
        std.process.exit(101);
    }
    std.process.exit(exit_code);
}

//
// Closes one end of the test's pipe. A close that fails means the file was wrong, which is a bug
// in the test, so it is an assertion.
//
fn close_pipe_end(pipe_end: i32) void {
    std.debug.assert(linux.errno(linux.close(pipe_end)) == .SUCCESS);
}
