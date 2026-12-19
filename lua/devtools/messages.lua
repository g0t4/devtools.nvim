local ansi = require('devtools.ansi')
local inspect = require('devtools.inspect')


-- * DumpBuffer module
local M = {}
local messages = M

local default_messages_options = {
    open_on_startup = false,
}

function M.setup(opts)
    opts.messages = opts.messages or default_messages_options

    vim.keymap.set('n', '<leader>mc', M.clear)
    vim.keymap.set('n', '<leader>mcc', function()
        M.clear()
        -- ALSO clear builtin :messages
        vim.cmd(":messages clear")

        -- ALSO clear log scrollback
        local logger = require("devtools.logs.logger")
        logger.clear_scrollback_for_all_loggers()
    end)
    -- show messages
    vim.keymap.set('n', '<leader>mm', function()
        -- FYI cannot get to work with vim.cmd(":messages").... but this worked:
        vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(":messages<CR>", true, false, true), 'n', false)
        --             '<C-\\><C-n>:messages<CR>', true, true, true), 't', false)
    end)
    vim.keymap.set('n', '<leader>mo', function()
        M.ensure_open()
    end)

    if opts.messages.open_on_startup then
        -- open messages automatically for testing
        vim.schedule(function()
            M.ensure_open()
        end)
    end

    -- ideas:
    --  keymap to copy :messages to messages buffer?
    --  curious... is there an event for when :messages arrive... at least smth with text changed right?
end

function format_dump(value)
    -- TODO! merge in inspect now that its in devtools with this
    local type = type(value)
    if type == "table" then
        return vim.inspect(value)
    elseif type == "string" then
        if value:len() > 0 then
            return value
        end
        return "'' -- empty string"
    elseif type == "userdata" then
        if value.sexpr and value.root then
            -- * treesitter node
            -- TODO split out these userdata handlers into a chain (list) and keep this simple
            local info = {
                named = value:named(),
                sexpr = value:sexpr(),
                -- root = value:root(),
                type = value:type(),
            }
            local text = vim.treesitter.get_node_text(value, 0)
            local last = ""
            if not text:find("\n") then
                info.text = text
            else
                -- only need to break it out if its multiple lines so we can see lines and not \n
                last = "\n\nText: " .. text
            end
            return "~= treesitter node: " .. vim.inspect(info) .. last
        end

        local mt = getmetatable(value)
        local index = mt.__index
        local what = {}
        for k, v in pairs(index) do
            table.insert(what, k .. " = " .. format_dump(v))
        end
        return "userdata: (unknown)\n\nHere are keys for on its index" .. table.concat(what, ", ")
    end

    return vim.inspect(value)
end

-- FYI if you want an nvim user_command that takes a lua expression
--    and it gets the evaluated value... this is how you can do it
--

---@param opts table
---@param is_run boolean|nil
local function dump_command(opts, is_run)
    M.ensure_open()
    if is_run then
        M.header(":Run " .. opts.args)
    else
        M.header(":Dump " .. opts.args)
    end

    -- FYI should only be one expression
    --   there wouldn't be completion for multiple
    --   what would a commma mean?
    --   conversely, can pass a table for multiple expressions

    -- helpers to be able to use in the selected lines
    local env_overrides = {
        -- override print so it goes to the buffer
        "local print = require('devtools.messages').append",
        -- make messages module available
        "local messages = require('devtools.messages')",
        "local append = messages.append",
        "local inspect = require('devtools.inspect')",
        "local ansi = require('devtools.ansi')",
        "local bat_dump = messages.bat_dump",
        "local bat_inspect = inspect.bat_inspect",
    }

    -- * evaluate lua expression (if passed)
    if opts.args ~= "" then
        table.insert(env_overrides, "return " .. opts.args)
        local chunk, err = load(table.concat(env_overrides, "\n"))
        if not chunk then
            M.append(ansi.red("Invalid expression: " .. err))
            return
        end
        local ok, result = pcall(chunk)
        if not ok then
            M.append(ansi.red("Error during evaluation: " .. result))
        end

        if is_run then
            -- do not show result of expression if just using Run...
            --    :Dump is to :Run
            --         what
            --    := is to :lua
            --
            -- run just runs the lua code... i.e. if it has prints then there's no need for logging the result (and logging might be undesirable, i.e. logging messages.append() logs the messages object b/c its a chained interface)
            return
        end
        M.append(format_dump(result))
    end

    -- * evaluate selected lines (too or alone)
    if opts.range > 0 then
        -- opts.range == 1 => start line passed, end line is set to start too
        -- opts.range == 2 => start and end lines passed

        local start_line = opts.line2
        local end_line = opts.line2
        -- M.header("opts:")
        -- M.append(vim.inspect(opts))
        local selected_lines = vim.api.nvim_buf_get_lines(0, start_line - 1, end_line, false)
        messages.header("Dump w/ selected lines:")
        for _, line in ipairs(selected_lines) do
            M.append(line)
        end

        local script = table.concat(env_overrides, "\n")
            .. "\n" .. table.concat(selected_lines, "\n")

        local chunk, err = load(script)
        if not chunk then
            M.append(ansi.red("Invalid script: " .. err))
            return
        end
        M.append("Evaluating...")
        local ok, result = pcall(chunk)
        if ok then
            -- success in green
            M.append(ansi.green("Result:"))
        else
            -- show failures in red (i.e. put `prin(1)` in a buffer and run Dump on it)
            M.append(ansi.red("Error during evaluation: "))
        end
        M.append(format_dump(result))

        -- careful, this borderline crosses into what iron.nvim does
        --  however, iron.nvim has no way of running code inside the vim runtime
        --  so this is justifiable to a degree
    end

    -- b/c I used dump command, should I focus the window? lets not for now
end

local function run_command(opts)
    dump_command(opts, true)
end

vim.api.nvim_create_user_command("Dump", dump_command, {
    range = true,
    nargs = '*',
    complete = "lua", -- completes like using :lua command!
})
vim.api.nvim_create_user_command("Run", run_command, {
    range = true,
    nargs = '*',
    complete = "lua", -- completes like using :lua command!
})


function copy_to_clipboard(text)
    vim.fn.setreg("+", text, "c")
end

function pbcopy_command(opts)
    if opts.args ~= "" then
        local chunk, err = loadstring("return " .. opts.args)
        if not chunk then
            M.append(ansi.red("Invalid expression: " .. err))
            return
        end
        local ok, result = pcall(chunk)
        if not ok then
            M.append(ansi.red("Error during evaluation: " .. result))
        end

        -- also dump to messages for troubleshooting
        M.header(":Pbcopy " .. opts.args)
        M.append(format_dump(result))
        copy_to_clipboard(result)
    end
end

function copy_path_of_current_file()
    pbcopy_command({ args = 'vim.fn.expand("%")' })
end

vim.api.nvim_create_user_command("DevCopyRelativePath", copy_path_of_current_file, {})

function copy_cmdline()
    local line = vim.fn.getcmdline()
    copy_to_clipboard(line)
end

-- use ctrl-y as backup... maybe I should have m-k as kill too?
vim.keymap.set('c', '<C-y>', copy_cmdline)
vim.keymap.set('c', '<M-k>', copy_cmdline)
-- i use esc-k in my shells to "kill_all_lines" ... and i use alt+k in shells... so lets use that since esc-k won't work without delaying recognizing escape alone and i don't want that

vim.api.nvim_create_user_command("Pbcopy", pbcopy_command, {
    range = true,
    nargs = '*',
    complete = "lua", -- completes like using :lua command!
})

-- abbreviated version of Dump, to be as easy as :=
vim.api.nvim_create_user_command("D", dump_command, {
    nargs = '*',
    complete = "lua", -- completes like using :lua command!
})

M.dump_bufnr = nil
M.dump_channel = nil

vim.api.nvim_create_autocmd("VimLeavePre", {
    callback = function()
        -- FYI if this happens AFTER session save autocmd (also triggers on VimLeavePre) then the BufferDump will still restore...
        --   lets deal with that if it happens as it will be obvious... for now the order works out fine
        --   Alternative is to call this from werkspace VimLeavePre to ensure its called in right order
        for _, buf in ipairs(vim.api.nvim_list_bufs()) do
            if vim.api.nvim_buf_get_name(buf):match("buffer_dump") then
                vim.api.nvim_buf_delete(buf, { force = true })
            end
        end
    end,
})

---@return integer|nil # first window_id for buffer
local function window_id_for_buffer(bufnr)
    local window_ids = vim.fn.win_findbuf(bufnr)
    -- FYI list is empty if no matches
    return window_ids[1]
end

function M.is_visible(bufnr)
    local window_id = window_id_for_buffer(bufnr)
    return window_id ~= nil
end

--- does not open the buffer
--- only creates it if it doesn't already exist
local function ensure_buffer_exists()
    if M.dump_bufnr ~= nil then
        return
    end
    M.create_new_buffer()
    vim.api.nvim_buf_set_name(M.dump_bufnr, 'buffer_dump')
end

-- TODO if this works then hide as local func (put above)
function M.create_new_buffer()
    M.dump_bufnr = vim.api.nvim_create_buf(true, false) -- listed, scratch

    -- * terminal backing:
    -- inspired by `:h TermHl` which also explains the following:
    -- by default, there's no external process
    --   instead it echos input to its STDOUT
    --   STDOUT connects to the buffer so you can see the output in the buffer
    -- KEEP IN MIND: there is no shell running, nor anything else
    --   that would have to be started too, and then connected
    M.dump_channel = vim.api.nvim_open_term(M.dump_bufnr, {})
    -- why use a temrinal window?
    --   doesn't have scroll issues like regular buffer
    --   not stuck with scroll until last line in buffer is at topline)
    --   supports ansi color sequences (from my inspect helper)
    --
    -- set modifiable, so I can programatically change (i.e. clear) the buffer
    --   otherwise, by default, terminal buffers are not modifiable
    vim.api.nvim_set_option_value('modifiable', true, { buf = M.dump_bufnr })

    -- -- * non-terminal backing:
    -- -- set nofile to avoid saving on quit
    -- vim.api.nvim_set_option_value('buftype', 'nofile', { buf = dump_bufnr })

    -- ensure listed w/ name:
    --   I want users to easily find it should they want to
    vim.api.nvim_set_option_value('buflisted', true, { buf = M.dump_bufnr })
    --
    -- markdown would be nice to have but it snags and causes failures when I :Dump stuff that doesn't align well (didn't repro this but it happens when dumping pretty printed object IIRC)
    -- also, tables work in the markdown preview mode (shows columns aligned and spaced out but often the last row or two doesn't render into the table
    -- lets just stay away for now... if anything maybe I can build my own renderer to enhance some output from Dump?
    -- vim.bo[M.dump_bufnr].filetype = 'markdown'
end

local function ensure_buffer_is_open()
    ensure_buffer_exists()

    -- TODO! test this works here after creating buffer (before opening it in a window)
    -- note the current window so I can switch back to it when done opening the buffer/window
    local original_window_id = vim.api.nvim_get_current_win()

    -- ensure buffer is visible
    if not M.is_visible(M.dump_bufnr) then
        vim.api.nvim_command("vsplit")
        vim.api.nvim_win_set_buf(0, M.dump_bufnr)
    end

    vim.api.nvim_set_current_win(original_window_id)
end

function M.execute_in_dump_window(command)
    local dump_window_id = window_id_for_buffer(M.dump_bufnr)
    if dump_window_id == nil then
        return
    end
    vim.fn.win_execute(dump_window_id, command)
end

function M.scroll_back_before_last_append()
    -- FYI I am not sure I like this as is... but for now it can undo scroll to bottom and there's no flicker
    --   TODO probably need to add parameter to append so it doesn't scroll to bottom if set
    -- jumps back to start of append
    messages.execute_in_dump_window("2normal <C-O>")
end

local function scroll_to_bottom()
    -- if window is open, scroll to bottom
    M.execute_in_dump_window("normal G")
end

local function dump_background(...)
    -- TMP this is not here long term, just for now since my original code all assumes buffer opens if not already
    ensure_buffer_exists()
    assert(M.dump_bufnr ~= nil)

    local args = { ... }
    for _, arg in ipairs(args) do
        if type(arg) ~= "string" then
            -- inspect anything that isn't a string... inspect returns a string
            arg = vim.inspect(arg)
        end


        -- * append new content
        -- ** terminal buffers:
        -- send output to terminal, so it processes the ANSI color sequences
        -- and output comes over STDOUT back to the buffer
        -- vim.api.nvim_chan_send(dump_channel, table.concat(formatted_args, "\n") .. "\n")
        vim.api.nvim_chan_send(M.dump_channel, arg .. "\n")

        -- * non-terminal backing:
        -- FYI had to split on "\n" for each arg too, so every line is separate
        --   vim.api.nvim_buf_set_lines(dump_bufnr, -1, -1, false, lines)
        -- OR can try using nvim_buf_
        --   vim.api.nvim_buf_set_text(dump_bufnr, -1, 0, { arg })
        -- FYI, this can still work on a terminal backed buffer, if it is modifiable
        --   issue is it won't go through the terminal instance for ANSI color sequences to work
    end

    scroll_to_bottom()
end

function M.header(...)
    ensure_buffer_exists()

    local header = string.format("%s", table.concat({ ... }, " "))
    header = "---------- " .. header .. " ----------"
    dump_background(ansi.green(header))

    return M
end

function M.divider(...)
    ensure_buffer_exists()

    local header = string.format("%s", table.concat({ ... }, " "))
    header = "--------------------------------------------------------------------------------------"
    dump_background(ansi.green(header))

    return M
end

function M.clear()
    if M.dump_bufnr == nil then
        return
    end

    -- PRN if still have trouble clearing... try my approach from iron.nvim:
    -- -- 1. iron.nvim clear_repl does:
    -- -- https://github.com/g0t4/iron.nvim/blob/6d911ee/lua/iron/core.lua#L156
    -- vim.fn.chansend(meta.job, string.char(12))
    --
    -- -- 2. then I added this in my nvim config:
    -- -- https://github.com/g0t4/dotfiles/blob/04db401e/.config/nvim/lua/plugins/terminals.lua#L154-L157
    -- local sb = vim.bo[meta.bufnr].scrollback
    -- vim.bo[meta.bufnr].scrollback = 1
    -- vim.bo[meta.bufnr].scrollback = sb
    --
    -- BUT, for now recreate is working fine so lets use that

    -- recreate the buffer to clear it?
    local old_dump_bufnr = M.dump_bufnr
    --
    M.create_new_buffer()
    --
    if M.is_visible(old_dump_bufnr) then
        -- if buffer was open, then reuse the same window
        -- if it wasn't then this is all in the background
        local win_id = window_id_for_buffer(old_dump_bufnr)
        if win_id == nil then
            error("unexpected, window id not found for old buffer during messages clear, this should not happen")
            return
        end
        vim.api.nvim_win_set_buf(win_id, M.dump_bufnr)
    end
    --
    -- close the old buffer
    vim.api.nvim_buf_delete(old_dump_bufnr, { force = true })
    --
    -- set name now that old is closed
    --   cannot set this before old replaced... chicken and egg
    --   otherwise I'd prefer create_new_buffer do this
    --   FYI name used to close old buffer so it doesn't get captured in werkspace session save
    vim.api.nvim_buf_set_name(M.dump_bufnr, 'buffer_dump')

    -- FYI this seemed to work at first, but its buggy...
    --   when I log after a clear, it will show old text too
    -- vim.api.nvim_buf_set_lines(M.dump_bufnr, 0, -1, false, {})

    -- FYI also tried but it won't clear scrollback (just like issue w/ term buffer hooked up to a shell)
    -- vim.api.nvim_chan_send(M.dump_channel, '\x1bc') -- ANSI reset (ESC c)

    return M
end

function M.bat_dump(object)
    M.append(inspect.bat_inspect(object))
end

function M.append(...)
    -- assume buffer is open (or explicitly closed) and its fine to append w/o a care for showing it
    dump_background(...)

    return M
end


-- * tables: vanilla-markdown table rendering
---@class TableData
---@field headers? string[]
---@field rows? string[][]

---@param cell any
---@return string
local function escape_cell(cell)
    return tostring(cell)
        :gsub("\\", "\\\\")
        :gsub("|", "\\|")
        :gsub("[\r\n]+", "<br>")
end

--- Render a TableData to padded vanilla-markdown table lines
---@param table_data TableData
---@return string[]
local function format_table_lines(table_data)
    local headers = table_data.headers or {}
    local rows = table_data.rows or {}
    local col_count = math.max(#headers, 0)
    for _, row in ipairs(rows) do
        col_count = math.max(col_count, #row)
    end

    local widths = {}
    for col = 1, col_count do
        widths[col] = 3
    end
    for col, header in ipairs(headers) do
        local escaped = escape_cell(header)
        widths[col] = math.max(widths[col], #escaped)
    end
    for _, row in ipairs(rows) do
        for col, cell in ipairs(row) do
            local escaped = escape_cell(cell)
            widths[col] = math.max(widths[col] or 3, #escaped)
        end
    end

    local function pad(text, col)
        local cell = escape_cell(text)
        local padding = widths[col] - #cell
        return cell .. (padding > 0 and string.rep(" ", padding) or "")
    end

    local lines = {}
    local header_cells = {}
    for col = 1, col_count do
        header_cells[col] = pad(headers[col] or "", col)
    end
    table.insert(lines, "| " .. table.concat(header_cells, " | ") .. " |")

    local dashes = {}
    for col = 1, col_count do
        dashes[col] = string.rep("-", widths[col])
    end
    table.insert(lines, "| " .. table.concat(dashes, " | ") .. " |")

    for _, row in ipairs(rows) do
        local cells = {}
        for col = 1, col_count do
            cells[col] = pad(row[col] or "", col)
        end
        table.insert(lines, "| " .. table.concat(cells, " | ") .. " |")
    end

    return lines
end

--- Drop trailing empty lines so the table lands directly after the content.
local function trim_trailing_empty_lines()
    if M.dump_bufnr == nil then
        return
    end
    local line_count = vim.api.nvim_buf_line_count(M.dump_bufnr)
    while line_count > 1 do
        local last_line = vim.api.nvim_buf_get_lines(M.dump_bufnr, line_count - 1, line_count, false)[1]
        if last_line == "" then
            vim.api.nvim_buf_set_lines(M.dump_bufnr, line_count - 1, line_count, false, {})
            line_count = line_count - 1
        else
            break
        end
    end
end

--- Wait for pending terminal echo (from earlier appends) to settle so table
--- writes (direct buffer lines) don't race with it.
local function wait_for_stable_buffer(timeout_ms)
    if M.dump_bufnr == nil then
        return false
    end
    local last = nil
    local stable_polls = 0
    return vim.wait(timeout_ms or 5000, function()
        local line_count = vim.api.nvim_buf_line_count(M.dump_bufnr)
        if line_count == last then
            stable_polls = stable_polls + 1
        else
            stable_polls = 0
            last = line_count
        end
        return stable_polls >= 2
    end, 50)
end

---@param start_base0 integer
---@param line_count integer
---@return { lines_base0: { start_line: integer, end_line: integer }, lines_base1: { start_line: integer, end_line: integer } }
local function table_offsets(start_base0, line_count)
    return {
        lines_base0 = { start_line = start_base0, end_line = start_base0 + line_count - 1 },
        lines_base1 = { start_line = start_base0 + 1, end_line = start_base0 + line_count },
    }
end

--- Append a table and return its line offsets (base0 and base1) for later updates.
---@param table_data TableData
---@return { lines_base0: { start_line: integer, end_line: integer }, lines_base1: { start_line: integer, end_line: integer } }|nil offsets, nil if buffer unavailable
function M.append_table(table_data)
    ensure_buffer_exists()
    if M.dump_bufnr == nil then
        return nil
    end

    wait_for_stable_buffer()
    trim_trailing_empty_lines()
    local lines = format_table_lines(table_data)
    local start_base0 = vim.api.nvim_buf_line_count(M.dump_bufnr)
    -- insert at the end of the buffer without going through the terminal
    --   (direct buffer writes keep table offsets stable and allow in-place updates)
    vim.api.nvim_buf_set_lines(M.dump_bufnr, start_base0, start_base0, false, lines)
    scroll_to_bottom()

    return table_offsets(start_base0, #lines)
end

--- Replace the existing table lines with a re-rendered version of new_table.
---@param offsets { lines_base0: { start_line: integer, end_line: integer }, lines_base1: { start_line: integer, end_line: integer } }
---@param new_table TableData
---@return { lines_base0: { start_line: integer, end_line: integer }, lines_base1: { start_line: integer, end_line: integer } }|nil offsets, nil on failure
function M.update_table(offsets, new_table)
    if M.dump_bufnr == nil or offsets == nil then
        return nil
    end

    wait_for_stable_buffer()

    local start_base0 = offsets.lines_base0.start_line
    local end_base0 = offsets.lines_base0.end_line
    if start_base0 < 0 or end_base0 < start_base0 then
        return nil
    end

    local lines = format_table_lines(new_table)
    vim.api.nvim_buf_set_lines(M.dump_bufnr, start_base0, end_base0 + 1, false, lines)
    scroll_to_bottom()

    return table_offsets(start_base0, #lines)
end

function M.ensure_open()
    ensure_buffer_is_open()

    return M
end

--- Open messages in a new tab only if not already open; returns M either way.
function M.ensure_open_in_new_tab()
    ensure_buffer_exists()

    -- If the current tab is a lone messages window, stay there.
    local windows = vim.api.nvim_list_wins()
    if #windows == 1 and vim.api.nvim_win_get_buf(windows[1]) == M.dump_bufnr then
        return M
    end

    -- Otherwise force the buffer into a fresh tab: close any windows showing it.
    for _, window_id in ipairs(windows) do
        if vim.api.nvim_win_get_buf(window_id) == M.dump_bufnr then
            vim.api.nvim_win_close(window_id, true)
        end
    end

    vim.cmd("tabnew")
    vim.api.nvim_win_set_buf(0, M.dump_bufnr)

    return M
end

-- Ensure the message window is closed if open.
function M.ensure_closed()
    -- If the buffer exists and is visible in any window, close that window.
    if M.is_visible(M.dump_bufnr) then
        -- Find the window displaying the buffer and close it.
        local wins = vim.api.nvim_list_wins()
        for _, win in ipairs(wins) do
            if vim.api.nvim_win_get_buf(win) == M.dump_bufnr then
                vim.api.nvim_win_close(win, true)
                break
            end
        end
    end
    return M
end

-- FYI I hate this name but it works for now
function M.open_append(...)
    ensure_buffer_is_open()
    dump_background(...)

    return M
end

---@return integer|nil bufnr, integer|nil window_id
function M.get_ids()
    if M.dump_bufnr == nil then
        return nil, nil
    end
    -- for special cases where I just wanna reuse this buffer
    -- probably shouldn't be using it for other things :)
    return M.dump_bufnr, window_id_for_buffer(M.dump_bufnr)
end

return M
