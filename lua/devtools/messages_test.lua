local messages = require("devtools.messages")
local describe = require("devtools.tests.describe")

--- Count windows (across all tabs) displaying the messages buffer.
local function windows_showing(bufnr)
    return #vim.fn.win_findbuf(bufnr)
end

describe("ensure_open_in_new_tab", function()
    it("opens messages in a new tab when not visible", function()
        local tabs_before = vim.fn.tabpagenr("$")
        messages.ensure_open_in_new_tab()
        assert.is_true(messages.is_visible(messages.dump_bufnr))
        assert.are.equal(tabs_before + 1, vim.fn.tabpagenr("$"))
    end)

    it("stays put when already the lone window of the tab", function()
        local tabs_after = vim.fn.tabpagenr("$")
        messages.ensure_open_in_new_tab()
        assert.are.equal(tabs_after, vim.fn.tabpagenr("$"))
    end)

    it("co-opts an existing split into a new tab", function()
        -- put a scratch buffer next to the messages window in the current tab
        vim.api.nvim_command("vsplit")
        local scratch = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_win_set_buf(0, scratch)
        assert.is_true(messages.is_visible(messages.dump_bufnr))

        messages.ensure_open_in_new_tab()

        assert.is_true(messages.is_visible(messages.dump_bufnr))
        assert.are.equal(1, windows_showing(messages.dump_bufnr))

        -- scratch buffer is now in the original tab; nothing to assert beyond the plugin moving things
        vim.api.nvim_buf_delete(scratch, { force = true })
    end)
end)

describe("clear / open_append / get_ids", function()
    it("clear replaces the buffer and empties it", function()
        local old_bufnr = messages.dump_bufnr
        messages.append("hello-clear-test")
        messages.clear()
        assert.is_true(messages.dump_bufnr ~= old_bufnr)
        assert.is_true(not vim.api.nvim_buf_is_valid(old_bufnr))
        local lines = vim.api.nvim_buf_get_lines(messages.dump_bufnr, 0, -1, false)
        local joined = table.concat(lines, "\n")
        assert.is_false(joined:find("hello-clear-test", 1, true) ~= nil)
    end)

    it("open_append keeps the buffer visible and appends content", function()
        local ret = messages.open_append("marker-open-append")
        assert.are.equal(messages, ret)
        assert.is_true(messages.is_visible(messages.dump_bufnr))
        -- content lands via the terminal channel, so poll for it
        local marker = "marker-open-append"
        local found = vim.wait(5000, function()
            local lines = vim.api.nvim_buf_get_lines(messages.dump_bufnr, 0, -1, false)
            return table.concat(lines, "\n"):find(marker, 1, true) ~= nil
        end, 50)
        assert.is_true(found, "appended content did not land in the buffer")
    end)

    it("get_ids returns bufnr and a window id when visible", function()
        local bufnr, window_id = messages.get_ids()
        assert.are.equal(messages.dump_bufnr, bufnr)
        assert.is_not_nil(window_id)
        assert.are.equal(bufnr, vim.api.nvim_win_get_buf(window_id))
    end)
end)
