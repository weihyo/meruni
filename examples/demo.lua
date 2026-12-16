-- Check the interpreter before loading an ABI-specific module.
if os.getenv('MERUNI_REQUIRE_LUA54') then
  assert(_VERSION == 'Lua 5.4', 'LUA54 must run Lua 5.4')
else
  assert(jit or _VERSION == 'Lua 5.4', 'expected LuaJIT or Lua 5.4')
end
-- An explicit LuaJIT asset path works without renaming it or changing package.cpath.
local meruni
if arg and arg[1] then
  assert(jit, 'standalone assets require LuaJIT')
  meruni = assert(package.loadlib(arg[1], 'luaopen_meruni_native'))()
else
  meruni = require('meruni_native')
end

local function read(path)
  local file = assert(io.open(path, 'rb'))
  local input = file:read('*a')
  file:close()
  return input
end

local function display(frame)
  assert(not frame.error, frame.error and frame.error.message)
  print('width\t' .. frame.width)
  for _, line in ipairs(frame.lines) do
    local pieces = {}
    print('line\t' .. line.text)
    for j, span in ipairs(line.spans) do
      pieces[j] = line.text:sub(span[1] + 1, span[2])
      print('span\t' .. span[3] .. '\t' .. pieces[j])
    end
    assert(table.concat(pieces) == line.text)
  end
end

local function narrow(doc)
  local bad = doc:layout({columns = 1})
  assert(bad.error.code == 'no_fit' and bad.error.columns == 1)
  print('error\t' .. bad.error.code .. '\t' .. bad.error.message)
end

local source = read('fixtures/request.mmd')
local diagram = meruni.parse(source)
for _, columns in ipairs({27, 26, 120}) do
  local layout = diagram:layout({columns = columns, rows = 3})
  local edge = diagram:elementsAt(source:find('-->', 1, true) - 1)[1]
  local point = layout:element(edge.id).regions[1].rect
  assert(layout:hitTest(point.x, point.y).ids[1] == edge.id)
  local frame = layout:render()
  assert(layout:size().width == math.min(columns, 27))
  layout:close()
  display(frame)
end
narrow(diagram)
diagram:close()
diagram:close()
assert(diagram:layout().error.code == 'invalid_argument')

local function metadata(frame, input)
  for _, notice in ipairs(frame.diagnostics) do
    local prefix = ''
    if notice.range then
      local _, lines = input:sub(1, notice.range.start):gsub('\n', '')
      prefix = 'line ' .. (lines + 1) .. ': '
    end
    print('warning\t' .. prefix .. notice.message)
  end
  local records = {}
  for _, def in ipairs(frame.definitions) do
    for _, prop in ipairs(def.properties) do
      table.insert(records, table.concat({'classDef', def.name, prop[1], prop[2]}, '\t'))
    end
  end
  table.sort(records)
  for _, record in ipairs(records) do print(record) end
  for i, line in ipairs(frame.lines) do
    for j, span in ipairs(line.spans) do
      if span[4] then
        local style = frame.styles[span[4] + 1]
        print(string.format('spanMetadata\t%d\t%d\t%s\t%s', i - 1, j - 1, table.concat(style.classes, ','), style.href or ''))
      end
    end
  end
end
for _, manifest in ipairs({'fixtures/diagrams.txt', 'fixtures/syntax.txt'}) do
  for name in io.lines(manifest) do
    local input = read('fixtures/' .. name .. '.mmd')
    local doc = meruni.parse(input)
    local frame = doc:render({columns = 120})
    print('diagram\t' .. name)
    display(frame)
    metadata(frame, input)
    narrow(doc)
    doc:close()
  end
end
