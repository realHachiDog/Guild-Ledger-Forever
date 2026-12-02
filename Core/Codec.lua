-- ============================================================================
-- Guild Ledger: Forever - Core/Codec.lua
-- Protocol 2 (P2) Binary Safe-Byte Codec, VarInt, and Serialization Primitives
-- Pure Lua 5.1, zero external dependencies, < 2% overhead (replaces Base64 +33%)
-- ============================================================================

local _, GLF = ...
GLF = GLF or _G["GuildLedgerForever"] or {}

local Codec = {}
GLF.Codec = Codec

-- ============================================================================
-- 1. Base240 / Safe-Byte Escaping for WoW Addon Channels
-- WoW SendAddonMessage forbids \0 (C-string null terminator), \n, \r, and pipe '|'
-- We use byte 255 (0xFF) as our escape byte.
-- ============================================================================
local ESCAPE_BYTE = 255

local ESCAPE_MAP = {
    [255] = string.char(ESCAPE_BYTE, 1), -- literal 255
    [0]   = string.char(ESCAPE_BYTE, 2), -- \0 null byte
    [10]  = string.char(ESCAPE_BYTE, 3), -- \n newline
    [13]  = string.char(ESCAPE_BYTE, 4), -- \r carriage return
    [124] = string.char(ESCAPE_BYTE, 5), -- '|' pipe delimiter
}

local UNESCAPE_MAP = {
    [1] = 255,
    [2] = 0,
    [3] = 10,
    [4] = 13,
    [5] = 124,
}

function Codec.EncodeSafeBytes(rawBytes)
    if not rawBytes or rawBytes == "" then return "" end
    local parts = {}
    local len = string.len(rawBytes)
    for i = 1, len do
        local b = string.byte(rawBytes, i)
        local esc = ESCAPE_MAP[b]
        if esc then
            table.insert(parts, esc)
        else
            table.insert(parts, string.sub(rawBytes, i, i))
        end
    end
    return table.concat(parts)
end

function Codec.DecodeSafeBytes(safeStr)
    if not safeStr or safeStr == "" then return "" end
    local parts = {}
    local len = string.len(safeStr)
    local i = 1
    while i <= len do
        local b = string.byte(safeStr, i)
        if b == ESCAPE_BYTE then
            i = i + 1
            if i <= len then
                local escCode = string.byte(safeStr, i)
                local origByte = UNESCAPE_MAP[escCode] or escCode
                table.insert(parts, string.char(origByte))
            end
        else
            table.insert(parts, string.char(b))
        end
        i = i + 1
    end
    return table.concat(parts)
end

-- ============================================================================
-- 2. VarInt (Variable-length unsigned integer)
-- 0 .. 127        -> 1 byte
-- 128 .. 16383    -> 2 bytes
-- 16384 .. 2097151 -> 3 bytes
-- ============================================================================
function Codec.WriteVarInt(n)
    n = math.max(0, math.floor(tonumber(n) or 0))
    local bytes = {}
    while n >= 128 do
        local b = (n % 128) + 128
        table.insert(bytes, string.char(b))
        n = math.floor(n / 128)
    end
    table.insert(bytes, string.char(n))
    return table.concat(bytes)
end

function Codec.ReadVarInt(str, offset)
    offset = offset or 1
    local res = 0
    local shift = 1
    local len = string.len(str)
    while offset <= len do
        local b = string.byte(str, offset)
        offset = offset + 1
        res = res + ((b % 128) * shift)
        if b < 128 then
            return res, offset
        end
        shift = shift * 128
    end
    return res, offset
end

-- ============================================================================
-- 3. Binary Buffer Writer & Reader (Stream Builder)
-- ============================================================================
function Codec.NewWriter()
    local buf = {}
    local writer = {}

    function writer:WriteByte(b)
        table.insert(buf, string.char((tonumber(b) or 0) % 256))
        return self
    end

    function writer:WriteVarInt(n)
        table.insert(buf, Codec.WriteVarInt(n))
        return self
    end

    function writer:WriteUInt16(n)
        n = math.max(0, math.min(65535, math.floor(tonumber(n) or 0)))
        local b1 = n % 256
        local b2 = math.floor(n / 256) % 256
        table.insert(buf, string.char(b1, b2))
        return self
    end

    function writer:WriteUInt32(n)
        n = math.max(0, math.floor(tonumber(n) or 0))
        local b1 = n % 256
        local b2 = math.floor(n / 256) % 256
        local b3 = math.floor(n / 65536) % 256
        local b4 = math.floor(n / 16777216) % 256
        table.insert(buf, string.char(b1, b2, b3, b4))
        return self
    end

    function writer:WriteString(s)
        s = tostring(s or "")
        self:WriteVarInt(string.len(s))
        if string.len(s) > 0 then
            table.insert(buf, s)
        end
        return self
    end

    function writer:GetRaw()
        return table.concat(buf)
    end
    writer.GetBytes = writer.GetRaw

    function writer:GetSafePayload()
        return Codec.EncodeSafeBytes(table.concat(buf))
    end

    return writer
end

function Codec.NewReader(safePayload)
    local raw = Codec.DecodeSafeBytes(safePayload)
    local offset = 1
    local len = string.len(raw)
    local reader = {}

    function reader:HasBytes(n)
        n = n or 1
        return (offset + n - 1) <= len
    end

    function reader:ReadByte()
        if offset > len then return 0 end
        local b = string.byte(raw, offset)
        offset = offset + 1
        return b
    end

    function reader:ReadVarInt()
        local val, nextOff = Codec.ReadVarInt(raw, offset)
        offset = nextOff
        return val
    end

    function reader:ReadUInt16()
        if (offset + 1) > len then return 0 end
        local b1 = string.byte(raw, offset)
        local b2 = string.byte(raw, offset + 1)
        offset = offset + 2
        return b1 + (b2 * 256)
    end

    function reader:ReadUInt32()
        if (offset + 3) > len then return 0 end
        local b1 = string.byte(raw, offset)
        local b2 = string.byte(raw, offset + 1)
        local b3 = string.byte(raw, offset + 2)
        local b4 = string.byte(raw, offset + 3)
        offset = offset + 4
        return b1 + (b2 * 256) + (b3 * 65536) + (b4 * 16777216)
    end

    function reader:ReadString()
        local sLen = self:ReadVarInt()
        if sLen <= 0 then return "" end
        local sub = string.sub(raw, offset, offset + sLen - 1)
        offset = offset + sLen
        return sub
    end

    return reader
end

-- ============================================================================
-- 4. Native Zero-Dependency Compression Wrapper (GLF2 Dual-Stack)
-- Uses WoW 16001 C_EncodingUtil.CompressString (Deflate) + Codec.EncodeSafeBytes
-- Markers:
--   "~Z" = Deflate-compressed + SafeByte encoded (used when >= 120B and smaller)
--   "~R" = Raw passthrough on GLF2 (zero CPU overhead for short messages)
-- ============================================================================
function Codec.CompressPayload(rawStr)
    rawStr = rawStr or ""
    local rawLen = #rawStr
    if rawLen >= 120 and C_EncodingUtil and type(C_EncodingUtil.CompressString) == "function" then
        local ok, compressed = pcall(C_EncodingUtil.CompressString, rawStr)
        if ok and type(compressed) == "string" and #compressed > 0 then
            local safe = Codec.EncodeSafeBytes(compressed)
            if (#safe + 2) < (rawLen + 2) then
                return "~Z" .. safe, true
            end
        end
    end
    return "~R" .. rawStr, false
end

function Codec.DecompressPayload(encodedStr)
    if type(encodedStr) ~= "string" then return encodedStr, false end
    local tag = string.sub(encodedStr, 1, 2)
    if tag == "~Z" then
        local safe = string.sub(encodedStr, 3)
        local rawComp = Codec.DecodeSafeBytes(safe)
        if C_EncodingUtil and type(C_EncodingUtil.DecompressString) == "function" then
            local ok, decomp = pcall(C_EncodingUtil.DecompressString, rawComp)
            if ok and type(decomp) == "string" then
                return decomp, true
            end
        end
        return nil, true
    elseif tag == "~R" then
        return string.sub(encodedStr, 3), true
    end
    return encodedStr, false
end

return Codec
