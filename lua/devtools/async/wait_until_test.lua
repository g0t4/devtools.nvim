local describe = require("devtools.tests.describe")
local wait_until = require("devtools.async.wait_until")

describe("wait_until", function()
    it("returns true when the predicate is already true", function()
        assert.is_true(wait_until(function() return true end, { timeout = 10 }))
    end)

    it("returns true when the predicate flips during polling", function()
        local seen = 0
        wait_until(function()
            seen = seen + 1
            return seen >= 3
        end, { timeout = 500 })
        assert.is_true(seen >= 3)
    end)

    it("throws a descriptive error when the predicate never fires", function()
        assert.has_error(function()
            wait_until(function() return false end, { timeout = 10, message = "never happened" })
        end, "never happened")
    end)
end)
