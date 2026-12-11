-- Session-locked player data on top of a GlobalDataStore. Pure logic: no
-- Players/RunService wiring (that lives in PlayerDataStore), and the store,
-- clock, wait and budget functions are injected so tests can drive it with a
-- fake store that fails on demand.
--
-- Saved record format = the player's data table plus one extra field:
--   _lock = { id = "<JobId>:<n>", at = unix time }   -- nil when released
-- Saves from before session locking have no _lock and load as unlocked.
--
-- Guarantees:
--   * A load that fails never falls back to defaults on a live server (the
--     caller kicks instead), so a DataStore outage can't wipe a save.
--   * Every write is an UpdateAsync that only lands while this session still
--     holds the lock; if another server took it over, the write is cancelled
--     and the session is marked lost (caller kicks) - no clobbering.
--   * A lock held by another server is waited on (it is usually that server's
--     leave-save finishing during a teleport/rejoin) and stolen after
--     lockWaitAttempts or once it is older than lockStaleSeconds.
--   * Saves for one player are serialized (autosave vs receipt vs release).
--   * Studio without API access: one warning, then an "offline" session that
--     is never written (real data is read if reads are allowed).

local SessionStore = {}
SessionStore.__index = SessionStore

export type Session = {
	data: { [string]: any },
	mode: "live" | "offline",
	lockId: string,
	saving: boolean,
	lost: boolean,
}

local function deepCopy(tbl)
	local copy = {}
	for k, v in pairs(tbl) do
		copy[k] = (type(v) == "table") and deepCopy(v) or v
	end
	return copy
end

local function shallowCopy(tbl)
	local copy = {}
	for k, v in pairs(tbl) do
		copy[k] = v
	end
	return copy
end

-- Older saves predate newer fields; fill anything missing from defaults.
local function reconcile(data, defaults)
	for key, value in pairs(defaults) do
		if data[key] == nil then
			data[key] = (type(value) == "table") and deepCopy(value) or value
		end
	end
	return data
end

SessionStore.deepCopy = deepCopy
SessionStore.reconcile = reconcile

-- Errors that retrying won't fix: Studio without API access, unpublished
-- place, missing data store permissions.
function SessionStore.isAccessError(message: any): boolean
	local text = string.lower(tostring(message))
	return string.find(text, "forbidden", 1, true) ~= nil
		or string.find(text, "not allowed", 1, true) ~= nil
		or string.find(text, "api access", 1, true) ~= nil
		or string.find(text, "publish", 1, true) ~= nil
		or string.find(text, "403", 1, true) ~= nil
end

function SessionStore.new(options)
	assert(type(options.defaults) == "table", "defaults required")
	local self = setmetatable({}, SessionStore)
	self.store = options.store -- nil = no DataStore available at all
	self.defaults = options.defaults
	self.jobId = options.jobId or ""
	self.isStudio = options.isStudio == true
	self.keyPrefix = options.keyPrefix or "Player_"
	self.maxAttempts = options.maxAttempts or 4
	self.lockWaitAttempts = options.lockWaitAttempts or 6
	self.lockWaitSeconds = options.lockWaitSeconds or 5
	self.lockStaleSeconds = options.lockStaleSeconds or 600
	self.budgetWaitSeconds = options.budgetWaitSeconds or 10
	self.getBudget = options.getBudget -- (requestType) -> number, optional
	self.now = options.now or os.time
	self.wait = options.wait or task.wait
	self.log = options.log or warn
	self.sessions = {} :: { [number]: Session }
	self.releasing = {} :: { [number]: boolean }
	self.loading = {} :: { [number]: boolean }
	self.counter = 0
	self.accessDenied = self.store == nil -- set once a Studio access error is seen
	self.warnedOffline = false
	return self
end

function SessionStore:key(userId: number): string
	return self.keyPrefix .. tostring(userId)
end

function SessionStore:get(userId: number)
	local session = self.sessions[userId]
	return session and session.data
end

function SessionStore:getSession(userId: number): Session?
	return self.sessions[userId]
end

function SessionStore:isOffline(): boolean
	return self.accessDenied
end

function SessionStore:_warnOffline(reason: any)
	if self.warnedOffline then
		return
	end
	self.warnedOffline = true
	self.log(
		"[PlayerDataStore] DataStores unavailable in Studio ("
			.. tostring(reason)
			.. "). Progress in this test session will NOT be saved. Turn on Game Settings > Security > "
			.. "Enable Studio Access to API Services (place must be published) to test saving."
	)
end

-- Waits (bounded) until the server has request budget, so a burst of joins
-- or a shutdown queues politely instead of failing outright.
function SessionStore:_waitForBudget(requestType)
	if not self.getBudget or requestType == nil then
		return
	end
	local waited = 0
	while waited < self.budgetWaitSeconds do
		local ok, budget = pcall(self.getBudget, requestType)
		if not ok or type(budget) ~= "number" or budget > 0 then
			return
		end
		self.wait(0.5)
		waited += 0.5
	end
end

-- pcall + exponential backoff. Returns ok, result, errorMessage, isAccessError.
function SessionStore:_request(requestType, attempts: number, fn)
	local lastErr
	for attempt = 1, attempts do
		self:_waitForBudget(requestType)
		local ok, result = pcall(fn)
		if ok then
			return true, result, nil, false
		end
		lastErr = result
		-- Only Studio can lack API access; on live servers every error
		-- (incl. transient 5xx ones) gets the full backoff.
		if self.isStudio and SessionStore.isAccessError(result) then
			return false, nil, lastErr, true
		end
		if attempt < attempts then
			self.wait(math.min(2 ^ (attempt - 1), 8))
		end
	end
	return false, nil, lastErr, false
end

local function lockIsForeign(lock, myId: string?): boolean
	return type(lock) == "table" and lock.id ~= myId
end

-- Studio fallback: a session that is never written. Reads real data if the
-- place allows reads, otherwise starts from defaults.
function SessionStore:_openOffline(userId: number, reason: any)
	self.accessDenied = true
	self:_warnOffline(reason)
	local data
	if self.store then
		local ok, result = pcall(function()
			return self.store:GetAsync(self:key(userId))
		end)
		if ok and type(result) == "table" then
			data = result
			data._lock = nil
		end
	end
	data = reconcile(data or deepCopy(self.defaults), self.defaults)
	local session: Session = { data = data, mode = "offline", lockId = "", saving = false, lost = false }
	self.sessions[userId] = session
	return data
end

-- Loads and locks a player's data. stillWanted() is polled between retries
-- (player still in the server?). Returns data, status where status is
-- "ok" | "offline" | "left" | "failed".
function SessionStore:load(userId: number, stillWanted: (() -> boolean)?, requestType)
	-- Two callers racing for the same player (PlayerAdded + the startup
	-- sweep) share one load instead of fighting over the lock.
	while self.loading[userId] do
		self.wait(0.1)
	end
	self.loading[userId] = true
	local ok, data, status = pcall(self._load, self, userId, stillWanted, requestType)
	self.loading[userId] = nil
	if not ok then
		self.log(("[PlayerDataStore] load errored for %d: %s"):format(userId, tostring(data)))
		return nil, "failed"
	end
	return data, status
end

function SessionStore:_load(userId: number, stillWanted: (() -> boolean)?, requestType)
	stillWanted = stillWanted or function()
		return true
	end
	-- A rejoin into this same server must wait for our own leave-save.
	local waited = 0
	while self.releasing[userId] and waited < 30 do
		self.wait(0.25)
		waited += 0.25
	end

	local existing = self.sessions[userId]
	if existing then
		return existing.data, if existing.mode == "offline" then "offline" else "ok"
	end

	if self.accessDenied then
		if self.isStudio then
			return self:_openOffline(userId, "access previously denied"), "offline"
		end
		return nil, "failed"
	end

	self.counter += 1
	local lockId = self.jobId .. ":" .. tostring(self.counter) .. ":" .. tostring(userId)
	local key = self:key(userId)

	for lockAttempt = 1, self.lockWaitAttempts do
		local force = lockAttempt == self.lockWaitAttempts
		local blockedBy = nil
		local corrupt = false
		local ok, record, err, accessError = self:_request(requestType, self.maxAttempts, function()
			return self.store:UpdateAsync(key, function(old)
				blockedBy = nil
				corrupt = false
				if old ~= nil and type(old) ~= "table" then
					corrupt = true
					return nil
				end
				local rec = old or {}
				local lock = rec._lock
				if
					not force
					and lockIsForeign(lock, lockId)
					and type(lock.at) == "number"
					and self.now() - lock.at < self.lockStaleSeconds
				then
					blockedBy = lock.id
					return nil
				end
				rec._lock = { id = lockId, at = self.now() }
				return rec, { userId }
			end)
		end)

		if not ok then
			if accessError and self.isStudio then
				return self:_openOffline(userId, err), "offline"
			end
			if self.isStudio then
				-- e.g. place not published: same treatment as no access.
				return self:_openOffline(userId, err), "offline"
			end
			self.log(("[PlayerDataStore] load failed for %d: %s"):format(userId, tostring(err)))
			return nil, "failed"
		end
		if corrupt then
			self.log(("[PlayerDataStore] save for %d is not a table; refusing to overwrite it"):format(userId))
			return nil, "failed"
		end

		if blockedBy == nil and type(record) == "table" then
			record._lock = nil
			local data = reconcile(record, self.defaults)
			local session: Session = { data = data, mode = "live", lockId = lockId, saving = false, lost = false }
			self.sessions[userId] = session
			if not stillWanted() then
				-- Left while we were loading: hand the lock straight back.
				self:release(userId)
				return nil, "left"
			end
			return data, "ok"
		end

		if not stillWanted() then
			return nil, "left"
		end
		if blockedBy ~= nil and lockAttempt < self.lockWaitAttempts then
			self.wait(self.lockWaitSeconds)
		elseif blockedBy == nil then
			-- UpdateAsync returned without our record (shouldn't happen): retry.
			self.wait(1)
		end
	end
	self.log(("[PlayerDataStore] could not acquire session lock for %d"):format(userId))
	return nil, "failed"
end

-- Writes the session. release = true also drops the lock and the session.
-- Returns ok, status: "ok" | "offline" | "nosession" | "lost" | "failed".
function SessionStore:save(userId: number, release: boolean?, requestType)
	local session = self.sessions[userId]
	if not session then
		return false, "nosession"
	end
	if session.mode == "offline" then
		if release then
			self.sessions[userId] = nil
		end
		return true, "offline"
	end
	if release then
		self.releasing[userId] = true
	end

	-- Serialize writes for this player.
	while session.saving do
		self.wait(0.1)
	end
	if session.lost or self.sessions[userId] ~= session then
		if release then
			self.releasing[userId] = nil
		end
		return false, if session.lost then "lost" else "nosession"
	end
	session.saving = true

	session.data.lastOnline = self.now()
	local lostLock = false
	local ok, _, err, accessError = self:_request(requestType, if release then self.maxAttempts + 1 else self.maxAttempts, function()
		return self.store:UpdateAsync(self:key(userId), function(old)
			lostLock = false
			-- Only write while we still hold the lock. A missing lock or record
			-- means another server took over (and maybe released) or the key
			-- was deleted (RTBF): never write stale data over that.
			if type(old) ~= "table" or type(old._lock) ~= "table" or old._lock.id ~= session.lockId then
				lostLock = true
				return nil
			end
			local record = shallowCopy(session.data)
			record._lock = if release then nil else { id = session.lockId, at = self.now() }
			return record, { userId }
		end)
	end)
	session.saving = false

	local status = "ok"
	if not ok and accessError and self.isStudio then
		-- Studio lost write access mid-session: stop writing, warn once.
		self.accessDenied = true
		self:_warnOffline(err)
		for _, other in self.sessions do
			other.mode = "offline"
		end
		status = "offline"
		ok = true
	elseif not ok then
		status = "failed"
		self.log(("[PlayerDataStore] save failed for %d: %s"):format(userId, tostring(err)))
	elseif lostLock then
		status = "lost"
		session.lost = true
		self.log(("[PlayerDataStore] session for %d was taken over by another server; not saving"):format(userId))
	end

	if release or status == "lost" then
		if self.sessions[userId] == session then
			self.sessions[userId] = nil
		end
	end
	if release then
		self.releasing[userId] = nil
	end
	return status == "ok" or status == "offline", status
end

function SessionStore:release(userId: number, requestType)
	return self:save(userId, true, requestType)
end

function SessionStore:userIds(): { number }
	local ids = {}
	for userId in self.sessions do
		table.insert(ids, userId)
	end
	return ids
end

return SessionStore
