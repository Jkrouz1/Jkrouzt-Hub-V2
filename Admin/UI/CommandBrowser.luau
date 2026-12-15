-- Admin/UI/CommandBrowser: standalone, draggable command catalogue backed directly by Admin/Registry (the single source of truth;
-- plugin commands and live registry changes appear automatically). Selecting a command only DISPLAYS it: a detail panel shows the
-- syntax in an editable box with a Copy button. Nothing here ever executes a command.
-- Layout: header, search, category chips, results list, detail panel. Wide windows (>= 560 px) show list and detail side by side;
-- narrow windows (phones) show the list, and a selection opens the detail view with a Back button.
local ctx=...
local Components=ctx.Require("UI/Components")
local Scope=ctx.Require("Core/Lifecycle").Scope
local BrowserSubscriptions=ctx.Require("Admin/UI/BrowserSubscriptions")
local Browser={}
Browser.WIDE=560
Browser.MAX_RECENT=5
local RECENT_PATH="runtime.admin.recentCommands" -- session only (runtime.*), never persisted
local function make(parent,class,props,children) props=props or {}; props.Parent=parent; return Components.New(class,props,children) end
function Browser.Mount(jk,admin,scope)
	local rendering=jk.Capabilities:Get("Rendering"); local ok,parent=rendering:Invoke("GetGuiParent"); if not ok or not parent then return nil,"rendering GUI parent unavailable" end
	local function theme() return jk.UI and type(jk.UI.GetTheme)=="function" and jk.UI:GetTheme() or Components.Theme end
	local uis=jk.Services.UserInputService
	local gui=Instance.new("ScreenGui"); gui.Name="JkrouztAdminCommands"; gui.ResetOnSpawn=false; gui.IgnoreGuiInset=true; gui.DisplayOrder=143; gui.Enabled=true; gui.Parent=parent
	scope:OnCleanup(function() gui:Destroy() end)

	-- restyle bindings: every themed property is registered once and re-applied when the theme revision changes
	local bindings={}
	local function bind(instance,property,token) bindings[#bindings+1]={instance,property,token}; instance[property]=theme()[token]; return instance end
	local function restyle() local t=theme(); for _,b in ipairs(bindings) do if b[1].Parent then b[1][b[2]]=t[b[3]] end end end

	local window=make(gui,"Frame",{Name="CommandsWindow",AnchorPoint=Vector2.new(0.5,0.5),Position=UDim2.fromScale(0.5,0.5),Size=UDim2.new(0.92,0,0.78,0),BorderSizePixel=0,Visible=false,Active=true,ZIndex=150,ClipsDescendants=true},{Components.Corner(10),Components.New("UISizeConstraint",{MinSize=Vector2.new(280,320),MaxSize=Vector2.new(780,640)})})
	bind(window,"BackgroundColor3","Surface"); local windowStroke=Components.Stroke(theme().Border,0.35,1); windowStroke.Parent=window
	-- header ---------------------------------------------------------------------------------------------------
	local header=make(window,"Frame",{Name="Header",Size=UDim2.new(1,0,0,46),BorderSizePixel=0,Active=true,ZIndex=151})
	bind(header,"BackgroundColor3","Surface2")
	bind(make(header,"Frame",{Name="AccentBar",Size=UDim2.new(0,3,0,22),Position=UDim2.fromOffset(12,12),BorderSizePixel=0,ZIndex=152},{Components.Corner(2)}),"BackgroundColor3","Accent")
	local title=bind(make(header,"TextLabel",{Name="Title",Text="COMMANDS",Position=UDim2.fromOffset(24,5),Size=UDim2.new(1,-130,0,20),BackgroundTransparency=1,Font=Components.Font.Bold,TextSize=13,TextXAlignment=Enum.TextXAlignment.Left,ZIndex=152}),"TextColor3","Text")
	local subtitle=bind(make(header,"TextLabel",{Name="Subtitle",Text="",Position=UDim2.fromOffset(24,25),Size=UDim2.new(1,-130,0,14),BackgroundTransparency=1,Font=Components.Font.Regular,TextSize=9,TextXAlignment=Enum.TextXAlignment.Left,TextTruncate=Enum.TextTruncate.AtEnd,ZIndex=152}),"TextColor3","Muted")
	local minimize=bind(bind(make(header,"TextButton",{Name="Minimize",Text="-",Position=UDim2.new(1,-78,0,8),Size=UDim2.fromOffset(32,30),BorderSizePixel=0,AutoButtonColor=true,Font=Components.Font.Bold,TextSize=14,ZIndex=152},{Components.Corner(6)}),"BackgroundColor3","Surface3"),"TextColor3","Text")
	local close=bind(bind(make(header,"TextButton",{Name="Close",Text="x",Position=UDim2.new(1,-40,0,8),Size=UDim2.fromOffset(32,30),BorderSizePixel=0,AutoButtonColor=true,Font=Components.Font.Bold,TextSize=13,ZIndex=152},{Components.Corner(6)}),"BackgroundColor3","Surface3"),"TextColor3","Text")
	local restore=bind(bind(make(gui,"TextButton",{Name="RestoreCommands",Text="COMMANDS",AnchorPoint=Vector2.new(1,1),Position=UDim2.new(1,-14,1,-120),Size=UDim2.fromOffset(112,36),BorderSizePixel=0,Visible=false,Font=Components.Font.Bold,TextSize=10,ZIndex=150},{Components.Corner(9)}),"BackgroundColor3","AccentStrong"),"TextColor3","Text")
	-- search ---------------------------------------------------------------------------------------------------
	local searchHolder=make(window,"Frame",{Name="SearchHolder",Position=UDim2.fromOffset(10,54),Size=UDim2.new(1,-20,0,34),BorderSizePixel=0,ZIndex=151},{Components.Corner(7)})
	bind(searchHolder,"BackgroundColor3","Background")
	local search=make(searchHolder,"TextBox",{Name="Search",PlaceholderText="Search commands, aliases or descriptions",Text="",ClearTextOnFocus=false,Position=UDim2.fromOffset(10,0),Size=UDim2.new(1,-44,1,0),BackgroundTransparency=1,BorderSizePixel=0,TextSize=11,Font=Components.Font.Regular,TextXAlignment=Enum.TextXAlignment.Left,ZIndex=152})
	bind(search,"TextColor3","Text"); bind(search,"PlaceholderColor3","Faint")
	local clearSearch=bind(make(searchHolder,"TextButton",{Name="ClearSearch",Text="x",AnchorPoint=Vector2.new(1,0.5),Position=UDim2.new(1,-5,0.5,0),Size=UDim2.fromOffset(24,24),BackgroundTransparency=1,BorderSizePixel=0,Visible=false,Font=Components.Font.Bold,TextSize=12,ZIndex=153},{Components.Corner(12)}),"TextColor3","Muted")
	-- category chips ---------------------------------------------------------------------------------------------
	local chips=make(window,"ScrollingFrame",{Name="CategoryChips",Position=UDim2.fromOffset(10,94),Size=UDim2.new(1,-20,0,30),BackgroundTransparency=1,BorderSizePixel=0,ScrollBarThickness=0,CanvasSize=UDim2.new(),AutomaticCanvasSize=Enum.AutomaticSize.X,ScrollingDirection=Enum.ScrollingDirection.X,ZIndex=151},{Components.New("UIListLayout",{FillDirection=Enum.FillDirection.Horizontal,Padding=UDim.new(0,6),SortOrder=Enum.SortOrder.LayoutOrder,VerticalAlignment=Enum.VerticalAlignment.Center})})
	-- body: list pane + detail pane ----------------------------------------------------------------------------
	local body=make(window,"Frame",{Name="Body",Position=UDim2.fromOffset(0,130),Size=UDim2.new(1,0,1,-130),BackgroundTransparency=1,BorderSizePixel=0,ZIndex=151})
	local list=make(body,"ScrollingFrame",{Name="CommandList",Position=UDim2.fromOffset(8,0),Size=UDim2.new(1,-16,1,-8),BackgroundTransparency=1,BorderSizePixel=0,ScrollBarThickness=4,CanvasSize=UDim2.new(),AutomaticCanvasSize=Enum.AutomaticSize.Y,ScrollingDirection=Enum.ScrollingDirection.Y,ZIndex=151},{Components.New("UIListLayout",{Padding=UDim.new(0,4),SortOrder=Enum.SortOrder.LayoutOrder})})
	bind(list,"ScrollBarImageColor3","Faint")
	local detail=make(body,"ScrollingFrame",{Name="CommandDetail",Position=UDim2.new(0.5,4,0,0),Size=UDim2.new(0.5,-12,1,-8),BorderSizePixel=0,ScrollBarThickness=3,CanvasSize=UDim2.new(),AutomaticCanvasSize=Enum.AutomaticSize.Y,ScrollingDirection=Enum.ScrollingDirection.Y,Visible=false,ZIndex=152},{Components.Corner(8),Components.New("UIPadding",{PaddingTop=UDim.new(0,10),PaddingBottom=UDim.new(0,10),PaddingLeft=UDim.new(0,12),PaddingRight=UDim.new(0,12)}),Components.New("UIListLayout",{Padding=UDim.new(0,6),SortOrder=Enum.SortOrder.LayoutOrder})})
	bind(detail,"BackgroundColor3","Surface2"); bind(detail,"ScrollBarImageColor3","Faint")

	local selectedCategory,selectedName,showDetailOnly=nil,nil,false
	local refresh,renderDetail
	local listScope=Scope.new("AdminCommandBrowser/List",jk.Log); scope:OnCleanup(function() listScope:Destroy() end)
	local chipScope=Scope.new("AdminCommandBrowser/Chips",jk.Log); scope:OnCleanup(function() chipScope:Destroy() end)
	local detailScope=Scope.new("AdminCommandBrowser/Detail",jk.Log); scope:OnCleanup(function() detailScope:Destroy() end)

	local function isWide() return window.AbsoluteSize.X>=Browser.WIDE end
	local function recents() local value=jk.State:Get(RECENT_PATH); return type(value)=="table" and value or {} end
	local function pushRecent(name)
		local out={name}
		for _,existing in ipairs(recents()) do if existing~=name and #out<Browser.MAX_RECENT then out[#out+1]=existing end end
		jk.State:Set(RECENT_PATH,out)
	end
	local function notify(title,text,level) if jk.UI and jk.UI.Notify then jk.UI:Notify(title,text,level,4) end end
	local function syntaxOf(command) return admin.Prefix..command.Usage end
	local function copySyntax(text)
		local clipboard=jk.Capabilities:Get("Clipboard")
		if clipboard then
			local copied=clipboard:Invoke("Set",text)
			if copied then notify("Admin commands","Copied "..text.." to the clipboard.","Success"); return end
		end
		notify("Admin command syntax",text,"Info") -- no clipboard capability: show it so it can be typed by hand
	end

	local function layout()
		local wide=isWide()
		if wide then
			list.Size=UDim2.new(0.5,-12,1,-8); detail.Position=UDim2.new(0.5,4,0,0); detail.Size=UDim2.new(0.5,-12,1,-8)
			list.Visible=true; detail.Visible=true
		else
			list.Size=UDim2.new(1,-16,1,-8); detail.Position=UDim2.fromOffset(8,0); detail.Size=UDim2.new(1,-16,1,-8)
			list.Visible=not showDetailOnly; detail.Visible=showDetailOnly and selectedName~=nil
		end
	end

	local function chip(label,key,count,order)
		local active=(selectedCategory==nil and key=="All") or selectedCategory==key
		local t=theme()
		local button=make(chips,"TextButton",{Name="Chip_"..key,Text=label..(count and ("  "..count) or ""),AutomaticSize=Enum.AutomaticSize.X,Size=UDim2.fromOffset(0,26),BackgroundColor3=active and t.AccentStrong or t.Surface3,TextColor3=active and t.Text or t.Muted,BorderSizePixel=0,AutoButtonColor=true,Font=Components.Font.Medium,TextSize=10,LayoutOrder=order,ZIndex=152},{Components.Corner(13),Components.New("UIPadding",{PaddingLeft=UDim.new(0,11),PaddingRight=UDim.new(0,11)})})
		chipScope:Connect(button.Activated,function() selectedCategory=key=="All" and nil or key; showDetailOnly=false; refresh() end)
	end

	local function row(entry,order,container)
		local t=theme(); local selected=entry.Name==selectedName
		local button=make(container,"TextButton",{Name="Command_"..entry.Name,Text="",Size=UDim2.new(1,-6,0,50),BackgroundColor3=selected and t.Surface3 or t.Surface2,BorderSizePixel=0,LayoutOrder=order,AutoButtonColor=true,ZIndex=152},{Components.Corner(7)})
		if selected then make(button,"Frame",{Name="SelectedBar",Size=UDim2.new(0,3,0,28),Position=UDim2.new(0,0,0.5,-14),BackgroundColor3=t.Accent,BorderSizePixel=0,ZIndex=154},{Components.Corner(2)}) end
		local aliasText=#entry.Aliases>0 and ("  "..table.concat(entry.Aliases,", ")) or ""
		make(button,"TextLabel",{Name="Name",Text=entry.Name,Position=UDim2.fromOffset(12,6),Size=UDim2.new(1,-96,0,18),BackgroundTransparency=1,TextColor3=t.Accent,Font=Components.Font.Bold,TextSize=11,TextXAlignment=Enum.TextXAlignment.Left,TextTruncate=Enum.TextTruncate.AtEnd,ZIndex=153})
		make(button,"TextLabel",{Name="Summary",Text=entry.Description,Position=UDim2.fromOffset(12,26),Size=UDim2.new(1,-24,0,17),BackgroundTransparency=1,TextColor3=t.Muted,Font=Components.Font.Regular,TextSize=9,TextXAlignment=Enum.TextXAlignment.Left,TextTruncate=Enum.TextTruncate.AtEnd,ZIndex=153})
		make(button,"TextLabel",{Name="Tag",Text=string.upper(entry.Category),AnchorPoint=Vector2.new(1,0),Position=UDim2.new(1,-10,0,8),Size=UDim2.fromOffset(78,14),BackgroundTransparency=1,TextColor3=t.Faint,Font=Components.Font.Bold,TextSize=8,TextXAlignment=Enum.TextXAlignment.Right,TextTruncate=Enum.TextTruncate.AtEnd,ZIndex=153})
		if aliasText~="" then button.Name="Command_"..entry.Name end
		listScope:Connect(button.Activated,function()
			selectedName=entry.Name; pushRecent(entry.Name); showDetailOnly=not isWide()
			layout(); refresh()
		end)
	end
	local function sectionLabel(text,order)
		make(list,"TextLabel",{Name="Section_"..text,Text=text,Size=UDim2.new(1,-6,0,20),BackgroundTransparency=1,TextColor3=theme().Faint,Font=Components.Font.Bold,TextSize=9,TextXAlignment=Enum.TextXAlignment.Left,LayoutOrder=order,ZIndex=152},{Components.New("UIPadding",{PaddingLeft=UDim.new(0,4)})})
	end

	renderDetail=function(all)
		detailScope:Cleanup()
		for _,child in ipairs(detail:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
		local t=theme(); local command
		for _,entry in ipairs(all) do if entry.Name==selectedName then command=entry end end
		if not command then
			make(detail,"TextLabel",{Name="DetailEmpty",Text="Select a command to see its syntax, aliases and arguments.",Size=UDim2.new(1,0,0,48),BackgroundTransparency=1,TextColor3=t.Muted,Font=Components.Font.Regular,TextSize=10,TextWrapped=true,TextXAlignment=Enum.TextXAlignment.Left,TextYAlignment=Enum.TextYAlignment.Top,LayoutOrder=1,ZIndex=153})
			return
		end
		local order=0
		local function nextOrder() order=order+1; return order end
		if not isWide() then
			local back=make(detail,"TextButton",{Name="Back",Text="< BACK TO LIST",Size=UDim2.new(1,0,0,28),BackgroundColor3=t.Surface3,TextColor3=t.Text,BorderSizePixel=0,Font=Components.Font.Bold,TextSize=9,LayoutOrder=nextOrder(),ZIndex=153},{Components.Corner(6)})
			detailScope:Connect(back.Activated,function() showDetailOnly=false; layout() end)
		end
		make(detail,"TextLabel",{Name="DetailName",Text=command.Name,Size=UDim2.new(1,0,0,24),BackgroundTransparency=1,TextColor3=t.Accent,Font=Components.Font.Bold,TextSize=16,TextXAlignment=Enum.TextXAlignment.Left,TextTruncate=Enum.TextTruncate.AtEnd,LayoutOrder=nextOrder(),ZIndex=153})
		make(detail,"TextLabel",{Name="DetailCategory",Text=string.upper(command.Category),Size=UDim2.new(1,0,0,12),BackgroundTransparency=1,TextColor3=t.Faint,Font=Components.Font.Bold,TextSize=8,TextXAlignment=Enum.TextXAlignment.Left,LayoutOrder=nextOrder(),ZIndex=153})
		make(detail,"TextLabel",{Name="DetailDescription",Text=command.Description~="" and command.Description or "No description provided.",Size=UDim2.new(1,0,0,0),AutomaticSize=Enum.AutomaticSize.Y,BackgroundTransparency=1,TextColor3=t.Text,Font=Components.Font.Regular,TextSize=10,TextWrapped=true,TextXAlignment=Enum.TextXAlignment.Left,TextYAlignment=Enum.TextYAlignment.Top,LayoutOrder=nextOrder(),ZIndex=153})
		make(detail,"TextLabel",{Name="UsageLabel",Text="SYNTAX (editable, never run from here)",Size=UDim2.new(1,0,0,14),BackgroundTransparency=1,TextColor3=t.Faint,Font=Components.Font.Bold,TextSize=8,TextXAlignment=Enum.TextXAlignment.Left,LayoutOrder=nextOrder(),ZIndex=153})
		local syntax=make(detail,"TextBox",{Name="SyntaxBox",Text=syntaxOf(command),ClearTextOnFocus=false,TextEditable=true,MultiLine=false,Size=UDim2.new(1,0,0,32),BackgroundColor3=t.Background,TextColor3=t.Text,BorderSizePixel=0,Font=Enum.Font.Code,TextSize=11,TextXAlignment=Enum.TextXAlignment.Left,LayoutOrder=nextOrder(),ZIndex=153},{Components.Corner(6),Components.New("UIPadding",{PaddingLeft=UDim.new(0,8),PaddingRight=UDim.new(0,8)})})
		local copy=make(detail,"TextButton",{Name="CopySyntax",Text="COPY SYNTAX",Size=UDim2.new(1,0,0,30),BackgroundColor3=t.AccentStrong,TextColor3=t.Text,BorderSizePixel=0,Font=Components.Font.Bold,TextSize=10,LayoutOrder=nextOrder(),ZIndex=153},{Components.Corner(6)})
		detailScope:Connect(copy.Activated,function() copySyntax(syntax.Text) end)
		if #command.Aliases>0 then
			make(detail,"TextLabel",{Name="Aliases",Text="Aliases: "..table.concat(command.Aliases,", "),Size=UDim2.new(1,0,0,0),AutomaticSize=Enum.AutomaticSize.Y,BackgroundTransparency=1,TextColor3=t.Muted,Font=Components.Font.Regular,TextSize=10,TextWrapped=true,TextXAlignment=Enum.TextXAlignment.Left,LayoutOrder=nextOrder(),ZIndex=153})
		end
		local arguments=type(command.Arguments)=="table" and command.Arguments or {}
		if #arguments>0 then
			make(detail,"TextLabel",{Name="ArgumentsLabel",Text="ARGUMENTS",Size=UDim2.new(1,0,0,14),BackgroundTransparency=1,TextColor3=t.Faint,Font=Components.Font.Bold,TextSize=8,TextXAlignment=Enum.TextXAlignment.Left,LayoutOrder=nextOrder(),ZIndex=153})
			for _,argument in ipairs(arguments) do
				make(detail,"TextLabel",{Name="Argument_"..tostring(argument.Name),Text=string.format("%s  -  %s, %s",tostring(argument.Name),tostring(argument.Type or "string"),argument.Required and "required" or "optional"),Size=UDim2.new(1,0,0,16),BackgroundTransparency=1,TextColor3=t.Muted,Font=Components.Font.Regular,TextSize=10,TextXAlignment=Enum.TextXAlignment.Left,TextTruncate=Enum.TextTruncate.AtEnd,LayoutOrder=nextOrder(),ZIndex=153})
			end
		end
	end

	refresh=function()
		local t=theme()
		-- chips (rebuilt from the live registry so plugin categories appear and disappear)
		chipScope:Cleanup()
		for _,child in ipairs(chips:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
		local categories=admin.Categories(); local all=admin.ListCommands({}); local total=#all
		local stillThere=selectedCategory==nil
		for _,entry in ipairs(categories) do if entry.Name==selectedCategory then stillThere=true end end
		if not stillThere then selectedCategory=nil end
		chip("All","All",total,0)
		for index,entry in ipairs(categories) do chip(entry.Name,entry.Name,entry.Count,index) end
		subtitle.Text=string.format("%d commands  -  prefix %s  -  selecting only shows syntax",total,admin.Prefix)
		clearSearch.Visible=search.Text~=""
		-- results
		listScope:Cleanup()
		for _,child in ipairs(list:GetChildren()) do if child:IsA("GuiObject") then child:Destroy() end end
		local entries=admin.ListCommands({Query=search.Text,Category=selectedCategory})
		local byName={}; for _,entry in ipairs(all) do byName[entry.Name]=entry end
		local order=0
		local function nextOrder() order=order+1; return order end
		if search.Text=="" and selectedCategory==nil then
			local shown=false
			for _,name in ipairs(recents()) do
				if byName[name] then
					if not shown then sectionLabel("RECENT",nextOrder()); shown=true end
					row(byName[name],nextOrder(),list)
				end
			end
			if shown then sectionLabel("ALL COMMANDS",nextOrder()) end
		end
		for _,entry in ipairs(entries) do row(entry,nextOrder(),list) end
		if #entries==0 then
			local empty=make(list,"Frame",{Name="NoResults",Size=UDim2.new(1,-6,0,96),BackgroundTransparency=1,LayoutOrder=1,ZIndex=152})
			make(empty,"TextLabel",{Name="Message",Text=search.Text~="" and ('No commands match "'..search.Text..'"') or "No commands in this category",Size=UDim2.new(1,0,0,22),Position=UDim2.fromOffset(0,10),BackgroundTransparency=1,TextColor3=t.Text,Font=Components.Font.Bold,TextSize=11,ZIndex=153})
			make(empty,"TextLabel",{Name="Hint",Text="Try another word, or clear the search and category filter.",Size=UDim2.new(1,-20,0,28),Position=UDim2.fromOffset(10,32),BackgroundTransparency=1,TextColor3=t.Muted,Font=Components.Font.Regular,TextSize=9,TextWrapped=true,ZIndex=153})
			local reset=make(empty,"TextButton",{Name="ClearFilters",Text="CLEAR FILTERS",AnchorPoint=Vector2.new(0.5,0),Position=UDim2.new(0.5,0,0,62),Size=UDim2.fromOffset(120,26),BackgroundColor3=t.Surface3,TextColor3=t.Text,BorderSizePixel=0,Font=Components.Font.Bold,TextSize=9,ZIndex=153},{Components.Corner(6)})
			listScope:Connect(reset.Activated,function() search.Text=""; selectedCategory=nil; refresh() end)
		end
		if selectedName and not byName[selectedName] then selectedName=nil; showDetailOnly=false end
		renderDetail(all)
		layout()
	end

	local subscriptions=BrowserSubscriptions.new(scope,jk.State,admin.Registry,Scope,function() restyle(); windowStroke.Color=theme().Border; refresh() end,refresh)
	local function startWatching() subscriptions:Start() end
	local function stopWatching() subscriptions:Stop() end
	scope:Connect(search:GetPropertyChangedSignal("Text"),refresh)
	scope:Connect(clearSearch.Activated,function() search.Text="" end)
	scope:Connect(window:GetPropertyChangedSignal("AbsoluteSize"),layout)
	scope:Connect(minimize.Activated,function() window.Visible=false; restore.Visible=true end)
	scope:Connect(close.Activated,function() window.Visible=false; restore.Visible=false; stopWatching() end)
	local open
	scope:Connect(restore.Activated,function() open() end)
	local drag,origin,start=nil,nil,nil
	scope:Connect(header.InputBegan,function(io) if Components.IsPointerPress(io) then drag=io; origin=io.Position; start=window.Position end end)
	scope:Connect(uis.InputChanged,function(io) if drag and Components.IsDragMove(drag,io) then local delta=io.Position-origin; window.Position=start+UDim2.fromOffset(delta.X,delta.Y) end end)
	scope:Connect(uis.InputEnded,function(io) if drag and Components.IsDragEnd(drag,io) then drag=nil end end)
	open=function()
		window.Visible=true; restore.Visible=false; startWatching(); refresh()
		-- focus the search box for keyboard users; on touch devices that would pop the keyboard over the list, so skip it there
		if uis.TouchEnabled~=true then pcall(function() search:CaptureFocus() end) end
	end
	startWatching()
	refresh()
	return {Open=open,Close=function() window.Visible=false; restore.Visible=false; stopWatching() end,Toggle=function() if window.Visible then window.Visible=false; stopWatching() else open() end end,Refresh=refresh,Window=window}
end
return Browser
