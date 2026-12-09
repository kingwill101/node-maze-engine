-- Handcrafted gardens joined by an irrigation spine. Coordinates are zero-based.
local width, height = 33, 27
local cells = {}
for z = 1, height do
  cells[z] = {}
  for x = 1, width do cells[z][x] = '#' end
end
local function room(x1, z1, x2, z2)
  for z = z1, z2 do
    for x = x1, x2 do cells[z + 1][x + 1] = '.' end
  end
end
room(11, 20, 21, 25) -- sanctuary
room(15, 3, 17, 23)  -- irrigation spine
room(3, 14, 29, 16)  -- cross passage
room(2, 11, 12, 18)  -- whisper beds
room(21, 11, 30, 18) -- moth conservatory
room(10, 2, 22, 9)   -- sealed crown garden
for z = 10, 11 do
  for x = 15, 17 do cells[z + 1][x + 1] = 'G' end
end
for _, p in ipairs({{6,13},{9,16},{24,13},{27,16},{12,5},{20,5}}) do
  cells[p[2]+1][p[1]+1] = '#'
end
local rows = {}
for z = 1, height do rows[z] = table.concat(cells[z]) end
Resource.insert('lantern_below.level', {
  title='The first descent', rows=rows, start_x=16, start_z=23,
  seeds={
    {id='whisper',name='Whisper fern',x=3,z=12,color='#9edfc7'},
    {id='ember',name='Ember bell',x=29,z=12,color='#edb96f'},
    {id='moon',name='Moon orchid',x=16,z=3,color='#c6c8ee'},
  },
  creatures={{kind='shade',x=8,z=14},{kind='moth',x=25,z=15}},
  relay_x=16,relay_z=12,charge_capacity=100,drain_per_second=0.7,move_speed=3.0,
})
