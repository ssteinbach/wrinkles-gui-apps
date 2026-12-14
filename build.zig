//! Build script for the wrinkles GUI apps (visualizers and debuggers built on
//! wrinkles + Studiola-Zig)

const std = @import("std");
/// Studiola-Zig's build.zig, for its runtime-library install helper
const studiola_build = @import("studiola");

/// build options for the wrinkles-gui-apps project
pub const Options = struct {
    optimize: std.builtin.OptimizeMode,
    target: std.Build.ResolvedTarget,

    /// select which tests to run
    test_filter: ?[]const u8 = null,

    // common build steps to attach artifacts to

    /// unit test step
    test_step: *std.Build.Step,
    /// documentation generation step
    all_docs_step: *std.Build.Step,
    /// code check step (for zls)
    all_check_step: *std.Build.Step,

    /// Studiola-Zig's own dependencies, resolved with the same arguments
    /// so there is one build of each (see Studiola-Zig/build.zig)
    meshulalab: *std.Build.Dependency,
    labgl: *std.Build.Dependency,
};

/// Returns the result of running `git rev-parse HEAD`
pub fn rev_HEAD(
    allocator: std.mem.Allocator,
    io: std.Io,
) ![]const u8
{
    const max = 1024 ;
    const dirg = try std.Io.Dir.cwd().openDir(io, ".git", .{});

    const head_file = std.mem.trim(
        u8,
        try dirg.readFileAlloc(
            io,
            "HEAD",
            allocator,
            .limited(max),
        ),
        "\n",
    );

    // trim spaces and newlines out of returned string
    return std.mem.trim(
        u8,
        try dirg.readFileAlloc(
            io,
            head_file[5..],
            allocator,
            .limited(max),
        ),
        "\n",
    );
}

/// build a GUI executable that uses Studiola-Zig
pub fn executable(
    b: *std.Build,
    comptime name: []const u8,
    comptime description: []const u8,
    comptime main_file_name: []const u8,
    options: Options,
    module_deps: []const std.Build.Module.Import,
) !void
{
    if (options.target.result.cpu.arch.isWasm())
    {
        @panic("wasm builds of the gui apps are not currently supported");
    }

    const exe = b.addExecutable(
        .{
            .name = name,
            .root_module = b.createModule(
                .{
                    .root_source_file = b.path(main_file_name),
                    .target = options.target,
                    .optimize = options.optimize,
                },
            ),
        },
    );

    for (module_deps)
        |mod|
    {
        exe.root_module.addImport(mod.name, mod.module);
    }

    // options for exposing the content directory and build hash
    {
        const exe_options = b.addOptions();
        exe.root_module.addOptions(
            "exe_build_options",
            exe_options,
        );
    }

    exe.lto = .none;

    // install the shared libraries Studiola loads and rpath to them
    studiola_build.install_runtime_libraries(
        b,
        exe,
        options.meshulalab,
        options.labgl,
    );

    // run and install the executable
    {
        // an install step specifically for the executable
        const install_exe_step = b.addInstallArtifact(
            exe,
            .{},
        );
        var install_step = b.step(
            "install-" ++ name,
            "Install " ++ name ++ ": " ++ description,
        );
        install_step.dependOn(&install_exe_step.step);
        b.getInstallStep().dependOn(install_step);

        // a run step specifically for the executable
        var run_step = b.step(
            "run-" ++ name,
            "Run " ++ name ++ ": " ++ description,
        );
        var run_cmd = b.addRunArtifact(exe);
        run_step.dependOn(&run_cmd.step);

        // pass commandline arguments to the executable
        // zig build blah-run -- arg1 arg2 etc
        run_cmd.addPassthruArgs();
    }

    // docs
    {
        const install_docs = b.addInstallDirectory(
            .{
                .source_dir = exe.getEmittedDocs(),
                .install_dir = .prefix,
                .install_subdir = "docs",
            },
        );

        const docs_step = b.step(
            "docs_exe_" ++ name,
            (
                  "Copy documentation artifacts to prefix path for "
                  ++ name
            ),
        );
        docs_step.dependOn(&install_docs.step);
    }

    // zls check
    {
        options.all_check_step.dependOn(&exe.step);
    }
}

/// options for module_with_tests_and_artifact
pub const CreateModuleOptions = struct {
    b: *std.Build,
    options: Options,
    /// file path to root source file
    fpath: []const u8,
    deps: []const std.Build.Module.Import = &.{},
};

/// build a submodule w/ unit tests, docs, and the check step (for zls)
pub fn module_with_tests_and_artifact(
    comptime name: []const u8,
    opts: CreateModuleOptions,
) *std.Build.Module
{
    const mod = opts.b.addModule(
        name,
        .{
            .root_source_file = opts.b.path(opts.fpath),
            .imports = opts.deps,
            .optimize = opts.options.optimize,
            .target = opts.options.target,
        },
    );

    // unit tests for the module
    const mod_unit_tests = unit_tests:
    {
        const mod_unit_tests = opts.b.addTest(
            .{
                .name = "test-" ++ name,
                .root_module = mod,
                .filters = &.{
                    opts.options.test_filter orelse &.{},
                },
            },
        );

        // test runner step
        const run_unit_tests = opts.b.addRunArtifact(mod_unit_tests);

        const mod_test_step = opts.b.step(
            "test-" ++ name,
            "Run unit tests for " ++ name,
        );
        mod_test_step.dependOn(&run_unit_tests.step);
        opts.options.test_step.dependOn(mod_test_step);

        // also install the test binary for lldb needs
        const install_test_bin = opts.b.addInstallArtifact(
            mod_unit_tests,
            .{},
        );

        // always install the tests
        opts.options.test_step.dependOn(&install_test_bin.step);

        break :unit_tests mod_unit_tests;
    };

    // docs
    {
        const install_docs = opts.b.addInstallDirectory(
            .{
                .source_dir = mod_unit_tests.getEmittedDocs(),
                .install_dir = .prefix,
                .install_subdir = "docs/" ++ name,
            },
        );

        // each module gets an individual docs step
        const docs_step = opts.b.step(
            "docs-" ++ name,
            "Copy documentation artifacts to prefix path",
        );
        docs_step.dependOn(&install_docs.step);
        opts.options.all_docs_step.dependOn(docs_step);
    }

    // zls checks
    {
        opts.options.all_check_step.dependOn(&mod_unit_tests.step);
    }

    return mod;
}

/// main entry point for building the wrinkles gui apps
pub fn build(
    b: *std.Build,
) !void
{
    //
    // Options
    //
    const optimize = b.standardOptimizeOption(.{});
    const target = b.standardTargetOptions(.{});

    const dep_studiola = b.dependency(
        "studiola",
        .{ .target = target, .optimize = optimize },
    );
    const studiola = dep_studiola.module("studiola");

    // the same dependencies, with the same arguments, that Studiola-Zig
    // builds against, so they resolve to ONE build (one shared imgui)
    const meshulalab = dep_studiola.builder.dependency(
        "MeshulaLab",
        .{ .target = target, .optimize = optimize },
    );
    const labgl = dep_studiola.builder.dependency(
        "LabGL",
        .{
            .target = target,
            .optimize = optimize,
            .linkage = std.builtin.LinkMode.dynamic,
        },
    );

    const options = Options{
        .optimize = optimize,
        .target = target,
        .meshulalab = meshulalab,
        .labgl = labgl,
        .test_filter = b.option(
            []const u8,
            "test-filter",
            "filter for tests to run",
        ) orelse null,

        // steps
        .test_step = b.step(
            "test",
            "step to run all unit tests",
        ),
        .all_docs_step = b.step(
            "docs",
            "build the documentation for the entire project",
        ),
        .all_check_step = b.step(
            "check",
            "Check if everything compiles",
        ),
    };

    const build_options = b.addOptions();
    {
        build_options.addOption(
            []const u8,
            "hash",
            (
                    rev_HEAD(b.allocator, b.graph.io)
                    catch "COULDNT READ HASH"
            ),
        );

        // keeps this options file distinct from Studiola-Zig's, whose
        // contents are identical when neither can read a git hash (two
        // modules cannot share one file)
        build_options.addOption(
            []const u8,
            "project",
            "wrinkles-gui-apps",
        );
    }
    const build_options_mod = build_options.createModule();

    //
    // dependencies
    //

    const dep_wrinkles = b.dependency(
        "wrinkles",
        .{
            .target = options.target,
            .optimize = options.optimize,
        },
    );

    //
    // timeline widget (reusable Gantt-chart renderer, no OTIO dependency)
    //
    const timeline_widget = module_with_tests_and_artifact(
        "timeline_widget",
        .{
            .b = b,
            .options = options,
            .fpath = "src/timeline_widget.zig",
            .deps = &.{
                .{ .name = "studiola", .module = studiola },
            },
        },
    );

    //
    // executables
    //
    const common_deps:[]const std.Build.Module.Import = &.{
        .{ .name = "build_options", .module = build_options_mod },

        // external deps
        .{ .name = "studiola", .module = studiola },

        // wrinkles modules
        .{
            .name = "string_stuff",
            .module = dep_wrinkles.module("string_stuff"),
        },
        .{
            .name = "opentime",
            .module = dep_wrinkles.module("opentime"),
        },
        .{
            .name = "curve",
            .module = dep_wrinkles.module("curve"),
        },
        .{
            .name = "topology",
            .module = dep_wrinkles.module("topology"),
        },
        .{
            .name = "treecode",
            .module = dep_wrinkles.module("treecode"),
        },
        .{
            .name = "opentimelineio",
            .module = dep_wrinkles.module("opentimelineio"),
        },

        // internal deps
        .{ .name = "timeline_widget", .module = timeline_widget },
    };

    // phase 2 (not yet ported to Studiola-Zig): curvet, sokol-test,
    // transformation-visualizer, wrinkles-visual-debugger.  Their sources
    // in src/ still import zgui_cimgui_implot_sokol.

    try executable(
        b,
        "otio-space-visualizer",
        "Visualize OTIO timeline coordinate spaces",
        "src/otio_space_visualizer.zig",
        options,
        common_deps,
    );
}
