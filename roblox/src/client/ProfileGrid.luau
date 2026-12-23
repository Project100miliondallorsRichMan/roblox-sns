--!strict

local EXTRA_ROWS = 1

local ProfileGrid = { COLUMNS = 3 }

function ProfileGrid.visibleRange(
	scrollY: number,
	viewHeight: number,
	cellHeight: number,
	count: number
): (number, number)
	if count == 0 then
		return 1, 0
	end
	local rowsAbove = math.max(0, math.floor(scrollY / cellHeight) - EXTRA_ROWS)
	local rowsThroughBottom = math.ceil((scrollY + viewHeight) / cellHeight) + EXTRA_ROWS
	return rowsAbove * ProfileGrid.COLUMNS + 1, math.min(count, rowsThroughBottom * ProfileGrid.COLUMNS)
end

return ProfileGrid
