const std = @import("std");

const Type = enum {
    Object,
    Array,
    String,
    Integer,
    Float,
    Boolean
};

const Element = struct {
    typ: Type,
    object: ?Object,
    array: ?std.ArrayListUnmanaged(Element),
    string: ?[]const u8,
    integer: ?i64,
    float: ?f64,
    boolean: ?bool
};

const Object = struct {
    children: std.StringHashMapUnmanaged(Element) = std.StringHashMapUnmanaged(Element).empty,
    pub fn contains(self: *Object, name: []const u8) bool {
        return self.children.contains(name);
    }
    pub fn get(self: *Object, name: []const u8) ?Element {
        return self.children.get(name);
    }
    pub fn getType(self: *Object, name: []const u8) ?Type {
        if (!self.contains(name)) return null;
        return self.get(name).?.typ;
    }
    pub fn getObject(self: *Object, name: []const u8) ?Object {
        if (!self.contains(name)) return null;
        return self.get(name).?.object;
    }
    pub fn getArray(self: *Object, name: []const u8) ?std.ArrayListUnmanaged(Element) {
        if (!self.contains(name)) return null;
        return self.get(name).?.array;
    }
    pub fn getString(self: *Object, name: []const u8) ?[]const u8 {
        if (!self.contains(name)) return null;
        return self.get(name).?.string;
    }
    pub fn getInteger(self: *Object, name: []const u8) ?i64 {
        if (!self.contains(name)) return null;
        return self.get(name).?.integer;
    }
    pub fn getFloat(self: *Object, name: []const u8) ?f64 {
        if (!self.contains(name)) return null;
        return self.get(name).?.float;
    }
    pub fn getBoolean(self: *Object, name: []const u8) ?bool {
        if (!self.contains(name)) return null;
        return self.get(name).?.boolean;
    }
    pub fn addElement(self: *Object, allocator: std.mem.Allocator, name: []const u8, element: Element) !void {
        if(self.contains(name)) return error.DuplicatedDeclaration;
        self.children.put(allocator, name, element);
    }
};

fn readChar(text: []const u8, offset: *i32) !u8 {
    if(@as(i32, @intCast(text.len)) <= offset.*) return error.UnexpectedEndOfFile;
    offset.* += 1;
    return text[@intCast(offset.* - 1)];
}

fn peekChar(text: []const u8, offset: *i32) !u8 {
    return text[@intCast(offset.*)];
}

fn skipWhitespace(text: []const u8, offset: *i32) void {
    while (text[@intCast(offset.*)] == ' ' or text[@intCast(offset.*)] ==  '\t' or text[@intCast(offset.*)] ==  '\n') {
        offset.* += 1;
    }
}

pub fn parse(allocator: std.mem.Allocator, text: []const u8) !Element {
    var offset: i32 = 0;
    parseElement(allocator, text, &offset);
}

const ParseError = error{
    UnexpectedToken,
    UnexpectedEndOfInput,
    OutOfMemory,
    InvalidEscapeCharacter
};

pub fn parseElement(allocator: std.mem.Allocator, text: []const u8, offset: *i32) !Element {
    skipWhitespace(text, offset);
    switch (try peekChar(text, offset)) {
        '{' => {
            return Element {
                .typ = .Object,
                .object = try parseObject(allocator, text, offset)
            };
        },
        else => {
            return error.UnexpectedToken;
        }
    }
}

pub fn parseObject(allocator: std.mem.Allocator, text: []const u8, offset: *i32) !Object {
    skipWhitespace(text, offset);
    var result = Object{};
    while(try readChar(text, offset) == '"') {
        const name = try parseString(allocator, text, offset);
        skipWhitespace(text, offset);
        if(try peekChar(text, offset) != ':') {
            return error.UnexpectedToken;
        }
        result.addElement(allocator, name, try parseElement(allocator, text, offset));
    }
    if(try readChar(text, offset) != '}') {
        return error.UnexpectedToken;
    }
    return result;
}

test "parseObject" {
    var offset: i32 = 0;
    const allocator = std.heap.page_allocator;
    const object = try parseObject(allocator, "\"test\":\"test\"}", &offset);
    try std.testing.expectEqualStrings("test", object.getString("test"));
}

pub fn parseString(allocator: std.mem.Allocator, text: []const u8, offset: *i32) ![]const u8 {
    var string = std.ArrayListUnmanaged(u8).empty;
    while(true) {
        const byte = try readChar(text, offset);
        if (byte == '\\') {
            switch (try readChar(text, offset)) {
                '"' => {
                    try string.append(allocator, '"');
                },
                '\\' => {
                    try string.append(allocator, '\\');
                },
                '/' => {
                    try string.append(allocator, '/');
                },
                'b' => {
                    try string.append(allocator, 0x08);
                },
                'f' => {
                    try string.append(allocator, 0x0C);
                },
                'n' => {
                    try string.append(allocator, '\n');
                },
                'r' => {
                    try string.append(allocator, '\r');
                },
                't' => {
                    try string.append(allocator, '\t');
                },
                'u' => {
                    const firstByte = try parseHexByte(text, offset);
                    const secondByte = try parseHexByte(text, offset);
                    const codepoint: u16 = (@as(u16, firstByte) << 8) | secondByte;
                    
                    if (codepoint <= 0x7F) {
                        try string.append(allocator, @intCast(codepoint));
                    } else if (codepoint <= 0x7FF) {
                        try string.append(allocator, 0xC0 | @as(u8, @intCast(codepoint >> 6)));
                        try string.append(allocator, 0x80 | @as(u8, @intCast(codepoint & 0x3F)));
                    } else {
                        try string.append(allocator, 0xE0 | @as(u8, @intCast(codepoint >> 12)));
                        try string.append(allocator, 0x80 | @as(u8, @intCast((codepoint >> 6) & 0x3F)));
                        try string.append(allocator, 0x80 | @as(u8, @intCast(codepoint & 0x3F)));
                    }
                    
                },
                else => {
                    return error.InvalidEscapeCharacter;
                }
            }
        } else if(byte == '"') {
            break;
        } else {
            try string.append(allocator, byte);
        }
    }
    const result = try string.toOwnedSlice(allocator);
    string.deinit(allocator);
    return result;
}

test "parseString" {
    var offset: i32 = 0;
    const allocator = std.heap.page_allocator;
    try std.testing.expectEqualStrings("test", try parseString(allocator, "test\"", &offset));
    offset = 0;
    try std.testing.expectEqualStrings("\u{262D}", try parseString(allocator, "\\u262D\"", &offset));
    offset = 0;
    try std.testing.expectEqualStrings("\n", try parseString(allocator, "\\n\"", &offset));
}

pub fn parseHexByte(text: []const u8, offset: *i32) !u8 {
    const mostSignificantPart = try parseHexChar(try readChar(text, offset));
    const leastSignificantPart = try parseHexChar(try readChar(text, offset));
    return mostSignificantPart << 4 | leastSignificantPart;
}

test "parseHexByte" {
    var offset: i32 = 0;
    try std.testing.expectEqual(0xAA, try parseHexByte("AA", &offset));
    offset = 0;
    try std.testing.expectEqual(0xFF, try parseHexByte("FF", &offset));
    offset = 0;
    try std.testing.expectEqual(0x07, try parseHexByte("07", &offset));
}

pub fn parseHexChar(char: u8) !u8 {
    if(char >= '0' and char <= '9') {
        return char - '0';
    }
    if(char >= 'A' and char <= 'F') {
        return char - 'A' + 10;
    }
    if(char >= 'a' and char <= 'f') {
        return char - 'a' + 10;
    }
    return error.UnexpectedToken;
}

test "parseHexChar" {
    try std.testing.expectEqual(0, try parseHexChar('0'));
    try std.testing.expectEqual(9, try parseHexChar('9'));
    try std.testing.expectEqual(10, try parseHexChar('A'));
    try std.testing.expectEqual(10, try parseHexChar('a'));
    try std.testing.expectEqual(15, try parseHexChar('F'));
    try std.testing.expectEqual(15, try parseHexChar('f'));
}