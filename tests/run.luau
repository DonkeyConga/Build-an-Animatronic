--!strict
-- Usage: lune run tests/run.luau [filter]
-- Each tests/*.spec.luau returns { [testName]: () -> () }.
local fs = require("@lune/fs")
local process = require("@lune/process")

local filter = process.args[1]

local files = {}
for _, name in fs.readDir("tests") do
	if name:match("%.spec%.luau$") and (filter == nil or name:find(filter, 1, true)) then
		table.insert(files, name)
	end
end
table.sort(files)

local pass, fail = 0, 0
local failures = {}

for _, file in files do
	local okLoad, suite = pcall(require, "./" .. file:gsub("%.luau$", ""))
	if not okLoad then
		fail += 1
		table.insert(failures, `{file}: failed to load: {suite}`)
		continue
	end
	local names = {}
	for testName in suite :: any do
		table.insert(names, testName)
	end
	table.sort(names)
	for _, testName in names do
		local ok, err = pcall((suite :: any)[testName])
		if ok then
			pass += 1
		else
			fail += 1
			table.insert(failures, `{file} > {testName}: {err}`)
		end
	end
end

for _, f in failures do
	print("FAIL " .. f)
end
print(`PASS {pass} / FAIL {fail}`)
if fail > 0 or #files == 0 then
	process.exit(1)
end
