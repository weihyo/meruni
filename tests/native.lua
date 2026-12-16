-- Run with nvim --clean --headless -u NONE -i NONE -n -l tests/native.lua.
local ffi = require('ffi')
local function read(path)
  local f = assert(io.open(path, 'rb'))
  local text = f:read('*a')
  f:close()
  return text
end
-- Read the installed API, not a second hand-maintained list of FFI signatures.
local header = read('zig-out/include/meruni.h')
ffi.cdef(assert(header:match('(typedef struct meruni_diagram.-)\n#ifdef __cplusplus')))
local windows = ffi.os == 'Windows'
local cli = windows and './zig-out/bin/meruni.exe' or './zig-out/bin/meruni'
local lib = ffi.load(windows and './zig-out/bin/meruni.dll' or './zig-out/lib/libmeruni.' .. (ffi.os == 'OSX' and 'dylib' or 'so'))
package.cpath = windows and './zig-out/bin/?.dll' or './zig-out/lib/?.so'
local native = require('meruni_native')
local function str(s) return ffi.string(s.ptr, s.len) end
local function range(r) return {start = tonumber(r.start), ['end'] = tonumber(r['end'])} end
local function size(s) return {width = tonumber(s.width), height = tonumber(s.height)} end
local function equal(a, b, name)
  if not vim.deep_equal(a, b) then error(name .. ': ' .. vim.inspect({actual = a, expected = b})) end
end
local function failure(e)
  local err = {stage = str(e.stage), code = str(e.code), message = str(e.message)}
  if e.has_range ~= 0 then err.range = range(e.range) end
  for _, key in ipairs({'columns', 'rows', 'maximum'}) do
    if e['has_' .. key] ~= 0 then err[key] = tonumber(e[key]) end
  end
  for _, key in ipairs({'expected', 'resource'}) do
    if e[key].len > 0 then err[key] = str(e[key]) end
  end
  return {error = err}
end

local function inspect_frame(f)
  local result = size(lib.meruni_frame_size(f))
  result.lines, result.styles, result.definitions, result.diagnostics = {}, {}, {}, {}
  local line, span = ffi.new('meruni_line'), ffi.new('meruni_span')
  for y = 0, result.height - 1 do
    assert(lib.meruni_frame_line(f, y, line) == 1)
    local row = {text = str(line.text), spans = {}}
    for i = 0, tonumber(line.span_count) - 1 do
      assert(lib.meruni_frame_span(f, y, i, span) == 1)
      local s = {tonumber(span.start), tonumber(span['end']), str(span.role)}
      if span.style ~= 4294967295 then s[4] = tonumber(span.style) end
      table.insert(row.spans, s)
    end
    assert(lib.meruni_frame_span(f, y, line.span_count, span) == 0)
    table.insert(result.lines, row)
  end
  assert(lib.meruni_frame_line(f, result.height, line) == 0)
  local style, class = ffi.new('meruni_style'), ffi.new('meruni_string')
  for i = 0, tonumber(lib.meruni_frame_style_count(f)) - 1 do
    assert(lib.meruni_frame_style(f, i, style) == 1)
    local s = {classes = {}}
    if style.href.len > 0 then s.href = str(style.href) end
    for j = 0, tonumber(style.class_count) - 1 do
      assert(lib.meruni_frame_class(f, i, j, class) == 1)
      table.insert(s.classes, str(class))
    end
    table.insert(result.styles, s)
  end
  local def, prop = ffi.new('meruni_definition'), ffi.new('meruni_property')
  for i = 0, tonumber(lib.meruni_frame_definition_count(f)) - 1 do
    assert(lib.meruni_frame_definition(f, i, def) == 1)
    local d = {name = str(def.name), properties = {}}
    for j = 0, tonumber(def.property_count) - 1 do
      assert(lib.meruni_frame_property(f, i, j, prop) == 1)
      table.insert(d.properties, {str(prop.name), str(prop.value)})
    end
    table.insert(result.definitions, d)
  end
  local diag = ffi.new('meruni_diagnostic')
  while lib.meruni_frame_diagnostic(f, #result.diagnostics, diag) == 1 do
    local d = {kind = str(diag.kind), message = str(diag.message)}
    if diag.has_range ~= 0 then d.range = range(diag.range) end
    table.insert(result.diagnostics, d)
  end
  return result
end

local opts = ffi.new('meruni_options')
local err = ffi.new('meruni_failure')
local out = ffi.new('meruni_frame *[1]')
local function render(source, columns)
  lib.meruni_options_init(opts)
  opts.columns, opts.has_columns = columns, 1
  if lib.meruni_render(source, #source, opts, out, err) == 0 then
    assert(out[0] == nil)
    return failure(err)
  end
  local frame = inspect_frame(out[0])
  lib.meruni_frame_release(out[0])
  return frame
end

local count = 0
local function check(name, columns)
  local file = 'fixtures/' .. name .. '.mmd'
  local source = read(file)
  local child = vim.system({cli, '--json', '--columns', tostring(columns), file}):wait()
  local reply = vim.json.decode(child.stdout)
  assert(reply.protocol_version == 2 and child.code == (reply.error and 2 or 0))
  local expected = reply.frame or {error = reply.error}
  equal(render(source, columns), expected, name .. ' C')
  equal(native.render(source, {columns = columns}), expected, name .. ' LuaJIT')
  count = count + 1
end
for _, list in ipairs({'diagrams.txt', 'syntax.txt'}) do
  for name in read('fixtures/' .. list):gmatch('%S+') do
    check(name, 120)
    check(name, 1)
  end
end
for _, width in ipairs({1, 26, 27, 120}) do check('request', width) end

local source = read('fixtures/request.mmd')
local function compare_path(handle, id, segments)
  local path, seg = ffi.new('meruni_path_cursor'), ffi.new('meruni_segment')
  for _, segment in ipairs(segments) do
    assert(lib.meruni_layout_next_segment(handle, id, path, seg) == 1)
    for _, side in ipairs({'from', 'to'}) do
      equal({x = tonumber(seg[side].x), y = tonumber(seg[side].y)}, segment[side], side)
    end
  end
  assert(lib.meruni_layout_next_segment(handle, id, path, seg) == 0)
end

local function objects()
  local doc = native.parse(source)
  local cd = ffi.new('meruni_diagram *[1]')
  local cl = ffi.new('meruni_layout *[1]')
  local input = ffi.new('uint8_t[?]', #source)
  ffi.copy(input, source, #source)
  assert(lib.meruni_parse(input, #source, nil, cd, err) == 1)
  ffi.fill(input, #source, 0)
  assert(str(lib.meruni_diagram_source(cd[0])) == source)
  assert(lib.meruni_diagram_count(cd[0]) == #doc:elements())
  local cursor, el = ffi.new('size_t[1]'), ffi.new('meruni_element')
  local offset = source:find('-->', 1, true) - 1
  assert(lib.meruni_diagram_next_at(cd[0], offset, cursor, el) == 1)
  local id = doc:elementsAt(offset)[1].id
  assert(el.id == id and str(el.kind) == 'relationship')
  lib.meruni_options_init(opts)
  opts.has_rows, opts.rows = 1, 1
  assert(lib.meruni_layout_create(cd[0], opts, cl, err) == 0 and cl[0] == nil)
  equal(failure(err), doc:layout({rows = 1}), 'height failure')
  opts.rows = 3
  assert(lib.meruni_layout_create(cd[0], opts, cl, err) == 1)
  local layout = doc:layout({rows = 3})
  lib.meruni_diagram_release(cd[0])
  doc:close()
  doc:close()
  assert(doc:layout().error.code == 'invalid_argument')
  equal(size(lib.meruni_layout_size(cl[0])), layout:size(), 'size')
  assert(lib.meruni_layout_element(cl[0], id, el) == 1)
  local p = layout:element(id)
  equal(range(el.ranges[0]), p.element.ranges[1], 'element range')
  equal({tonumber(el.ends[0]), tonumber(el.ends[1])}, p.element.relation.ends, 'endpoints')
  assert(str(el.visibility) == 'visible' and #p.segments == 1)
  compare_path(cl[0], id, p.segments)
  local it, r = ffi.new('meruni_cursor'), ffi.new('meruni_region')
  for _, region in ipairs(p.regions) do
    assert(lib.meruni_layout_next_region(cl[0], id, it, r) == 1)
    local x, y = tonumber(r.rect.x), tonumber(r.rect.y)
    local rect = size(r.rect)
    rect.x, rect.y = x, y
    equal({rect = rect, role = str(r.role)}, region, 'region')
    local hit = lib.meruni_layout_hit(cl[0], x, y)
    local ids = {}
    for j = 0, tonumber(hit.count) - 1 do table.insert(ids, tonumber(hit.ids[j])) end
    equal({ids = ids, role = str(hit.role)}, layout:hitTest(x, y), 'hit')
  end
  assert(lib.meruni_layout_next_region(cl[0], id, it, r) == 0)
  assert(lib.meruni_frame_create(cl[0], nil, out, err) == 1)
  local frame = layout:render()
  lib.meruni_layout_release(cl[0])
  layout:close()
  layout:close()
  equal(inspect_frame(out[0]), frame, 'independent frame')
  lib.meruni_frame_release(out[0])
  assert(layout:render().error.code == 'invalid_argument')
end
objects()

-- Exercise cursor resumption over bends, including a shared return stem.
local loop = 'flowchart LR; A --> B --> C --> D; C --> A; D --> A'
local cd, cl = ffi.new('meruni_diagram *[1]'), ffi.new('meruni_layout *[1]')
assert(lib.meruni_parse(loop, #loop, nil, cd, err) == 1)
assert(lib.meruni_layout_create(cd[0], nil, cl, err) == 1)
lib.meruni_diagram_release(cd[0])
local doc = native.parse(loop)
local layout = doc:layout()
local bent = 0
for _, entry in ipairs(doc:elements()) do
  if entry.relation then
    local path = layout:element(entry.id).segments
    compare_path(cl[0], entry.id, path)
    if #path > 1 then bent = bent + 1 end
  end
end
assert(bent >= 2)
lib.meruni_layout_release(cl[0])
layout:close()
doc:close()

local token = lib.meruni_cancel_create()
assert(token ~= nil)
lib.meruni_cancel_request(token)
lib.meruni_options_init(opts)
opts.cancel = token
assert(lib.meruni_render(source, #source, opts, out, err) == 0 and out[0] == nil)
assert(str(err.code) == 'cancelled')
lib.meruni_cancel_release(token)
lib.meruni_options_init(opts)
opts.limits.max_cells = 0
assert(lib.meruni_render(source, #source, opts, out, err) == 0 and out[0] == nil)
equal(failure(err), native.render(source, {limits = {max_cells = 0}}), 'zero budget')
assert(lib.meruni_render(nil, 1, nil, out, err) == 0 and str(err.code) == 'invalid_argument')
equal(render('flowchart LR\nA -->', 80), native.parse('flowchart LR\nA -->'), 'invalid syntax')
for _, bad in ipairs({{columns = -1}, {rows = 'bad'}, {limits = {unknown = 1}}, {cols = 1}, {limits = {max_cells = -1}}, {palette = 'bogus'}, {useClassColors = 'yes'}}) do
  assert(native.render(source, bad).error.code == 'invalid_argument')
end
assert(native.render(42).error.code == 'invalid_argument')
local big = 'flowchart LR\nA --> B\n%% ' .. string.rep('x', 4200)
assert(native.render(big, {limits = {max_input_bytes = 5000}}).width == 17)
local painted = native.render(source, {columns = 26, palette = 'standard'})
assert(painted.ansi:find('\27%[') and painted.ansi:gsub('\27%[[0-9;]*m', '') == table.concat(vim.tbl_map(function(l) return l.text end, painted.lines), '\n'))
for _ = 1, 128 do native.parse(source):layout() end
collectgarbage()
collectgarbage()
print('LuaJIT + C ABI: ' .. count .. ' exact CLI comparisons, object lifetimes and geometry passed')
