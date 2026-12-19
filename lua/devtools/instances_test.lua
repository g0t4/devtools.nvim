local instances = require("devtools.instances")
local describe = require("devtools.tests.describe")

describe("shorten_repo_path", function()
    local home = vim.fn.expand("~")

    it("returns org/name for a repo root", function()
        local result = instances.shorten_repo_path(home .. "/repos/github/g0t4/devtools.nvim")
        assert.are.equal("g0t4/devtools.nvim", result)
    end)

    it("returns org/name for a nested path inside a repo", function()
        local result = instances.shorten_repo_path(home .. "/repos/github/g0t4/devtools.nvim/lua/devtools/instances.lua")
        assert.are.equal("g0t4/devtools.nvim", result)
    end)

    it("handles different hosts and orgs", function()
        local result = instances.shorten_repo_path(home .. "/repos/gitlab/some-org/some-repo")
        assert.are.equal("some-org/some-repo", result)
    end)

    it("leaves non-repo paths unchanged", function()
        local path = home .. "/repos/github"
        assert.are.equal(path, instances.shorten_repo_path(path))
    end)

    it("leaves paths outside ~/repos unchanged", function()
        local path = "/tmp/scratch/repo"
        assert.are.equal(path, instances.shorten_repo_path(path))
    end)

    it("does not match a path merely containing /repos/", function()
        local path = home .. "/documents/repos/github/g0t4/evil"
        assert.are.equal(path, instances.shorten_repo_path(path))
    end)
end)
