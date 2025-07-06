const std = @import("std");
const builtin = @import("builtin");
const fs = std.fs;
const math = std.math;
const mem = std.mem;

const rl = @cImport({
    @cInclude("raylib.h");
    @cInclude("raymath.h");
});

const c = @cImport({
    @cInclude("webp/decode.h");
});

const ArrayList = std.ArrayList;
const Allocator = mem.Allocator;

const PANE_HEIGHT: usize = 40;

const WebpImgMagic = packed struct {
    magic1: u32,
    length: u32,
    magic2: u64,
};
const Image = struct {
    image: ?rl.Image,
    texture: ?rl.Texture2D,
    filename: [:0]const u8,

    fn width(self: @This()) usize {
        if (self.image) |img| return @intCast(img.width) else return 0;
    }

    fn height(self: @This()) usize {
        if (self.image) |img| return @intCast(img.height) else return 0;
    }

    fn deinit(self: @This()) void {
        if (self.texture) |tt| {
            rl.UnloadTexture(tt);
        }
        if (self.image) |img| {
            rl.UnloadImage(img);
        }
    }
};

pub fn main() !void {
    // change the console encoding into utf-8
    // One can find the magic number in here
    // https://learn.microsoft.com/en-us/windows/win32/intl/code-page-identifiers
    if (builtin.os.tag == .windows) {
        if (std.os.windows.kernel32.SetConsoleOutputCP(65001) == 0) {
            std.debug.print("ERROR: cannot set the codepoint into utf-8\n", .{});
            return error.FailedToSetUTF8Codepoint;
        }
    }

    const allocator = std.heap.c_allocator;

    var zlap = try @import("zlap").Zlap(@embedFile("./commands.zlap")).init(allocator);
    defer zlap.deinit();

    if (zlap.is_help) {
        std.debug.print("{s}\n", .{zlap.help_msg});
        return;
    }
    const mag_ratio_flag = zlap.main_flags.get("ratio") orelse return;
    const mag_ratio_raw = mag_ratio_flag.value.number;
    if (mag_ratio_raw <= 0) {
        std.debug.print("--ratio value must be positive\n", .{});
        return error.InvalidRatio;
    }
    const mag_ratio = @as(f32, @floatFromInt(mag_ratio_raw)) / 100.0;
    std.debug.print("{}\n", .{mag_ratio});

    var filenames = try ArrayList([:0]const u8).initCapacity(allocator, 10);
    defer {
        for (filenames.items) |filename| {
            allocator.free(filename);
        }
        filenames.deinit();
    }

    const raw_filenames = zlap.main_args.get("FILENAMES") orelse {
        std.debug.print("ERROR: filename not found\n", .{});
        std.debug.print("{s}\n", .{zlap.help_msg});
        return error.FilenameNotFound;
    };

    for (raw_filenames.value.strings.items) |raw_filename| {
        const filename = try allocator.dupeZ(u8, raw_filename);
        errdefer allocator.free(filename);
        try filenames.append(filename);
    }

    rl.SetConfigFlags(rl.FLAG_WINDOW_RESIZABLE);
    rl.InitWindow(800, 600, "Simple Image Viewer");
    defer rl.CloseWindow();
    rl.SetTargetFPS(60);

    const font = rl.LoadFont("./fonts/NotoSansKR-Regular.ttf");
    defer rl.UnloadFont(font);

    var images = try ArrayList(Image).initCapacity(allocator, filenames.items.len);
    for (filenames.items) |filename| {
        try images.append(.{
            .image = null,
            .texture = null,
            .filename = filename,
        });
    }
    defer {
        for (images.items) |img| img.deinit();
        images.deinit();
    }
    try getImagesList(allocator, &images, filenames, 0, 10);

    var idx: usize = 0;
    var allow_scale: bool = false;
    var init_direction: enum { left, right } = .right;
    while (!rl.WindowShouldClose()) {
        switch (rl.GetKeyPressed()) {
            rl.KEY_Q => break,
            rl.KEY_A, rl.KEY_LEFT => {
                idx = if (idx == 0) images.items.len -| 1 else idx - 1;
                init_direction = .left;
            },
            rl.KEY_D, rl.KEY_RIGHT => {
                idx = if (idx + 1 >= images.items.len) 0 else idx + 1;
                init_direction = .right;
            },
            rl.KEY_R => {
                rl.UnloadTexture(images.items[idx].texture.?);
                rl.ImageResize(&images.items[idx].image.?, rl.GetScreenWidth(), rl.GetScreenHeight());
                images.items[idx].texture = rl.LoadTextureFromImage(images.items[idx].image.?);
            },
            rl.KEY_E => allow_scale = !allow_scale,
            else => {},
        }
        if (images.items[idx].image == null) {
            switch (init_direction) {
                .left => try getImagesList(allocator, &images, filenames, idx, idx + 10),
                .right => try getImagesList(allocator, &images, filenames, idx -| 10, idx),
            }
        }

        if (rl.IsWindowResized()) {
            rl.UnloadTexture(images.items[idx].texture.?);
            rl.ImageResize(&images.items[idx].image.?, rl.GetScreenWidth(), rl.GetScreenHeight());
            images.items[idx].texture = rl.LoadTextureFromImage(images.items[idx].image.?);
        }
        const image = images.items[idx];
        const image_texture = image.texture.?;

        {
            rl.BeginDrawing();
            defer rl.EndDrawing();

            rl.ClearBackground(rl.BLACK);
            rl.DrawTextureEx(
                image_texture,
                .{ .x = 0.0, .y = 0.0 },
                0.0,
                1.0,
                rl.WHITE,
            );
            rl.DrawRectangleV(
                .{ .x = 0.0, .y = @floatFromInt(image.height()) },
                .{ .x = @floatFromInt(image.width()), .y = @floatFromInt(PANE_HEIGHT) },
                rl.BLACK,
            );

            rl.DrawTextEx(
                font,
                image.filename,
                .{
                    .x = 10.0,
                    .y = @as(f32, @floatFromInt((PANE_HEIGHT >> 2) + image.height())),
                },
                PANE_HEIGHT >> 1,
                0.0,
                rl.WHITE,
            );
        }
    }
}

fn isWebpImage(filename: []const u8) !bool {
    var webp_file = try fs.cwd().openFile(filename, .{});
    defer webp_file.close();

    var buf = [_]u8{0} ** @sizeOf(WebpImgMagic);
    _ = try webp_file.read(&buf);

    const webp_magic_data = @as(*WebpImgMagic, @ptrCast(@alignCast(&buf))).*;

    return mem.nativeToLittle(u32, webp_magic_data.magic1) == 0x46464952 and
        mem.nativeToLittle(u64, webp_magic_data.magic2) == 0x2038505650424557;
}

fn getImageFromOther(allocator: Allocator, filename: []const u8) !rl.Image {
    var img_file = try fs.cwd().openFile(filename, .{});
    defer img_file.close();

    const content = try img_file.readToEndAlloc(allocator, math.maxInt(usize));
    defer allocator.free(content);

    const extension = blk: {
        const tmp = fs.path.extension(filename);
        break :blk try allocator.dupeZ(u8, tmp);
    };
    defer allocator.free(extension);

    return rl.LoadImageFromMemory(extension, content.ptr, @intCast(content.len));
}

fn getImageFromWebp(allocator: Allocator, filename: []const u8) !rl.Image {
    var webp_file = try fs.cwd().openFile(filename, .{});
    defer webp_file.close();

    const content = try webp_file.readToEndAlloc(allocator, math.maxInt(usize));
    defer allocator.free(content);

    var width: c_int = undefined;
    var height: c_int = undefined;
    const raw_rgba_data = c.WebPDecodeRGBA(
        content.ptr,
        content.len,
        &width,
        &height,
    );
    defer c.WebPFree(raw_rgba_data);

    const output_img = rl.GenImageColor(@intCast(width), @intCast(height), rl.BLANK);
    errdefer rl.UnloadImage(output_img);

    @memcpy(
        @as([*]u8, @ptrCast(@alignCast(output_img.data))),
        raw_rgba_data[0 .. @as(usize, @intCast(width)) *
            @as(usize, @intCast(height)) * @sizeOf(rl.Color)],
    );

    return output_img;
}

fn getImagesList(
    allocator: Allocator,
    images: *ArrayList(Image),
    filenames: ArrayList([:0]const u8),
    from: usize,
    step: usize,
) !void {
    std.debug.assert(filenames.items.len == images.items.len);

    const end = @min(filenames.items.len, from + step);
    errdefer {
        for (from..end) |idx| images.items[idx].deinit();
        images.deinit();
    }

    for (from..end) |idx| {
        if (images.items[idx].image != null) continue;

        const filename = filenames.items[idx];
        const img_raylib = if (try isWebpImage(filename))
            try getImageFromWebp(allocator, filename)
        else
            try getImageFromOther(allocator, filename);
        errdefer rl.UnloadImage(img_raylib);

        images.items[idx].image = img_raylib;
        images.items[idx].texture = rl.LoadTextureFromImage(img_raylib);
    }
}
