-- Pure geometry for Classic window resizing. Coordinates are relative to the UI root.
local ResizeMath = {}

function ResizeMath.Calculate(pointerX, pointerY, grabOffsetX, grabOffsetY, topLeftX, topLeftY,
	viewportWidth, viewportHeight, minWidth, minHeight, maxWidth, maxHeight, margin)
	margin = math.max(0, tonumber(margin) or 0)
	local availableWidth = math.max(minWidth, viewportWidth - topLeftX - margin)
	local availableHeight = math.max(minHeight, viewportHeight - topLeftY - margin)
	local boundedMaxWidth = math.max(minWidth, math.min(maxWidth, availableWidth))
	local boundedMaxHeight = math.max(minHeight, math.min(maxHeight, availableHeight))
	local bottomRightX = pointerX - grabOffsetX
	local bottomRightY = pointerY - grabOffsetY
	local width = math.clamp(bottomRightX - topLeftX, minWidth, boundedMaxWidth)
	local height = math.clamp(bottomRightY - topLeftY, minHeight, boundedMaxHeight)
	return width, height, topLeftX + width * 0.5, topLeftY + height * 0.5
end

return ResizeMath
