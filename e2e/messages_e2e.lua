-- Full-mode end-to-end check for the messages terminal buffer.
--
-- Runs inside a real nvim window (not --headless), where the terminal
-- channel actually pumps output. Appends a marker, polls the buffer,
-- writes an OK/FAIL JSON result to the file named in E2E_RESULT_FILE,
-- and then closes the window.
--
--   E2E_RESULT_FILE=/tmp/out.json nvim -u NONE -i NONE -S e2e/messages_e2e.lua
--
-- If E2E_KEEP_OPEN is set, the window is left open after the result file is
-- written, showing the rendered buffer, so you can eyeball it.

local result_file = vim.env.E2E_RESULT_FILE
if not result_file then
    error("E2E_RESULT_FILE must be set")
end

package.path = "lua/?.lua;" .. package.path

local messages = require("devtools.messages")

local marker = "E2E-MARKER-" .. tostring(math.random(10000))
messages.append(marker)

local joined
for _ = 1, 100 do
    vim.wait(100)
    local lines = vim.api.nvim_buf_get_lines(messages.dump_bufnr, 0, -1, false)
    joined = table.concat(lines, "\n")
    if joined:find(marker, 1, true) then
        break
    end
    joined = nil
end

-- show the rendered buffer, like :Instances would
vim.api.nvim_win_set_buf(0, messages.dump_bufnr)

local result = {
    ok = joined ~= nil,
    marker = marker,
    ok_context = {
        buffer_lines = #vim.api.nvim_buf_get_lines(messages.dump_bufnr, 0, -1, false),
        buffer_valid = vim.api.nvim_buf_is_valid(messages.dump_bufnr),
    },
}

local file = io.open(result_file, "w")
if file then
    file:write(vim.json.encode(result))
    file:close()
end

if not vim.env.E2E_KEEP_OPEN then
    vim.schedule(function() vim.cmd("qa!") end)
end
