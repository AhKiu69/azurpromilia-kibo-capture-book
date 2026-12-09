local overlay={}
local types,ui
local none,component,signature={}, {'System.Type'}, {'System.String'}
local vector,colour={'UnityEngine.Vector2'}, {'UnityEngine.Color'}

local function set_active(g,object,value)
  g.invoke(object,'SetActive',{'System.Boolean'},value)
end

local function v2(g,x,y)
  return g.new(types.Vector2,{'System.Single','System.Single'},x,y)
end

local function rgba(g,r,green,b,a)
  return g.new(types.Color,{'System.Single','System.Single','System.Single','System.Single'},r,green,b,a)
end

local function create(g)
  types={}
  for _,name in ipairs({'GameObject','Object','Canvas','Vector2','Color','Font','Camera','Screen','Resources','RectTransform'}) do
    types[name]=assert(g.find('UnityEngine',name),name)
  end
  for _,name in ipairs({'Text','Outline'}) do
    types[name]=g.reflection_type(g.find('UnityEngine.UI',name))
  end
  local image=g.find('Lens.Framework.UI','LImage')
  types.image=image and g.reflection_type(image)
  types.rect=g.reflection_type(types.RectTransform)
  local root=g.new(types.GameObject,signature,'AzurLua_KiboCaptureBookHUD')
  ui={root=root,markers={},visible=true}
  local canvas=g.invoke(root,'AddComponent',component,g.reflection_type(types.Canvas))
  g.invoke(canvas,'set_renderMode',{'UnityEngine.RenderMode'},0)
  g.invoke(canvas,'set_sortingOrder',{'System.Int32'},29810)
  g.invoke(types.Object,'DontDestroyOnLoad',{'UnityEngine.Object'},root)
  ui.transform=g.invoke(root,'get_transform',none)
  local ok,font=pcall(g.invoke,types.Font,'CreateDynamicFontFromOSFont',{'System.String','System.Int32'},'Microsoft YaHei',16)
  if ok and font then ui.font,ui.owns_font=font,true
  else
    ui.font=g.invoke(types.Resources,'GetBuiltinResource',{'System.Type','System.String'},
      g.reflection_type(types.Font),'LegacyRuntime.ttf')
  end
  ui.center,ui.left=v2(g,0.5,0.5),v2(g,0,0.5)
  ui.tint,ui.edge=rgba(g,0.86,1,0.94,1),rgba(g,0.04,0.08,0.07,0.98)
end

local function anchor(g,node,parent,point)
  g.invoke(node,'SetParent',{'UnityEngine.Transform','System.Boolean'},parent,false)
  g.invoke(node,'set_anchorMin',vector,point)
  g.invoke(node,'set_anchorMax',vector,point)
end

local function marker(g,target)
  local root=g.new(types.GameObject,signature,'KiboCaptureProgress')
  local text=g.invoke(root,'AddComponent',component,types.Text)
  local rect=g.invoke(root,'GetComponent',component,types.rect)
  anchor(g,rect,ui.transform,ui.center)
  g.invoke(text,'set_font',{'UnityEngine.Font'},ui.font)
  g.invoke(text,'set_alignment',{'UnityEngine.TextAnchor'},3)
  g.invoke(text,'set_color',colour,ui.tint)
  g.invoke(text,'set_raycastTarget',{'System.Boolean'},false)
  g.invoke(text,'set_horizontalOverflow',{'UnityEngine.HorizontalWrapMode'},1)
  local outline=g.invoke(root,'AddComponent',component,types.Outline)
  g.invoke(outline,'set_effectColor',colour,ui.edge)
  g.invoke(outline,'set_effectDistance',vector,v2(g,1,-1))
  local result={object=root,text=text,rect=rect,visible=true}
  if types.image and target.pet.icon then
    local node=g.new(types.GameObject,signature,'KiboCapturePortrait')
    local portrait=g.invoke(node,'AddComponent',component,types.image)
    result.icon=g.invoke(node,'GetComponent',component,types.rect)
    anchor(g,result.icon,rect,ui.left)
    g.invoke(portrait,'set_preserveAspect',{'System.Boolean'},true)
    g.invoke(portrait,'set_raycastTarget',{'System.Boolean'},false)
    pcall(g.invoke,portrait,'LoadSprite',{'System.String','System.Boolean','Azur.Gameplay.UI.ELImageLoadType','System.Action'},
      target.pet.icon,true,2,nil)
  end
  return result
end

local function project(g,camera,position,width,height,scale)
  local p=g.invoke(camera,'WorldToViewportPoint',{'UnityEngine.Vector3'},position)
  local x,y=(g.get(p,'x')-0.5)*width,(g.get(p,'y')-0.5)*height
  local depth=g.get(p,'z')
  if x~=x or y~=y or math.abs(x)==math.huge or math.abs(y)==math.huge then return end
  local horizontal=x*(depth<=0 and -1 or 1)
  local inset=horizontal>=0 and 330 or 160
  local max_x,max_y=math.max(1,width/2-inset*scale),math.max(1,height/2-65*scale)
  if depth>0 and math.abs(x)<=max_x and math.abs(y)<=max_y then
    return x,math.max(-max_y,y-24*scale),''
  end
  if depth<=0 then x,y=-x,-y end
  if math.abs(x)+math.abs(y)<0.001 then y=-1 end
  local a,b=math.abs(x)/max_x,math.abs(y)/max_y
  local arrow=a>=b and (x<0 and '← ' or '→ ') or (y<0 and '↓ ' or '↑ ')
  return x/math.max(a,b),y/math.max(a,b),arrow
end

local function separate(placed,x,y,height,scale)
  local limit=math.max(1,height/2-58*scale)
  local gap=24*scale
  for _,step in ipairs({0,1,-1,2,-2,3,-3,4,-4,5,-5}) do
    local row=math.max(-limit,math.min(limit,y+step*gap))
    local clear=true
    for _,p in ipairs(placed) do
      if math.abs(x-p.x)<180*scale and math.abs(row-p.y)<gap then clear=false; break end
    end
    if clear then placed[#placed+1]={x=x,y=row}; return row end
  end
  return y
end

local function update(g,tag,x,y,scale,label)
  if not tag.visible then set_active(g,tag.object,true); tag.visible=true end
  if tag.scale~=scale then
    g.invoke(tag.rect,'set_sizeDelta',vector,v2(g,140*scale,24*scale))
    g.invoke(tag.text,'set_fontSize',{'System.Int32'},math.floor(15*scale+0.5))
    if tag.icon then
      g.invoke(tag.icon,'set_sizeDelta',vector,v2(g,21*scale,21*scale))
      g.invoke(tag.icon,'set_anchoredPosition',vector,v2(g,-13*scale,0))
    end
    tag.scale=scale
  end
  x,y=math.floor(x+0.5),math.floor(y+0.5)
  if tag.x~=x or tag.y~=y then
    g.invoke(tag.rect,'set_anchoredPosition',vector,v2(g,x,y))
    tag.x,tag.y=x,y
  end
  if tag.label~=label then
    g.invoke(tag.text,'set_text',signature,label)
    tag.label=label
  end
end

function overlay.hide(g)
  if ui and ui.visible then set_active(g,ui.root,false); ui.visible=false end
end

function overlay.draw(g,targets)
  if #targets==0 then overlay.hide(g); return end
  if not ui then create(g) end
  local camera=g.invoke(types.Camera,'get_main',none)
  if not camera then overlay.hide(g); return end
  if not ui.visible then set_active(g,ui.root,true); ui.visible=true end
  local width,height=g.invoke(types.Screen,'get_width',none),g.invoke(types.Screen,'get_height',none)
  local scale=math.max(0.75,math.min(1.75,height/1080))
  local placed,used={},{}
  for _,target in ipairs(targets) do
    local x,y,arrow=project(g,camera,target.where,width,height,scale)
    if x then
      local tag=ui.markers[target.id]
      if not tag then tag=marker(g,target); ui.markers[target.id]=tag end
      y=separate(placed,x,y,height,scale)
      update(g,tag,x,y,scale,('%s%s %d/5 · %s%dm'):format(arrow,target.pet.name,target.have,target.approximate and '约' or '',
        math.floor(math.sqrt(target.distance_sq)+0.5)))
      used[target.id]=true
    end
  end
  for id,tag in pairs(ui.markers) do
    if tag.visible and not used[id] then set_active(g,tag.object,false); tag.visible=false end
  end
end

function overlay.clear(g)
  if not ui then return end
  local old=ui
  ui=nil
  g.invoke(types.Object,'Destroy',{'UnityEngine.Object'},old.root)
  if old.owns_font then g.invoke(types.Object,'Destroy',{'UnityEngine.Object'},old.font) end
end

return overlay
