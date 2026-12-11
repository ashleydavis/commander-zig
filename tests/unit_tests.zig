//
// The root of the unit tests of the code under tests/ that runs a function or a program's `main`
// in a forked child. Zig runs only the tests of a test binary's root module, so this code, which
// the library and example tests import as modules, has a test binary of its own.
//

test {
    _ = @import("forked_process.zig");
    _ = @import("forked_main.zig");
}
