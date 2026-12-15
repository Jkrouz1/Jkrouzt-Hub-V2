-- Core/KeybindConfig: pure helpers for persistent advanced binding records.
local KeybindConfig={}
function KeybindConfig.ValidId(id) return type(id)=="string" and id:match("^b%d+$")~=nil end
function KeybindConfig.NextId(bindings)
	local nextIndex,count=1,0
	for id in pairs(type(bindings)=="table" and bindings or {}) do
		count=count+1; local n=tonumber(tostring(id):match("^b(%d+)$")); if n and n>=nextIndex then nextIndex=n+1 end
	end
	return "b"..tostring(nextIndex),count
end
function KeybindConfig.HasKey(bindings,key,exceptId)
	if type(bindings)~="table" then return false end
	for id,binding in pairs(bindings) do if id~=exceptId and type(binding)=="table" and binding.Key==key then return true,id end end
	return false
end
function KeybindConfig.Normalize(binding)
	if type(binding)~="table" then return nil end
	local out={}
	for key,value in pairs(binding) do out[key]=value end
	if out.Enabled==nil then out.Enabled=true end
	if out.ButtonVisible==nil then out.ButtonVisible=true end
	if out.ButtonEnabled==nil then out.ButtonEnabled=true end
	if type(out.Label)~="string" then out.Label="" end
	return out
end
function KeybindConfig.Dispatch(bindings,key,keyCodeFor,invoke,blocked)
	if blocked or type(bindings)~="table" then return 0 end
	local fired=0
	for id,binding in pairs(bindings) do
		if KeybindConfig.ValidId(id) and type(binding)=="table" and binding.Enabled~=false and keyCodeFor(binding.Key)==key then invoke(id,binding); fired=fired+1 end
	end
	return fired
end
return KeybindConfig
