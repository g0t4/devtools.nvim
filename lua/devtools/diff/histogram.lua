local M = {}

local function counts(lines, first, last)
    local hist = {}
    for i = first, last do
        local token = lines[i]
        hist[token] = (hist[token] or 0) + 1
    end
    return hist
end

-- Keep the first occurrence on each side when frequencies tie.
local function anchor(a, lo, hi, b, start, stop)
    local left, right = counts(a, lo, hi), counts(b, start, stop)
    local best, index = math.huge, nil
    for i = lo, hi do
        local token = a[i]
        if right[token] then
            local score = left[token] + right[token]
            if score < best then
                best, index = score, i
                if best == 2 then break end
            end
        end
    end
    if index then
        for j = start, stop do
            if b[j] == a[index] then return index, j end
        end
    end
end

function M.split_then_diff_lines(a, b)
    return M.diff(vim.split(a, '\n'), vim.split(b, '\n'))
end

--- Work on ranges. Copying recursive slices with unpack hits LuaJIT's
--- return-value limit on large buffers and exhausts the stack on long runs.
function M.diff(a, b, diffs)
    diffs = diffs or {}
    local pending = { { 1, #a, 1, #b } }
    while #pending > 0 do
        local lo, hi, start, stop = unpack(table.remove(pending))
        while lo <= hi and start <= stop and a[lo] == b[start] do
            diffs[#diffs + 1] = { '=', a[lo] }
            lo, start = lo + 1, start + 1
        end
        local i, j
        if lo <= hi and start <= stop then
            i, j = anchor(a, lo, hi, b, start, stop)
        end
        if i then
            -- The second range begins with the matching anchor.
            pending[#pending + 1] = { i, hi, j, stop }
            pending[#pending + 1] = { lo, i - 1, start, j - 1 }
        else
            for k = lo, hi do diffs[#diffs + 1] = { '-', a[k] } end
            for k = start, stop do diffs[#diffs + 1] = { '+', b[k] } end
        end
    end
    return diffs
end

return M
