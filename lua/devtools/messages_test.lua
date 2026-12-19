local messages = require("devtools.messages")
local describe = require("devtools.tests.describe")

describe("ensure_open_in_new_tab", function()
    local tabs_before

    it("opens messages in a new tab when not visible", function()
        tabs_before = vim.fn.tabpagenr("$")
        messages.ensure_open_in_new_tab()
        assert.is_true(messages.is_visible(messages.dump_bufnr))
        assert.are.equal(tabs_before + 1, vim.fn.tabpagenr("$"))
    end)

    it("does nothing when already visible", function()
        local tabs_after = vim.fn.tabpagenr("$")
        messages.ensure_open_in_new_tab()
        assert.are.equal(tabs_after, vim.fn.tabpagenr("$"))
    end)
end)
