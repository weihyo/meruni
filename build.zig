const std = @import("std");
const manifest = @import("build.zig.zon");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const windows = target.result.os.tag == .windows;
    const install_host_bindings = b.option(
        bool,
        "bindings",
        "Install supported host modules (default: true on non-Windows)",
    ) orelse !windows;

    const build_options = b.addOptions();
    build_options.addOption([]const u8, "version", manifest.version);

    const core = b.addModule("meruni", .{
        .root_source_file = b.path("src/meruni.zig"),
        .target = target,
        .optimize = optimize,
    });
    const imports: []const std.Build.Module.Import = &.{.{ .name = "meruni", .module = core }};
    const cli_imports: []const std.Build.Module.Import = &.{
        .{ .name = "meruni", .module = core },
        .{ .name = "build_options", .module = build_options.createModule() },
    };

    const cli = b.addExecutable(.{
        .name = "meruni",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .strip = optimize != .debug,
            .imports = cli_imports,
        }),
    });
    const install_cli = b.addInstallArtifact(cli, .{});
    b.getInstallStep().dependOn(&install_cli.step);
    b.step("cli", "Build and install only the meruni CLI").dependOn(&install_cli.step);

    const run = b.addRunArtifact(cli);
    run.stdio = .inherit;
    run.addPassthruArgs();
    b.step("run", "Render Mermaid from stdin or a file").dependOn(&run.step);

    // Never link two Lua ABIs into the same module, even though their entry points match.
    const Binding = struct {
        name: []const u8,
        step_desc: []const u8,
        install_as: ?[]const u8 = null,
        windows_dll: ?[]const u8 = null,
    };
    for ([_]Binding{
        .{ .name = "abi", .step_desc = "Build and install the C ABI shared library and header" },
        .{ .name = "node", .step_desc = "Build and install the Node-API native module", .install_as = "meruni_native.node" },
        .{ .name = "lua", .step_desc = "Build and install the LuaJIT native module", .install_as = "meruni_native.so", .windows_dll = "meruni_native.dll" },
        .{ .name = "lua54", .step_desc = "Build and install the Lua 5.4 native module", .install_as = "lua54/meruni_native.so" },
    }) |entry| {
        if (windows and entry.install_as != null and entry.windows_dll == null) continue;
        const lib = b.addLibrary(.{
            .name = if (entry.install_as == null) "meruni" else b.fmt("meruni_{s}", .{entry.name}),
            .linkage = .dynamic,
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("bindings/{s}.zig", .{entry.name})),
                .target = target,
                .optimize = optimize,
                .link_libc = true,
                .strip = optimize != .debug,
                .imports = imports,
            }),
        });
        const install_as = if (windows) entry.windows_dll else entry.install_as;
        const install_step = if (install_as) |path| blk: {
            if (windows) {
                // Neovim supplies lua51.dll. Generate only its import library, never a second Lua VM.
                const machine = switch (target.result.cpu.arch) {
                    .x86_64 => "i386:x86-64",
                    .aarch64 => "arm64",
                    .x86 => "i386",
                    else => continue,
                };
                const dlltool = b.addSystemCommand(&.{ b.graph.zig_exe, "dlltool", "-m", machine, "-d" });
                dlltool.addFileArg(b.path("bindings/lua51.def"));
                dlltool.addArg("-l");
                lib.root_module.addObjectFile(dlltool.addOutputFileArg("lua51.lib"));
            } else {
                lib.linker_allow_shlib_undefined = true;
            }
            break :blk &b.addInstallArtifact(lib, .{ .dest_sub_path = path, .implib_dir = .disabled }).step;
        } else blk: {
            lib.installHeader(b.path("include/meruni.h"), "meruni.h");
            break :blk &b.addInstallArtifact(lib, .{}).step;
        };
        if (entry.install_as == null or install_host_bindings) {
            b.getInstallStep().dependOn(install_step);
        }
        b.step(entry.name, entry.step_desc).dependOn(install_step);
    }

    const bench = b.addExecutable(.{
        .name = "meruni-bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench.zig"),
            .target = target,
            .optimize = .safe,
            .link_libc = true,
            .imports = imports,
        }),
    });
    b.step("bench", "Time in-memory renders in ReleaseSafe").dependOn(&b.addRunArtifact(bench).step);

    const tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("test.zig"),
        .target = target,
        .optimize = optimize,
    }) });
    const bridge_tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("bindings/bridge.zig"),
        .target = target,
        .optimize = optimize,
        .imports = imports,
    }) });
    const test_step = b.step("test", "Run renderer and binding tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);
    test_step.dependOn(&b.addRunArtifact(bridge_tests).step);

    const fmt_paths: []const std.Build.LazyPath = &.{
        b.path("build.zig"),
        b.path("build.zig.zon"),
        b.path("bench.zig"),
        b.path("test.zig"),
        b.path("src"),
        b.path("bindings"),
        b.path("tests"),
        b.path("examples/zig"),
    };
    b.step("fmt", "Format Zig source files in place").dependOn(&b.addFmt(.{
        .paths = fmt_paths,
        .check = false,
    }).step);
    b.step("fmt-check", "Check Zig source formatting without modifying files").dependOn(&b.addFmt(.{
        .paths = fmt_paths,
        .check = true,
    }).step);
}
