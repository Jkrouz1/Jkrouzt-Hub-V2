-- Core/FlightMath: pure camera-relative projection and exponential response helpers.
local FlightMath={}
local function clamp(value,low,high) return math.min(high,math.max(low,value)) end
function FlightMath.Project(moveRight,moveForward,cameraPitch,vertical,speed)
	speed=clamp(tonumber(speed) or 60,0,10000)
	local up=clamp((tonumber(cameraPitch) or 0)*(tonumber(moveForward) or 0)+(tonumber(vertical) or 0),-1,1)
	return (tonumber(moveRight) or 0)*speed,(tonumber(moveForward) or 0)*speed,up*speed
end
function FlightMath.Alpha(responsiveness,dt)
	return 1-math.exp(-clamp(tonumber(responsiveness) or 7,0,100)*math.max(0,tonumber(dt) or 0))
end
return FlightMath
