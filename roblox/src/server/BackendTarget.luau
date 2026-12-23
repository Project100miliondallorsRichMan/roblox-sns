--!strict
local LOCAL_URL = "http://localhost:8080"
local AWS_URL = "https://roblox-sns-dev.duckdns.org"

local BackendTarget = {}

function BackendTarget.choose(isStudio: boolean, hasSecret: boolean): string?
	if not isStudio then
		return AWS_URL
	end
	return if hasSecret then LOCAL_URL else nil
end

return BackendTarget
