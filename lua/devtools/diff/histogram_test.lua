local should = require('devtools.tests.should')
local histogram = require('devtools.diff.histogram')
local inspect = require('devtools.inspect')
local splitter = require('devtools.diff.splitter')
local describe = require('devtools.tests.describe')

describe('test using histogram diff', function()
    it('with lines', function()
        local A = {
            'foo',
            'the cow',
            'the cow',
            'baz',
        }
        local B = {
            'the cow',
            'qux the flux',
            'the cow',
            'baz',
        }

        local expected = {
            { '-', 'foo' },
            { '=', 'the cow' },
            { '+', 'qux the flux' },
            { '=', 'the cow' },
            { '=', 'baz' },
        }
        local diff = histogram.diff(A, B)

        -- FYI this is example of NOT pretty printing nicely
        --   needs indentation, for first level (at least)
        --   but second level down, probably best to show each table as 1 line
        -- inspect.pretty_print(diff)

        should.be_same(expected, diff)
    end)

    -- FYI run this file with:
    --    nvim --headless -c 'PlenaryBustedFile lua/devtools/diff/histogram_test.lua'

    it('diff stability - full example', function()
        local A = [[
            local function foo()
                print('foo')
            end
        ]]
        local B = [[
            local function bar()
                print('bar')
            end
        ]]
        local A_words = splitter.split_on_whitespace(A)
        -- inspect.pretty_print(A_words)
        local B_words = splitter.split_on_whitespace(B)
        local diff = histogram.diff(A_words, B_words)
        local expected_diff = {
            { '=', '' }, -- TODO why an empty chunk?
            { '=', '            ' },
            { '=', 'local' },
            { '=', ' ' },
            { '=', 'function' },
            { '=', ' ' },

            { '-', 'foo()' },
            { '+', 'bar()' },

            { '=', '\n                ' },

            { '-', "print('foo')" },
            { '+', "print('bar')" },

            { '=', '\n            ' },
            { '=', 'end' },
            { '=', '\n        ' },
        }
        should.be_same(expected_diff, diff)
    end)

    it('diff stability - first line only', function()
        local A = [[
            local function foo()]]
        local B = [[
            local function bar()]]
        local A_words = splitter.split_on_whitespace(A)
        -- inspect.pretty_print(A_words)
        local B_words = splitter.split_on_whitespace(B)
        local diff = histogram.diff(A_words, B_words)
        local expected_diff = {
            { '=', '' }, -- TODO why an empty chunk?
            { '=', '            ' },
            { '=', 'local' },
            { '=', ' ' },
            { '=', 'function' },
            { '=', ' ' },

            { '-', 'foo()' },
            { '+', 'bar()' },

        }
        should.be_same(expected_diff, diff)
    end)

    -- FYI need some better test cases to investigate diff stability, but it seems to be working
    it('diff stability - first two lines', function()
        local A = [[
            local function foo()
                print('foo')]]
        local B = [[
            local function bar()
                print('bar')]]
        local A_words = splitter.split_on_whitespace(A)
        -- inspect.pretty_print(A_words)
        local B_words = splitter.split_on_whitespace(B)
        local diff = histogram.diff(A_words, B_words)
        local expected_diff = {
            { '=', '' }, -- TODO why an empty chunk?
            { '=', '            ' },
            { '=', 'local' },
            { '=', ' ' },
            { '=', 'function' },
            { '=', ' ' },

            { '-', 'foo()' },
            { '+', 'bar()' },

            { '=', '\n                ' },

            { '-', "print('foo')" },
            { '+', "print('bar')" },
        }
        should.be_same(expected_diff, diff)
    end)
end)

it('handles large buffers and repeated lines without recursive unpack', function()
    local a, b = {}, {}
    for i = 1, 10000 do a[i], b[i] = 'end', 'end' end
    b[5000] = 'new'
    local diff = histogram.diff(a, b)
    local left, right = {}, {}
    for _, change in ipairs(diff) do
        if change[1] ~= '+' then left[#left + 1] = change[2] end
        if change[1] ~= '-' then right[#right + 1] = change[2] end
    end
    should.be_same(a, left)
    should.be_same(b, right)
end)
