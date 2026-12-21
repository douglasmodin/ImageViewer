const std = @import("std");
const Image = @import("../image.zig");

const PNG = struct {
    pub const ChunkType = enum {
        IHDR,
        PLTE,
        IDAT,
        IEND,
        // Chunks we recognice, but do not parse as of now.
        // Might want to parse this in the future.
        cHRM,
        gAMA,
        iCCP,
        sBIT,
        sRGB,
        bKGD,
        hIST,
        tRNS,
        pHYs,
        sPLT,
        tIME,
        iTXt,
        tEXt,
        zTXt,
        PASS, // For chunks we do not want to parse, the parser skips these
    };

    pub fn strToChunkType(str: []u8) ChunkType {
        if (std.mem.eql(
            u8,
            str,
            "IHDR"[0..],
        )) {
            return .IHDR;
        } else if (std.mem.eql(
            u8,
            str,
            "PLTE"[0..],
        )) {
            return .PLTE;
        } else if (std.mem.eql(
            u8,
            str,
            "IDAT"[0..],
        )) {
            return .IDAT;
        } else if (std.mem.eql(
            u8,
            str,
            "IEND"[0..],
        )) {
            return .IEND;
        } else if (std.mem.eql(
            u8,
            str,
            "cHRM"[0..],
        )) {
            return .cHRM;
        } else if (std.mem.eql(
            u8,
            str,
            "gAMA"[0..],
        )) {
            return .gAMA;
        } else if (std.mem.eql(
            u8,
            str,
            "iCCP"[0..],
        )) {
            return .iCCP;
        } else if (std.mem.eql(
            u8,
            str,
            "sBIT"[0..],
        )) {
            return .sBIT;
        } else if (std.mem.eql(
            u8,
            str,
            "sRGB"[0..],
        )) {
            return .sRGB;
        } else if (std.mem.eql(
            u8,
            str,
            "bKGD"[0..],
        )) {
            return .bKGD;
        } else if (std.mem.eql(
            u8,
            str,
            "hIST"[0..],
        )) {
            return .hIST;
        } else if (std.mem.eql(
            u8,
            str,
            "tRNS"[0..],
        )) {
            return .tRNS;
        } else if (std.mem.eql(
            u8,
            str,
            "pHYs"[0..],
        )) {
            return .pHYs;
        } else if (std.mem.eql(
            u8,
            str,
            "sPLT"[0..],
        )) {
            return .sPLT;
        } else if (std.mem.eql(
            u8,
            str,
            "tIME"[0..],
        )) {
            return .tIME;
        } else if (std.mem.eql(
            u8,
            str,
            "iTXt"[0..],
        )) {
            return .iTXt;
        } else if (std.mem.eql(
            u8,
            str,
            "tEXt"[0..],
        )) {
            return .tEXt;
        } else if (std.mem.eql(
            u8,
            str,
            "zTXt"[0..],
        )) {
            return .zTXt;
        } else {
            return .PASS;
        }
    }

    const interlace_pass: [64]usize = .{ 0, 4, 32, 36, 2, 6, 34, 38, 16, 18, 20, 22, 48, 50, 52, 54, 1, 3, 5, 7, 17, 19, 21, 23, 33, 35, 37, 39, 49, 51, 53, 55, 8, 9, 10, 11, 12, 13, 14, 15, 24, 25, 26, 27, 28, 29, 30, 31, 40, 41, 42, 43, 44, 45, 46, 47, 56, 57, 58, 59, 60, 61, 62, 63 };
    const interlace_pass_sizes: [7]usize = .{ 1, 1, 2, 4, 8, 16, 32 };
    const interlace_pass_starts: [7]usize = .{ 0, 1, 2, 4, 8, 16, 32 };
    const interlace_pass_sizes_per_scanline: [7]usize = .{ 1, 1, 2, 2, 4, 4, 8 };
    const interlace_pass_scanlines: [7]usize = .{ 1, 1, 1, 2, 2, 4, 4 };
    const interlace_pass_y_step: [7]usize = .{ 8, 8, 8, 4, 4, 2, 2 };
    const interlace_pass_x_step: [7]usize = .{ 8, 8, 4, 4, 2, 2, 1 };
};

// https://www.w3.org/TR/2003/REC-PNG-20031110/#11IHDR
pub fn loadPNG(allocator: std.mem.Allocator, reader: *std.Io.Reader) !Image {
    var rest_of_magic: [4]u8 = undefined;
    const expected_magic: [4]u8 = .{ 0x0d, 0x0A, 0x1A, 0x0A };

    try reader.readSliceAll(rest_of_magic[0..]);

    var raw_data: std.ArrayList(u8) = .empty;
    defer raw_data.deinit(allocator);

    var palette: [256]Image.Pixel = @splat(Image.Pixel{});
    var palette_len: usize = 0;

    if (!std.mem.eql(
        u8,
        &rest_of_magic,
        &expected_magic,
    )) return Image.ImageError.Invalid;

    var width: u32 = 0;
    var height: u32 = 0;
    var bit_depth: u8 = 0;
    var color_type: u8 = 0;
    var bytes_per_color: u8 = 4; // Default RGBA
    var samples_per_byte: u8 = 0;
    var compression_method: u8 = 0;
    var filter_method: u8 = 0;
    var interlace_method: u8 = 0;
    var preffered_background: ?Image.Pixel = null;
    var gamma: ?f32 = null;
    //var transparent_color: ?Image.Pixel = null;
    var transparent_colors: [256]?Image.Pixel = @splat(null);

    var all_chunks_parsed = false;
    var total_chunks: usize = 0;

    while (!all_chunks_parsed) {
        total_chunks += 1;
        const chunk_data_lenght = try reader.takeInt(u32, .big);

        var chunk_type_raw: [4]u8 = undefined;

        try reader.readSliceAll(chunk_type_raw[0..]);

        const chunk_type = PNG.strToChunkType(&chunk_type_raw);

        var crc = std.hash.Crc32.init();
        crc.update(chunk_type_raw[0..]);

        //std.debug.print("ChunkType: {s}\n", .{chunk_type_raw});

        switch (chunk_type) {
            .IHDR => {
                if (chunk_data_lenght != 13) return Image.ImageError.Invalid;

                var chunk: [13]u8 = @splat(0);

                try reader.readSliceAll(chunk[0..]);

                crc.update(chunk[0..]);

                width = std.mem.readVarInt(u32, chunk[0..4], .big);
                height = std.mem.readVarInt(u32, chunk[4..8], .big);
                bit_depth = chunk[8];

                color_type = chunk[9];

                switch (color_type) {
                    0 => switch (bit_depth) { // Grayscale
                        1 => {
                            bytes_per_color = 1;
                            samples_per_byte = 8;
                        },
                        2 => {
                            bytes_per_color = 1;
                            samples_per_byte = 4;
                        },
                        4 => {
                            bytes_per_color = 1;
                            samples_per_byte = 2;
                        },
                        8 => {
                            bytes_per_color = 1;
                            samples_per_byte = 1;
                        },
                        16 => {
                            bytes_per_color = 2;
                            samples_per_byte = 1;
                        },
                        else => unreachable,
                    },
                    2 => switch (bit_depth) { // RGB
                        8 => {
                            bytes_per_color = 3;
                            samples_per_byte = 1;
                        },
                        16 => {
                            bytes_per_color = 6;
                            samples_per_byte = 1;
                        },
                        else => unreachable,
                    },
                    3 => switch (bit_depth) { // Palette
                        1 => {
                            bytes_per_color = 1;
                            samples_per_byte = 8;
                        },
                        2 => {
                            bytes_per_color = 1;
                            samples_per_byte = 4;
                        },
                        4 => {
                            bytes_per_color = 1;
                            samples_per_byte = 2;
                        },
                        8 => {
                            bytes_per_color = 1;
                            samples_per_byte = 1;
                        },
                        else => unreachable,
                    },
                    4 => switch (bit_depth) { // Grayscale + alpha
                        8 => {
                            bytes_per_color = 2;
                            samples_per_byte = 1;
                        },
                        16 => {
                            bytes_per_color = 4;
                            samples_per_byte = 1;
                        },
                        else => unreachable,
                    },
                    6 => switch (bit_depth) { // RGBA
                        8 => {
                            bytes_per_color = 4;
                            samples_per_byte = 1;
                        },
                        16 => {
                            bytes_per_color = 8;
                            samples_per_byte = 1;
                        },
                        else => unreachable,
                    },
                    else => return Image.ImageError.Invalid,
                }

                compression_method = chunk[10];

                if (compression_method != 0) return Image.ImageError.Invalid;

                filter_method = chunk[11];

                if (filter_method != 0) return Image.ImageError.Invalid;

                interlace_method = chunk[12];

                if (interlace_method != 0 and interlace_method != 1) return Image.ImageError.Invalid;

                if (interlace_method == 1 and (bit_depth != 8 and bit_depth != 16)) return Image.ImageError.NotImplementedYet;

                raw_data = try .initCapacity(allocator, width * height * 4);
            },
            .PLTE => {
                if (chunk_data_lenght % 3 != 0) return Image.ImageError.Invalid;

                for (0..chunk_data_lenght / 3) |i| {
                    var palette_sample: [3]u8 = undefined;

                    try reader.readSliceAll(palette_sample[0..]);
                    crc.update(palette_sample[0..]);

                    palette[i].r = palette_sample[0];
                    palette[i].g = palette_sample[1];
                    palette[i].b = palette_sample[2];
                }

                palette_len = chunk_data_lenght / 3;
            },
            .IDAT => {
                var total_read: usize = 0;
                var read: usize = 0;
                const max_read: usize = 0xFFFF;

                while (total_read < chunk_data_lenght) {
                    read = @min(chunk_data_lenght - total_read, max_read);
                    total_read += read;

                    try reader.fill(read);

                    raw_data.appendSliceAssumeCapacity(reader.buffer[reader.seek .. reader.seek + read]); // CHANGED
                    crc.update(reader.buffer[reader.seek .. reader.seek + read]);
                    try reader.discardAll(read);
                }
            },
            .IEND => {
                if (chunk_data_lenght != 0) return Image.ImageError.Invalid;

                all_chunks_parsed = true;
            },
            .bKGD => {
                var bkgd_pixel = Image.Pixel{};

                switch (color_type) {
                    0, 4 => {
                        if (chunk_data_lenght != 2) return Image.ImageError.Invalid;
                        var val: [2]u8 = undefined;
                        try reader.readSliceAll(val[0..]);
                        crc.update(val[0..]);

                        bkgd_pixel.r = @truncate(std.mem.readVarInt(u16, val[0..], .big));
                        bkgd_pixel.g = @truncate(std.mem.readVarInt(u16, val[0..], .big));
                        bkgd_pixel.b = @truncate(std.mem.readVarInt(u16, val[0..], .big));
                    },
                    2, 6 => {
                        if (chunk_data_lenght != 6) return Image.ImageError.Invalid;
                        var rgb: [6]u8 = undefined;
                        try reader.readSliceAll(rgb[0..]);
                        crc.update(rgb[0..]);

                        bkgd_pixel.r = @truncate(std.mem.readVarInt(u16, rgb[0..2], .big));
                        bkgd_pixel.g = @truncate(std.mem.readVarInt(u16, rgb[2..4], .big));
                        bkgd_pixel.b = @truncate(std.mem.readVarInt(u16, rgb[4..6], .big));
                    },
                    3 => {
                        if (chunk_data_lenght != 1) return Image.ImageError.Invalid;

                        var sample: [1]u8 = undefined;
                        try reader.readSliceAll(sample[0..]);
                        crc.update(sample[0..]);

                        bkgd_pixel.r = palette[sample[0]].r;
                        bkgd_pixel.g = palette[sample[0]].g;
                        bkgd_pixel.b = palette[sample[0]].b;
                    },
                    else => return Image.ImageError.Invalid,
                }
                preffered_background = bkgd_pixel;
            },
            .gAMA => {
                var gamma_value: [4]u8 = undefined;
                try reader.readSliceAll(gamma_value[0..]);

                const g = std.mem.readVarInt(u32, gamma_value[0..], .big);
                gamma = @as(f32, @floatFromInt(g)) / 100000;

                crc.update(gamma_value[0..]);
            },
            .tRNS => {
                switch (color_type) {
                    0 => {
                        if (chunk_data_lenght != 2) return Image.ImageError.Invalid;

                        var value_raw: [2]u8 = undefined;
                        try reader.readSliceAll(value_raw[0..]);

                        crc.update(value_raw[0..]);

                        const value = std.mem.readVarInt(u16, value_raw[0..], .big);

                        transparent_colors[0] = Image.Pixel{ .r = @intCast(value), .g = @intCast(value), .b = @intCast(value) };
                    },
                    2 => {
                        if (chunk_data_lenght != 6) return Image.ImageError.Invalid;

                        var value_raw: [6]u8 = undefined;
                        try reader.readSliceAll(value_raw[0..]);
                        crc.update(value_raw[0..]);

                        const r = std.mem.readVarInt(u16, value_raw[0..2], .big);
                        const g = std.mem.readVarInt(u16, value_raw[2..4], .big);
                        const b = std.mem.readVarInt(u16, value_raw[4..6], .big);

                        transparent_colors[0] = Image.Pixel{ .r = @intCast(r), .g = @intCast(g), .b = @intCast(b) };
                    },
                    3 => {
                        if (chunk_data_lenght >= palette_len) return Image.ImageError.Invalid;

                        for (0..chunk_data_lenght) |i| {
                            var value_raw: [1]u8 = undefined;
                            try reader.readSliceAll(value_raw[0..]);
                            crc.update(value_raw[0..]);

                            const value = std.mem.readVarInt(u8, value_raw[0..], .big);

                            transparent_colors[i] = .{ .a = value };
                        }
                    },
                    else => return Image.ImageError.Invalid,
                }
            },
            .cHRM, .iCCP, .sBIT, .sRGB, .hIST, .pHYs, .sPLT, .tIME, .iTXt, .tEXt, .zTXt, .PASS => {
                try reader.fill(chunk_data_lenght + 4);
                try reader.discardAll(chunk_data_lenght + 4);
                continue;
            },
        }
        const calc_checksum = crc.final();

        const read_checksum = try reader.takeInt(u32, .big);

        if (read_checksum != calc_checksum) {
            std.debug.print("{s}, checksum mismatch: read={x} calc={x}\n", .{ chunk_type_raw[0..], read_checksum, calc_checksum });
            return Image.ImageError.Invalid;
        }
    }

    var raw_data_reader = std.Io.Reader.fixed(raw_data.items);
    var writer = try std.Io.Writer.Allocating.initCapacity(allocator, width * height * bytes_per_color + height);
    defer writer.deinit();

    var decompressor: std.compress.flate.Decompress = .init(&raw_data_reader, .zlib, &.{});

    _ = try decompressor.reader.streamRemaining(&writer.writer);

    const data = writer.written();

    if (gamma) |g| {
        if (g == 0.45455) {
            gamma = null;
        }
    }

    var image: Image = .{ .width = width, .height = height, .original_format = .PNG, .prefered_background = preffered_background, .colorspace = if (gamma != null) .RGBA else .sRGB };
    image.pixels = try .initCapacity(allocator, width * height);
    errdefer allocator.free(image.pixels.items);

    var filtered_data = try allocator.alloc(u8, (width / samples_per_byte) * height * bytes_per_color);
    defer allocator.free(filtered_data);

    // The image is interlaced
    if (interlace_method == 1) {

        // Figure out how many blocks there are in the picture
        const block_width: usize = @divFloor((width + 7), 8);
        const block_height: usize = @divFloor((height + 7), 8);

        // Run each pass in the Adam7 interlacing algorithm
        var b: usize = 0;
        for (0..7) |pass| {
            // For each block in the y axis of the picture
            for (0..block_height) |block_y| {

                // For each block in the x axis, loop as many times as there are scanlines in one block on this particular pass
                for (0..PNG.interlace_pass_scanlines[pass]) |block_row| {
                    const filter: u8 = data[b];
                    b += 1;

                    // For each block in the x axis, process all pixels in this scanline
                    for (0..block_width) |block_x| {
                        for (0..PNG.interlace_pass_sizes_per_scanline[pass]) |block_col| {
                            const index = PNG.interlace_pass[PNG.interlace_pass_starts[pass] + (block_row * @divFloor(PNG.interlace_pass_sizes[pass], PNG.interlace_pass_scanlines[pass])) + block_col];
                            const x: usize = block_x * 8 + @mod(index, 8);
                            const y: usize = block_y * 8 + @divTrunc(index, 8);

                            if (x > width or y > height) break;
                            for (0..bytes_per_color) |z| {
                                const byte = try filterByte(filtered_data, data[b], filter, z, x, y, width, bytes_per_color, pass);
                                filtered_data[(x * bytes_per_color) + (y * width * bytes_per_color) + z] = byte;
                                b += 1;
                            }
                        }
                    }
                }
            }
        }
    } else if (interlace_method == 0) {
        // First, filter all rows
        for (0..height) |y| {
            const row_index = ((y * (width / samples_per_byte)) * bytes_per_color) + y;
            const filter = data[row_index];

            for (0..width / samples_per_byte) |x| {
                for (0..bytes_per_color) |z| {
                    const b = (row_index + 1) + (x * bytes_per_color) + z;
                    const byte = try filterByte(filtered_data, data[b], filter, z, x, y, width / samples_per_byte, bytes_per_color, null);
                    filtered_data[(x * bytes_per_color) + (y * (width / samples_per_byte) * bytes_per_color) + z] = byte;
                }
            }
        }
    }

    // Populate the image according to the filtered data
    for (0..height) |y| {
        for (0..width) |x| {
            // Build pixel from decoded channels
            var pixel: Image.Pixel = .{};
            const index = @divFloor(x, samples_per_byte) * bytes_per_color + (y * (width / samples_per_byte)) * bytes_per_color;

            switch (color_type) {
                0 => {
                    var value: u8 = undefined;

                    switch (bit_depth) {
                        1 => {
                            const val_raw = filtered_data[index];
                            value = @intFromFloat((@as(f64, @floatFromInt(std.math.shr(u8, val_raw, 1 * (7 - (x % samples_per_byte))) & 0x01)) / 0x01) * 0xFF);
                        },
                        2 => {
                            const val_raw = filtered_data[index];
                            value = @intFromFloat((@as(f64, @floatFromInt(std.math.shr(u8, val_raw, 2 * (3 - (x % samples_per_byte))) & 0x03)) / 0x03) * 0xFF);
                        },
                        4 => {
                            const val_raw = filtered_data[index];
                            value = @intFromFloat((@as(f64, @floatFromInt(std.math.shr(u8, val_raw, 4 * (1 - (x % samples_per_byte))) & 0x0F)) / 0x0F) * 0xFF);
                        },
                        8 => value = filtered_data[index],
                        16 => {
                            const valh = filtered_data[index + 0];
                            const vall = filtered_data[index + 1];

                            value = @intFromFloat((@as(f64, @floatFromInt(@as(u16, @intCast(valh)) << 8 | vall)) / 0xffff) * 0xFF);
                        },
                        else => unreachable,
                    }

                    pixel.r = value;
                    pixel.g = value;
                    pixel.b = value;
                },
                2 => {
                    switch (bit_depth) {
                        8 => {
                            pixel.r = filtered_data[index + 0];
                            pixel.g = filtered_data[index + 1];
                            pixel.b = filtered_data[index + 2];
                        },
                        16 => {
                            const rh = filtered_data[index + 0];
                            const rl = filtered_data[index + 1];

                            const gh = filtered_data[index + 2];
                            const gl = filtered_data[index + 3];

                            const bh = filtered_data[index + 4];
                            const bl = filtered_data[index + 5];

                            pixel.r = @intFromFloat((@as(f64, @floatFromInt(@as(u16, @intCast(rh)) << 8 | rl)) / 0xFFFF) * 0xFF);
                            pixel.g = @intFromFloat((@as(f64, @floatFromInt(@as(u16, @intCast(gh)) << 8 | gl)) / 0xFFFF) * 0xFF);
                            pixel.b = @intFromFloat((@as(f64, @floatFromInt(@as(u16, @intCast(bh)) << 8 | bl)) / 0xFFFF) * 0xFF);
                        },
                        else => unreachable,
                    }
                },
                3 => {
                    const palette_index: u8 = blk: switch (bit_depth) {
                        1 => {
                            const val_raw = filtered_data[index];
                            break :blk std.math.shr(u8, val_raw, 1 * (7 - (x % samples_per_byte))) & 0x01;
                        },
                        2 => {
                            const val_raw = filtered_data[index];
                            break :blk std.math.shr(u8, val_raw, 2 * (3 - (x % samples_per_byte))) & 0x03;
                        },
                        4 => {
                            const val_raw = filtered_data[index];
                            break :blk std.math.shr(u8, val_raw, 4 * (1 - (x % samples_per_byte))) & 0x0F;
                        },
                        8 => break :blk filtered_data[index],
                        else => unreachable,
                    };

                    pixel = palette[palette_index];

                    // .tRNS Chunk
                    if (transparent_colors[palette_index]) |transparent_value| {
                        pixel.a = transparent_value.a;
                    }
                },
                4 => {
                    var val: u8 = undefined;
                    var a: u8 = undefined;

                    if (bit_depth == 8) {
                        val = filtered_data[index];
                        a = filtered_data[index + 1];
                    } else if (bit_depth == 16) {
                        const valh = filtered_data[index + 0];
                        const vall = filtered_data[index + 1];

                        const ah = filtered_data[index + 2];
                        const al = filtered_data[index + 3];

                        val = @intFromFloat((@as(f64, @floatFromInt(@as(u16, @intCast(valh)) << 8 | vall)) / 0xffff) * 0xFF);
                        val = @intFromFloat((@as(f64, @floatFromInt(@as(u16, @intCast(ah)) << 8 | al)) / 0xffff) * 0xFF);
                    } else unreachable;

                    pixel.r = val;
                    pixel.g = val;
                    pixel.b = val;
                    pixel.a = a;
                },
                6 => {
                    if (bit_depth == 8) {
                        pixel.r = filtered_data[index + 0];
                        pixel.g = filtered_data[index + 1];
                        pixel.b = filtered_data[index + 2];
                        pixel.a = filtered_data[index + 3];
                    } else if (bit_depth == 16) {
                        const rh = filtered_data[index + 0];
                        const rl = filtered_data[index + 1];

                        const gh = filtered_data[index + 2];
                        const gl = filtered_data[index + 3];

                        const bh = filtered_data[index + 4];
                        const bl = filtered_data[index + 5];

                        const ah = filtered_data[index + 6];
                        const al = filtered_data[index + 7];

                        pixel.r = @intFromFloat((@as(f64, @floatFromInt(@as(u16, @intCast(rh)) << 8 | rl)) / 0xffff) * 255);
                        pixel.g = @intFromFloat((@as(f64, @floatFromInt(@as(u16, @intCast(gh)) << 8 | gl)) / 0xffff) * 255);
                        pixel.b = @intFromFloat((@as(f64, @floatFromInt(@as(u16, @intCast(bh)) << 8 | bl)) / 0xffff) * 255);
                        pixel.a = @intFromFloat((@as(f64, @floatFromInt(@as(u16, @intCast(ah)) << 8 | al)) / 0xffff) * 255);
                    } else unreachable;
                },
                else => {},
            }

            // .gAMa Chunck
            if (gamma) |g| {
                pixel.r = @intFromFloat(255 * std.math.pow(f64, @as(f64, @floatFromInt(pixel.r)) / 255, g));
                pixel.g = @intFromFloat(255 * std.math.pow(f64, @as(f64, @floatFromInt(pixel.g)) / 255, g));
                pixel.b = @intFromFloat(255 * std.math.pow(f64, @as(f64, @floatFromInt(pixel.b)) / 255, g));
            }

            // .tRNS
            if (color_type != 3) {
                if (transparent_colors[0]) |t| {
                    if (pixel.r == t.r and pixel.g == t.g and pixel.b == t.b) pixel.a = 0;
                }
            }
            image.pixels.appendAssumeCapacity(pixel);
        }
    }

    return image;
}

fn filterByte(
    data: []u8,
    byte: u8,
    filter: u8,
    color_index: usize,
    x: usize,
    y: usize,
    img_w: usize,
    n_samples: usize,
    opt_pass: ?usize,
) !u8 {
    var nx: isize = @intCast(x);
    var ny: isize = @intCast(y);

    if (opt_pass) |pass| {
        nx = @as(isize, @intCast(x)) - @as(isize, @intCast(PNG.interlace_pass_x_step[pass]));
        ny = @as(isize, @intCast(y)) - @as(isize, @intCast(PNG.interlace_pass_y_step[pass]));
    } else {
        nx = nx - 1;
        ny = ny - 1;
    }
    switch (filter) {
        0 => {
            return byte;
        },
        1 => {
            if (nx < 0) return byte;

            return byte +% data[@as(usize, @intCast(nx)) * n_samples + y * img_w * n_samples + color_index];
        },
        2 => {
            if (ny < 0) return byte;

            return byte +% data[x * n_samples + @as(usize, @intCast(ny)) * img_w * n_samples + color_index];
        },
        3 => {
            if (nx < 0 and ny < 0) return byte;

            var prev: u8 = 0;
            var up: u8 = 0;

            if (nx >= 0) prev = data[@as(usize, @intCast(nx)) * n_samples + y * img_w * n_samples + color_index];
            if (ny >= 0) up = data[x * n_samples + @as(usize, @intCast(ny)) * img_w * n_samples + color_index];

            return byte +% avg(prev, up);
        },
        4 => {
            if (nx < 0 and ny < 0) return byte;

            var prev: u8 = 0;
            var up: u8 = 0;
            var prev_up: u8 = 0;

            if (nx >= 0) prev = data[@as(usize, @intCast(nx)) * n_samples + y * img_w * n_samples + color_index];
            if (ny >= 0) up = data[x * n_samples + @as(usize, @intCast(ny)) * img_w * n_samples + color_index];
            if (nx >= 0 and ny >= 0) prev_up = data[@as(usize, @intCast(nx)) * n_samples + @as(usize, @intCast(ny)) * img_w * n_samples + color_index];

            return byte +% paeth(prev, up, prev_up);
        },
        else => {
            std.debug.print("Unknown filter: {}\n", .{filter});
            return error.UnknownFilter;
        },
    }
}

fn avg(prev: u8, up: u8) u8 {
    const wide_prev = @as(i9, @intCast(prev));
    const wide_up = @as(i9, @intCast(up));
    const wide_div = @divFloor(wide_prev +% wide_up, 2);
    const res_signed = @as(i8, @truncate(wide_div));

    return @bitCast(res_signed);
}

fn paeth(a: u8, b: u8, c: u8) u8 {
    const p = @as(i16, a) + @as(i16, b) - @as(i16, c);
    const pa = @abs(p - a);
    const pb = @abs(p - b);
    const pc = @abs(p - c);

    if (pa <= pb and pa <= pc) {
        return a;
    } else if (pb <= pc) {
        return b;
    } else return c;
}
