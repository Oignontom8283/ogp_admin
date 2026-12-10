-- Test entry point. The runner sets OGP_ROOT (this addon) and OGP_CORE_ROOT (ogp_core, which provides
-- the fake Garry's Mod environment in test/support/).

local root = assert(OGP_ROOT, "OGP_ROOT is not set")
local coreRoot = assert(OGP_CORE_ROOT, "OGP_CORE_ROOT is not set")
package.path = coreRoot .. "/test/support/?.lua;" .. root .. "/test/support/?.lua;" .. package.path

local T = require("framework")
local Mock = require("gmod_mock")

local suites = {
    "admin/test_server",
    "admin/test_window",
}

for _, name in ipairs(suites) do
    print(name)
    dofile(root .. "/test/" .. name .. ".lua")(T, Mock, root, coreRoot)
end

return T.run()
