-- Admin/CommandRoutes: identifies the explicit command-browser aliases without executing command input.
local Routes={}
local aliases={cmd=true}
function Routes.IsBrowserAlias(input,prefix,parser)
	if not parser or type(parser.Parse)~="function" then return false end
	local parsed=parser.Parse(input,prefix)
	return parsed~=nil and aliases[string.lower(parsed.Name or "")] == true
end
return Routes
