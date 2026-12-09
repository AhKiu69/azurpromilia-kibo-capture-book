local mod={manages_status=true}
local overlay=require('overlay')
local types,scene,targets,scan,frame,elapsed,report_key,enemy_index,pet_index
local none,int,enum_arg={}, {'System.Int32'}, {'Lens.Gameplay.Modules.Azur.EWorldObjectType'}
local scan_interval,draw_interval,groups_per_frame=1.2,1/30,24

local function classes(g)
  local world=g.find('Lens.Gameplay.Modules.Azur','AzurWorld')
  local kind=g.find('Lens.Gameplay.Modules.Azur','EWorldObjectType')
  local world_type=g.find('Azur.Gameplay.World.Proxy','EWorldType')
  local page_type=g.find('Azur.Gameplay','EUIGroup')
  local enemy_state=g.find('Lens.Gameplay.Modules.Azur','EEnemyUnitStateType')
  return {
    world=world, open_world=g.get(world_type,'World'), stack=g.get(page_type,'Stack'),
    ui=g.find('Azur.Gameplay.UI','UIManager'),
    mask=g.find('Lens.Gameplay.UI.BlackMask','BlackMaskManager'),
    manager=g.find('Lens.Gameplay.UI','StoreManager'),
    store_type=g.reflection_type(g.find('Lens.Gameplay.UI','PetStore')),
    pet_table=g.find('Azur.Gameplay.Table','TDPetTable'),
    enemy_table=g.find('Azur.Gameplay.Table','TDEnemyTable'),
    world_table=g.find('Azur.Gameplay.Table','TDWorldmapTable'),
    group_table=g.find('Azur.Gameplay.Table','TDWorldEnemyGroupTable'),
    fixed_enemy=g.get(kind,'FixedEnemies'),
    random_enemy=g.get(kind,'RandomEnemies'),
    group_types={g.get(kind,'FixedEnemies'),g.get(kind,'RandomEnemies'),
      g.get(kind,'AffixBoss'),g.get(kind,'ChestEnemies')},
    finding=g.get(enemy_state,'FindPoint'), loading=g.get(enemy_state,'Loading'),
    loaded=g.get(enemy_state,'Loaded'),
  }
end

local function fields(g,v)
  return g.get(v,'x'),g.get(v,'y'),g.get(v,'z')
end

local function context(g)
  local w=types.world
  local proxy=g.invoke(w,'get_proxyCenter',none)
  local world=g.invoke(w,'get_Instance',none)
  if not proxy or not world or not g.invoke(world,'get_inGame',none) or
      not g.invoke(proxy,'get_worldStarted',none) then return nil,'loading' end
  if g.invoke(proxy,'get_curWorldType',none)~=types.open_world then return nil,'outside' end
  local service=g.invoke(w,'get_service',none)
  local map=service and g.get(service,'map')
  local mask=g.invoke(types.mask,'get_Instance',none)
  if not map or not g.invoke(service,'get_inScene',none) or not g.invoke(map,'get_IsScenePrepared',none) or
      (mask and g.invoke(mask,'get_IsAnyShowing',none)) then return nil,'loading' end
  local page=g.invoke(types.ui,'GetShowedTopPage',{'Azur.Gameplay.EUIGroup'},types.stack)
  if not page or tostring(g.typeof(page))~='Lens.Gameplay.UI.PageMainCity' then return nil,'page' end
  return g.invoke(world,'get_CurWorldId',none),map
end

local function store(g)
  local manager=g.get(types.manager,'p_instance')
  local registry=manager and g.get(manager,'m_typeDict')
  local sig={'System.Type'}
  if registry and g.invoke(registry,'ContainsKey',sig,types.store_type) then
    return g.invoke(registry,'get_Item',sig,types.store_type)
  end
end

local function species(g,enemy_id)
  local cached=enemy_index[enemy_id]
  if cached~=nil then return cached end
  local row=g.invoke(types.enemy_table,'GetData',int,enemy_id)
  local id=false
  if row and g.invoke(row,'get_id',none)==enemy_id and g.invoke(row,'CanCatchPet',none) then
    local base=g.invoke(row,'GetBasePetId',none)
    if base>0 then id=base end
  end
  enemy_index[enemy_id]=id
  return id
end

local function pet_info(g,id)
  local cached=pet_index[id]
  if cached then return cached end
  local row=g.invoke(types.pet_table,'GetData',int,id)
  local name=g.invoke(g.invoke(row,'get_name',none),'ToString',none)
  local files=g.invoke(row,'get_petIcon',none)
  local path=files and g.invoke(files,'get_Length',none)>0 and g.invoke(files,'GetValue',int,0)
  local info={name=name,icon=type(path)=='string' and path:match('^UI/Icon/Pet/') and path or nil}
  pet_index[id]=info
  return info
end

local function group_lists(g,map)
  local lists={}
  for _,kind in ipairs(types.group_types) do
    for _,method in ipairs({'GetObjectsIdByType','GetObjectsIdByTypeFromRebornPos'}) do
      local ids=g.invoke(map,method,enum_arg,kind)
      if ids then
        local count=g.invoke(ids,'get_Count',none)
        if count>0 then lists[#lists+1]={ids=ids,count=count,kind=kind} end
      end
    end
  end
  return lists
end

local function begin_scan(g,map)
  local pet_store=store(g)
  if not pet_store then return end
  local mgr=g.invoke(types.world,'get_WorldMapMgr',none)
  local units=mgr and g.get(mgr,'m_AllWorldMapUnits')
  if not units then return end
  return {store=pet_store,lists=group_lists(g,map),map=map,units=units,found={},progress={},seen={},
    list=1,index=0}
end

local function progress(g,id)
  if scan.progress[id]~=nil then return scan.progress[id] end
  local tuple=g.invoke(scan.store,'GetPetCatalogInfo',int,id)
  local have,limit=g.get(tuple,'Item1'),g.get(tuple,'Item2')
  local value=limit==5 and have>=0 and have<limit and have or false
  scan.progress[id]=value
  return value
end

local function add_target(g,enemy_id,position,approximate)
  local id=species(g,enemy_id)
  local count=id and progress(g,id)
  if not count or not position then return end
  local x,y,z=fields(g,position)
  if x~=x or y~=y or z~=z or (x==0 and y==0 and z==0) then return end
  scan.found[#scan.found+1]={id=id,have=count,where=position,x=x,y=y,z=z,pet=pet_info(g,id),
    approximate=approximate}
end

local function read_group(g,unit)
  if tostring(g.typeof(unit))~='Azur.Gameplay.Units.World.WorldEnemyGroup' or
      not g.invoke(unit,'get_LogicActive',none) then return end
  local group=g.invoke(unit,'get_Group',none)
  local members=group and g.invoke(group,'GetEnemyUnitList',none)
  if not members then return end
  local group_position=g.invoke(group,'get_GroupCenter',none)
  for i=0,g.invoke(members,'get_Count',none)-1 do
    local enemy=g.invoke(members,'get_Item',int,i)
    local state=g.invoke(enemy,'get_StateType',none)
    if state==types.finding or state==types.loading or
        (state==types.loaded and g.invoke(enemy,'IsAlive',none)) then
      local loaded=state==types.loaded
      local position=loaded and g.invoke(enemy,'GetPosition',none) or group_position
      add_target(g,g.invoke(enemy,'GetConfigId',none),position,not loaded)
    end
  end
  return true
end

local function synchronized_group(g,sync)
  local results=g.invoke(sync,'get_RandomResults',none)
  if not results then return end
  local values=g.invoke(results,'get_Values',none)
  local iterator=g.invoke(values,'GetEnumerator',none)
  local group
  while g.invoke(iterator,'MoveNext',none) do
    local value=g.invoke(iterator,'get_Current',none)
    if value<=0 or (group and group~=value) then return end
    group=value
  end
  return group
end

local function read_map_group(g,id,kind)
  if kind~=types.fixed_enemy and kind~=types.random_enemy then return end
  local data=g.invoke(scan.map,'GetServerData',int,id)
  if not data or not g.get(data,'active') or g.get(data,'complete') then return end
  local sync=g.get(data,'_syncData')
  if not sync then return end
  local sync_name=tostring(g.typeof(sync))
  local config=g.invoke(types.world_table,'GetData',{'System.Int32','System.Int32'},id,scene)
  if not config or g.invoke(config,'get_id',none)~=id then return end
  local group_id
  if kind==types.fixed_enemy and sync_name=='Azur.Gameplay.World.Service.Map.EnemyGroupSync' then
    group_id=g.invoke(config,'get_expandId',none)
  elseif kind==types.random_enemy and sync_name=='Azur.Gameplay.World.Service.Map.RandomEnemyGroupSync' then
    group_id=synchronized_group(g,sync)
  end
  if not group_id or group_id<=0 then return end
  local group=g.invoke(types.group_table,'GetData',int,group_id)
  if not group or g.invoke(group,'get_id',none)~=group_id then return end
  local codes=g.invoke(group,'get_enemyList',none)
  local slots=g.invoke(sync,'get_VisibleEnemies',none)
  if not codes or not slots then return end
  local length=g.invoke(codes,'get_Count',none)
  local position=g.get(data,'hasBornPositionSet') and g.get(data,'bornPosition') or g.invoke(config,'get_Position',none)
  for i=0,g.invoke(slots,'get_Count',none)-1 do
    local slot=g.invoke(slots,'get_Item',int,i)
    if slot>=0 and slot<length then add_target(g,g.invoke(codes,'get_Item',int,slot),position,true) end
  end
end

local function advance_scan(g)
  for _=1,groups_per_frame do
    local list=scan.lists[scan.list]
    if not list then
      targets=scan.found
      scan=nil
      return
    end
    local id=g.invoke(list.ids,'get_Item',int,scan.index)
    if not scan.seen[id] then
      scan.seen[id]=true
      local unit=g.invoke(scan.units,'ContainsKey',int,id) and g.invoke(scan.units,'get_Item',int,id)
      if not unit or not read_group(g,unit) then read_map_group(g,id,list.kind) end
    end
    scan.index=scan.index+1
    if scan.index>=list.count then scan.list,scan.index=scan.list+1,0 end
  end
end

local function nearest_by_species(list,x,y,z,radius)
  local nearest={}
  for _,target in ipairs(list) do
    local dx,dy,dz=target.x-x,target.y-y,target.z-z
    local square=dx*dx+dy*dy+dz*dz
    local previous=nearest[target.id]
    if square<=radius*radius and (not previous or square<previous.distance_sq) then
      nearest[target.id]={pet=target.pet,id=target.id,have=target.have,where=target.where,distance_sq=square,
        approximate=target.approximate}
    end
  end
  local visible={}
  for _,target in pairs(nearest) do visible[#visible+1]=target end
  table.sort(visible,function(a,b)
    if a.distance_sq==b.distance_sq then return a.id<b.id end
    return a.distance_sq<b.distance_sq
  end)
  return visible
end

local function show_status(ctx,visible,radius)
  local labels={}
  local approximate=0
  for _,target in ipairs(visible) do
    labels[#labels+1]=('%s %d/5'):format(target.pet.name,target.have)
    if target.approximate then approximate=approximate+1 end
  end
  table.sort(labels)
  local summary=#labels==0 and '范围内暂无已识别的未满进度奇波' or
    ('发现 %d 种未满进度的奇波：%s'):format(#labels,table.concat(labels,'、',1,math.min(#labels,5)))
  local key=radius..':'..table.concat(labels,'|')
  if key~=report_key then
    report_key=key
    ctx.report('active',summary)
    if ctx.setting('debug_log',false) then
      ctx.log(('capture_hud scene=%d range_m=%d species=%d group_positions=%d %s'):format(
        scene,radius,#labels,approximate,table.concat(labels,' ')))
    end
  end
end

local function suspend(ctx,g,reason)
  overlay.hide(g)
  targets,scan,elapsed={},nil,scan_interval
  if reason~='page' then
    overlay.clear(g)
    scene=nil
  end
  if report_key~=reason then
    report_key=reason
    ctx.report(reason=='loading' and 'loading' or 'active',
      reason=='loading' and '等待当前地图和图鉴就绪' or '图鉴提示已隐藏')
  end
end

function mod.on_start(ctx)
  types,scene,targets,scan,frame,elapsed,report_key=nil,nil,{},nil,0,scan_interval,nil
  enemy_index,pet_index={},{}
  ctx.report('loading','等待当前地图和图鉴就绪')
end

function mod.on_tick(ctx,dt)
  frame=frame+math.min(dt,0.1)
  if frame<draw_interval then return end
  elapsed,frame=elapsed+frame,0
  local g=ctx.game
  local ok,err=pcall(function()
    if not types then
      if not ctx.world_ready() then return end
      types=classes(g)
    end
    local current,map=context(g)
    if not current then suspend(ctx,g,map); return end
    if scene~=current then
      overlay.clear(g)
      scene,targets,scan,elapsed,report_key=current,{},nil,scan_interval,nil
    end
    if not scan and elapsed>=scan_interval then
      elapsed=0
      if not ctx.world_ready() then suspend(ctx,g,'loading'); return end
      scan=begin_scan(g,map)
      if not scan then suspend(ctx,g,'loading'); return end
    end
    if scan then advance_scan(g) end
    if scan and #targets==0 then return end
    local player=g.invoke(g.invoke(types.world,'get_playerMgr',none),'get_myPlayerData',none)
    local x,y,z=fields(g,g.invoke(player,'get_mainControlPosition',none))
    local radius=math.max(50,math.min(6000,math.floor(ctx.setting('range_m',1500))))
    local visible=nearest_by_species(targets,x,y,z,radius)
    overlay.draw(g,visible)
    show_status(ctx,visible,radius)
  end)
  if not ok then
    pcall(overlay.clear,g)
    scene,targets,scan=nil,{},nil
    if report_key~='error' then
      report_key='error'
      ctx.report('loading','奇波图鉴提示暂不可用')
      if ctx.setting('debug_log',false) then ctx.log('capture_hud failed: '..tostring(err)) end
    end
  end
end

function mod.on_stop(ctx)
  overlay.clear(ctx.game)
  return true
end

return mod
