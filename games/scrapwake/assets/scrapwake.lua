-- Scrapwake. Every game rule and scene entity is authored here.
-- The host supplies input and clocks; these plugins own the game.
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function length(x,z) return math.sqrt(x*x+z*z) end
local function enemy(kind) return kind=='rammer' or kind=='gunner' or kind=='boss' end
local function transform(x,y,z)
  return {translation={x=x,y=y,z=z},rotation={x=0,y=0,z=0,w=1},scale={x=1,y=1,z=1}}
end
local function material(color, glow)
  return {kind='physically_based',color=color,roughness=.7,metallic=.45,
    emissive_color=color,emissive=glow or 0}
end
local function mesh(shape,w,h,d) return {primitive=shape,width=w,height=h,depth=d} end
local function body(kind,x,z,extra)
  local b={kind=kind,x=x,z=z,vx=0,vz=0,hp=1,life=60,cooldown=0,value=0}
  for k,v in pairs(extra or {}) do b[k]=v end
  return b
end
local function spawn(kind,x,z,extra)
  local shape,color,w,h,d='box','#f2b56b',.35,.35,.35
  if kind=='player' then color='#7a9695';w=.95;h=.45;d=1.8
  elseif kind=='rammer' then color='#b85e40';w=.7;h=.5;d=1.5
  elseif kind=='gunner' then color='#c6b58a';w=1.2;h=.6;d=1.7
  elseif kind=='boss' then color='#596970';w=3;h=1.1;d=4
  elseif kind=='bolt' then color='#ffe4a1';w=.12;h=.12;d=.65
  elseif kind=='rocket' then color='#ffd17a';w=.3;h=.25;d=.8
  elseif kind=='blast' then shape='icosphere';color='#ffad59';w=.5;h=.5;d=.5
  elseif kind=='hostile' then color='#ff8358';w=.24;h=.24;d=.4 end
  local id=Commands.spawn({scrap_body=body(kind,x,z,extra),local_transform=transform(x,.45,z),
    scene_mesh=mesh(shape,w,h,d),scene_material=material(color,(kind=='bolt' or kind=='blast') and 2 or .15)})
  if kind=='player' or enemy(kind) then
    local deck=Commands.spawn({local_transform=transform(0,h*.65,-d*.12),scene_mesh=mesh('box',w*.6,h*.7,d*.36),scene_material=material('#b9b9a5')})
    Node.set_parent(deck,id)
    for _,side in ipairs({-1,1}) do
      local barrel=Commands.spawn({local_transform=transform(side*w*.28,h*.6,d*.36),scene_mesh=mesh('box',.1,.12,d*.65),scene_material=material('#303b40')})
      Node.set_parent(barrel,id)
    end
  end
  return id
end
local function burst(x,z)
  spawn('blast',x,z,{life=.25})
end
local function fresh()
  return {phase='title',wave=0,hull=6,max_hull=6,scrap=0,kills=0,damage=1,
    magnet=1.3,shot=0,dash=0,shield=0,spawn_clock=0,remaining=0,
    elapsed=0,tick=0,player=0,heading_x=0,heading_z=1,rockets=3,rocket_clock=0,
    score=0,boss_hull=0,boss_max=80,hit_flash=0,
    message='Break the blockade at Breakwater Yard. Recover the salvage. Return alive.'}
end
local function state() return Resource.get('scrapwake') end
local function save(g) Resource.insert('scrapwake',g) end
local function reset(g)
  for _,id in ipairs(World.query('scrap_body')) do Commands.despawn_recursive(id) end
  local next=fresh();next.phase='dock';next.player=spawn('player',0,0)
  next.message='Rig online. Launch the first wave when ready.'
  save(next)
end

local input_plugin={name='scrapwake.input',build=function()
  Input.bind('left',{'KeyA','ArrowLeft'});Input.bind('right',{'KeyD','ArrowRight'})
  Input.bind('up',{'KeyW','ArrowUp'});Input.bind('down',{'KeyS','ArrowDown'})
  Input.bind('fire',{'Space'});Input.bind('dash',{'ShiftLeft','ShiftRight'})
  Input.bind('rocket',{'KeyE'})
  Input.bind('launch',{'Enter'});Input.bind('restart',{'KeyR'})
  Input.bind('cannon',{'Digit1'});Input.bind('repair',{'Digit2'});Input.bind('magnet',{'Digit3'})
end}

local arena_plugin={name='scrapwake.arena',build=function()
  Component.define('scrap_body',{kind='scrap',x=0,z=0,vx=0,vz=0,hp=1,life=60,cooldown=0,value=0}, {
    fields={x={type='number'},z={type='number'},vx={type='number'},vz={type='number'},
      life={type='number'},cooldown={type='number'}}
  })
  App.add_system('arena.build','startup',function()
    -- Water channel flanked by concrete quays, stacked freight and gantries.
    Commands.spawn({local_transform=transform(0,-.35,0),scene_mesh=mesh('box',32,.4,30),scene_material=material('#294955')})
    for x=-10,10,2 do
      Commands.spawn({local_transform=transform(x,-.12,0),scene_mesh=mesh('box',.035,.02,22),scene_material=material('#365a63')})
    end
    for _,side in ipairs({-1,1}) do
      Commands.spawn({local_transform=transform(side*12.5,0,0),scene_mesh=mesh('box',3,.6,25),scene_material=material('#858679')})
      for z=-8,8,4 do
        Commands.spawn({local_transform=transform(side*12.5,.9,z),scene_mesh=mesh('box',1.6,1.3,2.8),scene_material=material(z%8==0 and '#996849' or '#64746c')})
      end
      Commands.spawn({local_transform=transform(side*12,3.2,8),scene_mesh=mesh('box',.4,6,.4),scene_material=material('#c5a367')})
      Commands.spawn({local_transform=transform(side*10,6,8),scene_mesh=mesh('box',4.4,.3,.3),scene_material=material('#c5a367')})
    end
    -- Positive-Z camera: +X is screen right and +Z is screen up.
    local tilt=math.atan(25/16)
    local camera_pose=transform(0,25,-16)
    camera_pose.rotation={x=math.sin(tilt/2),y=0,z=0,w=math.cos(tilt/2)}
    Commands.spawn({local_transform=camera_pose,scene_camera={active=true,projection='orthographic',orthographic_height=28,near=.1,far=100}})
    local sun=Commands.spawn({local_transform=transform(0,8,0)})
    Commands.apply_deferred()
    Scene.light(sun,{kind='directional',color='#d9e9f0',intensity=2.5,direction={x=.2,y=-1,z=.3}})
    for _,p in ipairs({{-10,-10},{10,-10},{-10,10},{10,10}}) do
      Commands.spawn({local_transform=transform(p[1],1,p[2]),scene_mesh=mesh('cylinder',.35,1.5,.35),scene_material=material('#e5ab6b',1)})
    end
    save(fresh())
  end)
end}

local progression_plugin={name='scrapwake.progression',dependencies={input_plugin,arena_plugin},build=function()
  App.add_system('run.director','fixed_update',function(_,dt)
    local g=state();g.tick=g.tick+1
    if Input.just_pressed('restart') or (g.phase=='title' and Input.just_pressed('launch')) then reset(g);return end
    if g.phase=='dock' then
      if Input.just_pressed('cannon') then
        if g.scrap>=6 then g.scrap=g.scrap-6;g.damage=g.damage+1;g.message='Cannon upgraded.' else g.message='Cannon upgrade costs 6 scrap.' end
      elseif Input.just_pressed('repair') then
        if g.scrap>=4 and g.hull<g.max_hull then g.scrap=g.scrap-4;g.hull=math.min(g.max_hull,g.hull+3);g.message='Hull patched.' else g.message='Repairs need damage and 4 scrap.' end
      elseif Input.just_pressed('magnet') then
        if g.scrap>=5 then g.scrap=g.scrap-5;g.magnet=g.magnet+.7;g.message='Salvage magnet extended.' else g.message='Magnet upgrade costs 5 scrap.' end
      end
      if Input.just_pressed('launch') then
        g.phase='combat';g.wave=g.wave+1;g.remaining=4+g.wave*2;g.spawn_clock=.6
        g.rockets=math.min(5,g.rockets+1)
        g.message=g.wave==5 and 'PATROL LEADER INBOUND — break its armor. E fires heavy ordnance.' or 'CONTACT '..g.wave..' / 5 — twin cannon online. E fires heavy ordnance.'
      end
    elseif g.phase=='combat' then
      g.elapsed=g.elapsed+dt;g.spawn_clock=g.spawn_clock-dt
      if g.remaining>0 and g.spawn_clock<=0 then
        local ordinal=(4+g.wave*2)-g.remaining
        local angle=ordinal*2.399963+g.wave*.8
        if g.wave==5 and ordinal==0 then
          spawn('boss',0,8,{hp=g.boss_max,cooldown=2});g.boss_hull=g.boss_max
        else
          spawn(ordinal%3==2 and 'gunner' or 'rammer',math.cos(angle)*9,math.sin(angle)*9,{hp=2+math.floor(g.wave/2),cooldown=1.2})
        end
        g.remaining=g.remaining-1;g.spawn_clock=.65
      end
    end
    save(g)
  end)
  App.add_system('run.spawn_barrier','fixed_update',{after='run.director'},function() Commands.apply_deferred() end)
  App.add_system('run.finish','fixed_update',{after='combat.commit'},function()
    local g=state()
    if g.phase~='combat' then return end
    if g.hull<=0 then g.phase='lost';g.message='Rig disabled. Press R to build another.'
    elseif g.remaining==0 then
      local enemies=0
      for _,id in ipairs(World.query('scrap_body')) do
        local b=World.get(id,'scrap_body')
        if enemy(b.kind) then enemies=enemies+1 end
      end
      if enemies==0 then
        g.phase=g.wave==5 and 'won' or 'dock'
        g.message=g.phase=='won' and 'Blockade broken. Breakwater Yard is open.' or 'Channel clear. Recover salvage and refit before the next contact.'
        -- Hostile projectiles cannot damage a rig while docked.
        for _,id in ipairs(World.query('scrap_body')) do
          if World.get(id,'scrap_body').kind=='hostile' then Commands.despawn(id) end
        end
      end
    end
    save(g)
  end)
end}

local combat_plugin={name='scrapwake.combat',dependencies={progression_plugin},build=function()
  App.add_system('combat.move','fixed_update',{after='run.spawn_barrier',query={write={'scrap_body','local_transform'}}},function(rows,dt)
    local g=state()
    if g.phase~='combat' and g.phase~='dock' then return end
    local player=nil
    for _,row in ipairs(rows) do if row.components.scrap_body.kind=='player' then player=row.components.scrap_body end end
    if not player then return end
    g.shot=math.max(0,g.shot-dt);g.dash=math.max(0,g.dash-dt);g.shield=math.max(0,g.shield-dt)
    g.rocket_clock=math.max(0,g.rocket_clock-dt);g.hit_flash=math.max(0,g.hit_flash-dt)
    local dx=Input.axis('left','right');local dz=Input.axis('down','up');local n=length(dx,dz)
    if n>0 then dx=dx/n;dz=dz/n;g.heading_x=dx;g.heading_z=dz end
    if Input.just_pressed('dash') and g.dash==0 then
      player.x=clamp(player.x+g.heading_x*3,-10,10);player.z=clamp(player.z+g.heading_z*3,-10,10)
      g.dash=2.2;g.shield=.4
    end
    player.x=clamp(player.x+dx*5*dt,-10,10);player.z=clamp(player.z+dz*5*dt,-10,10)
    local cannon=Input.pressed('fire') and g.shot==0
    local rocket=Input.just_pressed('rocket') and g.rockets>0 and g.rocket_clock==0
    if (cannon or rocket) and g.phase=='combat' then
      local tx,tz=player.x+g.heading_x,player.z+g.heading_z;local nearest=999
      for _,row in ipairs(rows) do
        local b=row.components.scrap_body
        if enemy(b.kind) then
          local d=length(b.x-player.x,b.z-player.z)
          if d<nearest then nearest=d;tx=b.x;tz=b.z end
        end
      end
      local d=math.max(.001,length(tx-player.x,tz-player.z))
      local ax,az=(tx-player.x)/d,(tz-player.z)/d
      if cannon then
        for _,side in ipairs({-1,1}) do
          spawn('bolt',player.x+az*.25*side,player.z-ax*.25*side,{vx=ax*23,vz=az*23,life=1,value=g.damage})
        end
        g.shot=.13
      end
      if rocket then
        spawn('rocket',player.x,player.z,{vx=ax*14,vz=az*14,life=2,value=8+g.damage*2})
        g.rockets=g.rockets-1;g.rocket_clock=.5
      end
    end
    for _,row in ipairs(rows) do
      local b=row.components.scrap_body
      if enemy(b.kind) then
        if g.phase=='combat' then
          local dx,dz=player.x-b.x,player.z-b.z;local d=math.max(.001,length(dx,dz))
          local speed=b.kind=='rammer' and (2+g.wave*.18) or (d>6 and .8 or -.3)
          if b.kind=='boss' then speed=d>7 and .5 or 0 end
          b.x=clamp(b.x+dx/d*speed*dt,-10,10);b.z=clamp(b.z+dz/d*speed*dt,-10,10)
          b.cooldown=b.cooldown-dt
          if (b.kind=='gunner' or b.kind=='boss') and b.cooldown<=0 then
            local spread=b.kind=='boss' and 3 or 1
            for i=-spread,spread do
              local angle=i*.2;local ax,az=dx/d,dz/d
              spawn('hostile',b.x,b.z,{vx=(ax*math.cos(angle)-az*math.sin(angle))*5,vz=(az*math.cos(angle)+ax*math.sin(angle))*5,life=5})
            end
            b.cooldown=b.kind=='boss' and (b.hp<g.boss_max/2 and .7 or 1.3) or 1.8
          end
        end
      elseif b.kind=='bolt' or b.kind=='hostile' or b.kind=='rocket' then
        b.x=b.x+b.vx*dt;b.z=b.z+b.vz*dt;b.life=b.life-dt
      elseif b.kind=='blast' then
        b.life=b.life-dt
        local scale=1+(1-clamp(b.life/.25,0,1))*4
        row.components.local_transform.scale={x=scale,y=scale*.5,z=scale}
      elseif b.kind=='scrap' then
        local d=length(player.x-b.x,player.z-b.z)
        if d<g.magnet+1 and d>.01 then b.x=b.x+(player.x-b.x)*dt*4;b.z=b.z+(player.z-b.z)*dt*4 end
      end
      row.components.local_transform.translation={x=b.x,y=.45,z=b.z}
      if enemy(b.kind) or b.kind=='player' then
        local ax,az=g.heading_x,g.heading_z
        if enemy(b.kind) then ax=player.x-b.x;az=player.z-b.z end
        local angle=math.atan(ax,az)
        row.components.local_transform.rotation={x=0,y=math.sin(angle/2),z=0,w=math.cos(angle/2)}
      end
    end
    save(g)
  end)
  App.add_system('combat.resolve','fixed_update',{after='combat.move',query={write={'scrap_body'}}},function(rows)
    local g=state();if g.phase~='combat' and g.phase~='dock' then return end
    local player=nil;local dead={}
    for _,row in ipairs(rows) do if row.components.scrap_body.kind=='player' then player=row.components.scrap_body end end
    if not player then return end
    for _,row in ipairs(rows) do
      local b=row.components.scrap_body
      if b.kind=='bolt' or b.kind=='rocket' then
        for _,other in ipairs(rows) do
          local e=other.components.scrap_body
          local radius=e.kind=='boss' and 1.7 or .7
          if not dead[row.entity] and not dead[other.entity] and enemy(e.kind) and length(b.x-e.x,b.z-e.z)<radius then
            dead[row.entity]=true
            if b.kind=='rocket' then
              burst(b.x,b.z)
              for _,target in ipairs(rows) do
                local t=target.components.scrap_body
                if enemy(t.kind) and not dead[target.entity] and length(b.x-t.x,b.z-t.z)<3 then t.hp=t.hp-b.value end
              end
            else e.hp=e.hp-b.value end
          end
        end
      elseif b.kind=='scrap' and length(b.x-player.x,b.z-player.z)<.7 then
        dead[row.entity]=true;g.scrap=g.scrap+b.value
      end
      if (enemy(b.kind) or b.kind=='hostile') and b.hp>0 and not dead[row.entity] and g.phase=='combat' and g.shield==0 and length(b.x-player.x,b.z-player.z)<(b.kind=='boss' and 1.8 or .85) then
        g.hull=g.hull-1;g.shield=1;g.hit_flash=.2
        if b.kind=='hostile' then dead[row.entity]=true end
      end
      if (b.kind=='bolt' or b.kind=='hostile' or b.kind=='rocket' or b.kind=='blast') and (b.life<=0 or math.abs(b.x)>11 or math.abs(b.z)>11) then dead[row.entity]=true end
    end
    for _,row in ipairs(rows) do
      local b=row.components.scrap_body
      if enemy(b.kind) and b.hp<=0 and not dead[row.entity] then
        dead[row.entity]=true;g.kills=g.kills+1;g.score=g.score+(b.kind=='boss' and 5000 or 100)
        spawn('scrap',b.x,b.z,{value=b.kind=='boss' and 20 or 2});burst(b.x,b.z)
      end
      if b.kind=='boss' then g.boss_hull=math.max(0,b.hp) end
    end
    for id,_ in pairs(dead) do Commands.despawn_recursive(id) end
    save(g)
  end)
  App.add_system('combat.commit','fixed_update',{after='combat.resolve'},function() Commands.apply_deferred() end)
end}

App.add_plugin('scrapwake.game',{
  name='scrapwake.game',dependencies={combat_plugin},
  build=function() end,
  finish=function() Resource.insert('scrapwake.plugins',App.plugins()) end,
  cleanup=function() Resource.insert('scrapwake.closed',true) end,
})
