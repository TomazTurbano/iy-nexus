-- ============================================================================
--  KS NEXUS UI  |  camada de interface (Rayfield) para o Infinite Yield
--  Os comandos (addcmd) nao sao tocados. Esta camada so troca a janela fixa
--  do canto inferior direito por uma janela flutuante e adiciona:
--    * botao flutuante movel que abre/fecha o menu (configuravel)
--    * botoes flutuantes de comando (liga/desliga ou gatilho)
--    * aba Buscar (nome, alias e descricao) e aba Config
--  Se o Rayfield nao carregar, a interface classica volta a ser usada.
-- ============================================================================

NexusUI = {Active = false, Starting = false}
NexusUI.FILE = "IY_Nexus.json"
NexusUI.Util = {}

------------------------------------------------------------------------------
-- Funcoes puras (sem API do Roblox): verificaveis fora do jogo
------------------------------------------------------------------------------
function NexusUI.Util.trim(s)
	s = tostring(s or "")
	s = s:gsub("^%s+", "")
	s = s:gsub("%s+$", "")
	return s
end

function NexusUI.Util.clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

function NexusUI.Util.splitFirst(line)
	line = NexusUI.Util.trim(line)
	local name, rest = line:match("^(%S+)%s*(.*)$")
	return name or "", rest or ""
end

function NexusUI.Util.stripPrefix(line, prefix)
	line = NexusUI.Util.trim(line)
	prefix = tostring(prefix or "")
	if prefix ~= "" and line:sub(1, #prefix) == prefix then
		line = NexusUI.Util.trim(line:sub(#prefix + 1))
	end
	return line
end

-- linhas encadeadas/repetidas do IY (a\b, 5^cmd, inf^cmd, !cmd) nao tem um unico nome
function NexusUI.Util.isChained(line)
	line = tostring(line or "")
	return line:find("\\", 1, true) ~= nil or line:find("^", 1, true) ~= nil or line:sub(1, 1) == "!"
end

-- "viewbackpack / viewbp [player] (CLIENT)" -> entrada de indice pesquisavel
function NexusUI.Util.parseEntry(text, desc)
	local U = NexusUI.Util
	text = U.trim(text)
	if text == "" or text:sub(1, 2) == "--" then return nil end
	desc = tostring(desc or "")
	local head = text:match("^(.-)%s+[%[%(]") or text
	local names, namesLower = {}, {}
	for part in head:gmatch("[^/]+") do
		part = U.trim(part)
		if part ~= "" then
			names[#names + 1] = part
			namesLower[#namesLower + 1] = part:lower()
		end
	end
	if #names == 0 then return nil end
	return {
		text = text,
		desc = desc,
		names = names,
		namesLower = namesLower,
		primary = names[1],
		argsHint = U.trim(text:sub(#head + 1)),
		textLower = text:lower(),
		hay = (text .. " " .. desc):lower(),
	}
end

function NexusUI.Util.findEntry(index, name)
	name = tostring(name or ""):lower()
	for i = 1, #index do
		local e = index[i]
		for j = 1, #e.namesLower do
			if e.namesLower[j] == name then return e end
		end
	end
	return nil
end

function NexusUI.Util.search(index, query, limit)
	local U = NexusUI.Util
	query = U.trim(query):lower()
	if query == "" then return {} end
	local words = {}
	for w in query:gmatch("%S+") do words[#words + 1] = w end
	local scored = {}
	for i = 1, #index do
		local e = index[i]
		local ok = true
		for j = 1, #words do
			if not e.hay:find(words[j], 1, true) then
				ok = false
				break
			end
		end
		if ok then
			local score = 100
			for j = 1, #e.namesLower do
				local n = e.namesLower[j]
				if n == query then
					score = math.max(score, 1000)
				elseif n:sub(1, #query) == query then
					score = math.max(score, 800)
				elseif n:find(query, 1, true) then
					score = math.max(score, 600)
				end
			end
			if score == 100 and e.textLower:find(words[1], 1, true) then score = 400 end
			scored[#scored + 1] = {score = score, e = e}
		end
	end
	table.sort(scored, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		local la, lb = #a.e.primary, #b.e.primary
		if la ~= lb then return la < lb end
		return a.e.primary < b.e.primary
	end)
	local out = {}
	for i = 1, math.min(#scored, limit or 40) do out[i] = scored[i].e end
	return out
end

-- pares liga/desliga irregulares (verificados contra os addcmd do script)
NexusUI.Util.CURATED_OFF = {
	freeze = "thaw",
	disableproximityprompts = "enableproximityprompts",
	norender = "render",
}

function NexusUI.Util.offCandidates(name)
	name = tostring(name or ""):lower()
	local c = {}
	local curated = NexusUI.Util.CURATED_OFF[name]
	if curated then c[#c + 1] = curated end
	c[#c + 1] = "un" .. name
	c[#c + 1] = "no" .. name
	if #name > 2 and name:sub(1, 2) == "un" then c[#c + 1] = name:sub(3) end
	return c
end

function NexusUI.Util.resolveOff(name, exists)
	local lname = tostring(name or ""):lower()
	local cands = NexusUI.Util.offCandidates(lname)
	for i = 1, #cands do
		if cands[i] ~= lname and exists(cands[i]) then return cands[i] end
	end
	return nil
end

function NexusUI.Util.makeOffLine(onLine, exists, takesArgs)
	local U = NexusUI.Util
	local name, rest = U.splitFirst(onLine)
	local off = U.resolveOff(name, exists)
	if not off then return nil end
	if rest ~= "" and takesArgs(off) then return off .. " " .. rest end
	return off
end

function NexusUI.Util.defaultConfig()
	return {
		menuButton = {visible = true, text = "IY"},
		buttonsVisible = true,
		closeAfterRun = false,
		buttons = {},
		nextId = 1,
	}
end

function NexusUI.Util.sanitizeConfig(raw)
	local U = NexusUI.Util
	local cfg = U.defaultConfig()
	if type(raw) ~= "table" then return cfg end
	local mb = raw.menuButton
	if type(mb) == "table" then
		if type(mb.visible) == "boolean" then cfg.menuButton.visible = mb.visible end
		if type(mb.text) == "string" and U.trim(mb.text) ~= "" then cfg.menuButton.text = U.trim(mb.text):sub(1, 8) end
		if type(mb.x) == "number" then cfg.menuButton.x = mb.x end
		if type(mb.y) == "number" then cfg.menuButton.y = mb.y end
	end
	if type(raw.buttonsVisible) == "boolean" then cfg.buttonsVisible = raw.buttonsVisible end
	if type(raw.closeAfterRun) == "boolean" then cfg.closeAfterRun = raw.closeAfterRun end
	local maxId = 0
	local seen = {}
	if type(raw.buttons) == "table" then
		for i = 1, math.min(#raw.buttons, 40) do
			local b = raw.buttons[i]
			if type(b) == "table" and type(b.text) == "string" and type(b.on) == "string" and U.trim(b.on) ~= "" then
				local id = b.id
				if type(id) ~= "number" or seen[id] then id = maxId + 1 end
				seen[id] = true
				if id > maxId then maxId = id end
				local entry = {id = id, text = U.trim(b.text):sub(1, 24), on = U.trim(b.on)}
				if entry.text == "" then entry.text = (U.splitFirst(entry.on)) end
				if type(b.off) == "string" and U.trim(b.off) ~= "" then entry.off = U.trim(b.off) end
				if type(b.x) == "number" then entry.x = b.x end
				if type(b.y) == "number" then entry.y = b.y end
				cfg.buttons[#cfg.buttons + 1] = entry
			end
		end
	end
	cfg.nextId = maxId + 1
	return cfg
end

------------------------------------------------------------------------------
-- Persistencia (arquivo proprio; nao mexe no IY_FE.iy)
------------------------------------------------------------------------------
function NexusUI.LoadConfig()
	local raw = nil
	pcall(function()
		if type(readfile) == "function" and type(isfile) == "function" and isfile(NexusUI.FILE) then
			local ok, data = readfile(NexusUI.FILE, true)
			if ok and type(data) == "string" and data ~= "" then
				raw = HttpService:JSONDecode(data)
			end
		end
	end)
	return NexusUI.Util.sanitizeConfig(raw)
end

function NexusUI.SaveConfig()
	if NexusUI.saveQueued then return end
	NexusUI.saveQueued = true
	task.delay(0.6, function()
		NexusUI.saveQueued = false
		if type(writefile) ~= "function" or not NexusUI.cfg then return end
		pcall(function()
			writefile(NexusUI.FILE, HttpService:JSONEncode(NexusUI.cfg), true)
		end)
	end)
end

------------------------------------------------------------------------------
-- Montagem da interface
------------------------------------------------------------------------------
function NexusUI.Init()
	local U = NexusUI.Util
	if NexusUI.Active then return true end

	local okLib, Rayfield = pcall(function()
		return loadstring(game:HttpGet("https://sirius.menu/rayfield"))()
	end)
	if not okLib or type(Rayfield) ~= "table" then
		warn("[KS NEXUS] Rayfield nao carregou; usando a interface classica do IY.", Rayfield)
		return false
	end

	local cfg = NexusUI.LoadConfig()
	NexusUI.cfg = cfg
	local localPlayer = Players.LocalPlayer
	local built = {}
	local legacyNotify = notify

	local ok, err = pcall(function()
		----------------------------------------------------------------------
		-- utilitarios de instancia
		----------------------------------------------------------------------
		local function mk(class, props, parent)
			local inst = Instance.new(class)
			for k, v in pairs(props) do inst[k] = v end
			if parent then inst.Parent = parent end
			return inst
		end

		local function firstOption(opt)
			if type(opt) == "table" then return opt[1] end
			return opt
		end

		local ACCENT_1 = Color3.fromRGB(99, 102, 241)
		local ACCENT_2 = Color3.fromRGB(14, 165, 233)
		local ON_SEQ = ColorSequence.new(ACCENT_1, ACCENT_2)
		local OFF_SEQ = ColorSequence.new(Color3.fromRGB(46, 49, 64), Color3.fromRGB(28, 30, 40))
		local OFF_STROKE = Color3.fromRGB(72, 77, 98)
		local ON_STROKE = Color3.fromRGB(125, 211, 252)
		local DOT_OFF = Color3.fromRGB(120, 124, 140)
		local DOT_ON = Color3.fromRGB(74, 222, 128)
		local DOT_TRIGGER = Color3.fromRGB(56, 189, 248)

		----------------------------------------------------------------------
		-- camada raiz (fica sob o ScreenGui protegido do proprio IY)
		----------------------------------------------------------------------
		local root = mk("Frame", {
			Name = randomString(), BackgroundTransparency = 1, BorderSizePixel = 0,
			Size = UDim2.fromScale(1, 1), Active = false, ZIndex = 50,
		}, PARENT)
		built[#built + 1] = root
		local buttonsLayer = mk("Frame", {
			Name = randomString(), BackgroundTransparency = 1, BorderSizePixel = 0,
			Size = UDim2.fromScale(1, 1), Active = false, ZIndex = 50, Visible = cfg.buttonsVisible,
		}, root)

		local function clampInto(target)
			local rs, ts = root.AbsoluteSize, target.AbsoluteSize
			local x = U.clamp(target.Position.X.Offset, 0, math.max(0, rs.X - ts.X))
			local y = U.clamp(target.Position.Y.Offset, 0, math.max(0, rs.Y - ts.Y))
			target.Position = UDim2.fromOffset(x, y)
		end

		-- arrasta `target` ao segurar `handle`; clique = movimento < 6 px
		local function makeDraggable(handle, target, onClick, onMoved)
			local dragging, moved, dragStart, startPos = false, false, nil, nil
			local conns = {}
			conns[#conns + 1] = handle.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
					dragging, moved = true, false
					dragStart, startPos = input.Position, target.Position
					local ended
					ended = input.Changed:Connect(function()
						if input.UserInputState == Enum.UserInputState.End then
							ended:Disconnect()
							if dragging then
								dragging = false
								if moved then
									if onMoved then onMoved() end
								elseif onClick then
									onClick()
								end
							end
						end
					end)
				end
			end)
			conns[#conns + 1] = UserInputService.InputChanged:Connect(function(input)
				if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
					local delta = input.Position - dragStart
					if not moved and delta.Magnitude < 6 then return end
					moved = true
					target.Position = UDim2.fromOffset(startPos.X.Offset + delta.X, startPos.Y.Offset + delta.Y)
					clampInto(target)
				end
			end)
			return function()
				for _, c in ipairs(conns) do c:Disconnect() end
			end
		end

		----------------------------------------------------------------------
		-- janela Rayfield
		----------------------------------------------------------------------
		local Window = Rayfield:CreateWindow({
			Name = "Infinite Yield  |  KS NEXUS",
			LoadingTitle = "Infinite Yield " .. tostring(currentVersion),
			LoadingSubtitle = "KS NEXUS UI",
			ShowText = "IY",
			Theme = "Default",
			ToggleUIKeybind = Enum.KeyCode.RightShift,
			DisableRayfieldPrompts = true,
			DisableBuildWarnings = true,
			ConfigurationSaving = {Enabled = false},
			Discord = {Enabled = false},
			KeySystem = false,
		})

		local function menuVisible()
			local okv, v = pcall(function() return Rayfield:IsVisible() end)
			if okv and type(v) == "boolean" then return v end
			return NexusUI.menuOpenGuess ~= false
		end
		local function setMenu(v)
			NexusUI.menuOpenGuess = v and true or false
			pcall(function() Rayfield:SetVisibility(v and true or false) end)
		end

		local function mkTab(name, icon)
			local okt, tab = pcall(function() return Window:CreateTab(name, icon) end)
			if okt and tab then return tab end
			return Window:CreateTab(name)
		end

		-- notificacoes do IY passam a usar o Rayfield (com fallback para a classica)
		notify = function(a, b, c)
			local title, body = "Infinite Yield", a
			if b ~= nil then title, body = tostring(a), b end
			local okn = pcall(function()
				Rayfield:Notify({
					Title = tostring(title),
					Content = tostring(body),
					Duration = tonumber(c) or 6,
				})
			end)
			if not okn then pcall(legacyNotify, a, b, c) end
		end

		----------------------------------------------------------------------
		-- indice de comandos (usa a lista da UI antiga: inclui plugins)
		----------------------------------------------------------------------
		local indexCache, indexCount = nil, -1
		local function getIndex()
			local children = CMDsF:GetChildren()
			if indexCache and #children == indexCount then return indexCache end
			local idx = {}
			for _, v in ipairs(children) do
				if v:IsA("TextButton") and v.TextTransparency == 0 then
					local e = U.parseEntry(v.Text, v:GetAttribute("Desc"))
					if e then idx[#idx + 1] = e end
				end
			end
			indexCache, indexCount = idx, #children
			return idx
		end
		local function cmdExists(name)
			local okf, c = pcall(findCmd, name)
			return okf and c ~= nil and c ~= false
		end
		local function takesArgs(name)
			local e = U.findEntry(getIndex(), name)
			return e ~= nil and e.argsHint:find("%[") ~= nil
		end

		local function runLine(line)
			line = U.stripPrefix(line, prefix)
			if line == "" then return end
			execCmd(line, localPlayer, true)
			if cfg.closeAfterRun then setMenu(false) end
		end

		-- acha a TextBox criada pelo Rayfield pelo placeholder (unico) para
		-- ligar Enter e busca ao vivo; se nao achar, os botoes cobrem o uso
		local function findTextBox(placeholder)
			local roots = {}
			pcall(function() if gethui then roots[#roots + 1] = gethui() end end)
			roots[#roots + 1] = COREGUI
			roots[#roots + 1] = PlayerGui
			for _, r in ipairs(roots) do
				local okd, list = pcall(function() return r:GetDescendants() end)
				if okd then
					for _, d in ipairs(list) do
						if d:IsA("TextBox") and d.PlaceholderText == placeholder then return d end
					end
				end
			end
			return nil
		end

		local nx = {}

		----------------------------------------------------------------------
		-- ABA 1: Terminal
		----------------------------------------------------------------------
		local tTerm = mkTab("Terminal", "terminal")
		tTerm:CreateSection("Executar comando")
		local RUN_PH = "Digite o comando e pressione Enter (ex.: fly 50)"
		local runText = ""
		local runInput = tTerm:CreateInput({
			Name = "Comando",
			CurrentValue = "",
			PlaceholderText = RUN_PH,
			RemoveTextAfterFocusLost = false,
			Callback = function(text) runText = text or "" end,
		})
		tTerm:CreateButton({
			Name = "Executar",
			Callback = function()
				runLine(runText)
				pcall(function() runInput:Set("") end)
			end,
		})
		tTerm:CreateParagraph({
			Title = "Dicas",
			Content = "Enter executa. Encadeie com \\ (ex.: noclip\\fly) e repita com 5^1^cmd. A tecla de prefixo abre este menu e foca o campo. RightShift abre/fecha o menu.",
		})

		----------------------------------------------------------------------
		-- ABA 3 (declarada antes por causa das referencias cruzadas): Atalhos
		----------------------------------------------------------------------
		local fields = {text = "", on = "", off = ""}
		local liveButtons = {}
		local listMap, selectedLabel = {}, nil
		local suggestMap = {}
		local listDD, suggestDD, fText, fOn, fOff
		local refreshList, removeButton

		local function defaultCmdPos(entry)
			return UDim2.fromOffset(24, 210 + ((entry.id - 1) % 8) * 48)
		end

		local function createCmdButton(entry)
			local state = {on = false}
			local width = 120
			pcall(function()
				local sz = TextService:GetTextSize(entry.text, 14, Enum.Font.GothamBold, Vector2.new(600, 40))
				width = U.clamp(math.floor(sz.X) + 62, 100, 280)
			end)
			local pos = defaultCmdPos(entry)
			if entry.x and entry.y then pos = UDim2.fromOffset(entry.x, entry.y) end
			local btn = mk("TextButton", {
				Name = randomString(), AutoButtonColor = false, Text = "",
				Size = UDim2.fromOffset(width, 40), Position = pos,
				BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 60,
			}, buttonsLayer)
			mk("UICorner", {CornerRadius = UDim.new(0, 12)}, btn)
			local grad = mk("UIGradient", {Rotation = 20, Color = OFF_SEQ}, btn)
			local stroke = mk("UIStroke", {Color = OFF_STROKE, Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border}, btn)
			local scale = mk("UIScale", {Scale = 1}, btn)
			local dot = mk("Frame", {
				Name = "Dot", Size = UDim2.fromOffset(10, 10), Position = UDim2.new(0, 14, 0.5, -5),
				BackgroundColor3 = entry.off and DOT_OFF or DOT_TRIGGER, BorderSizePixel = 0, ZIndex = 61,
			}, btn)
			mk("UICorner", {CornerRadius = UDim.new(1, 0)}, dot)
			mk("TextLabel", {
				Name = "Label", BackgroundTransparency = 1, Position = UDim2.fromOffset(32, 0),
				Size = UDim2.new(1, -42, 1, 0), Font = Enum.Font.GothamBold, TextSize = 14,
				TextColor3 = Color3.new(1, 1, 1), TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd, Text = entry.text, ZIndex = 61,
			}, btn)

			btn.MouseEnter:Connect(function()
				TweenService:Create(scale, TweenInfo.new(0.12), {Scale = 1.05}):Play()
			end)
			btn.MouseLeave:Connect(function()
				TweenService:Create(scale, TweenInfo.new(0.12), {Scale = 1}):Play()
			end)

			local function applyVisual()
				grad.Color = state.on and ON_SEQ or OFF_SEQ
				TweenService:Create(dot, TweenInfo.new(0.15), {BackgroundColor3 = state.on and DOT_ON or DOT_OFF}):Play()
				TweenService:Create(stroke, TweenInfo.new(0.15), {Color = state.on and ON_STROKE or OFF_STROKE}):Play()
			end
			local function pulse()
				TweenService:Create(stroke, TweenInfo.new(0.1), {Color = ON_STROKE}):Play()
				task.delay(0.14, function()
					if btn.Parent then
						TweenService:Create(stroke, TweenInfo.new(0.25), {Color = OFF_STROKE}):Play()
					end
				end)
			end
			local function onClick()
				if entry.off then
					if state.on then
						execCmd(entry.off, localPlayer, false)
						state.on = false
					else
						execCmd(entry.on, localPlayer, false)
						state.on = true
					end
					applyVisual()
				else
					execCmd(entry.on, localPlayer, false)
					pulse()
				end
			end
			local disconnect = makeDraggable(btn, btn, onClick, function()
				entry.x, entry.y = btn.Position.X.Offset, btn.Position.Y.Offset
				NexusUI.SaveConfig()
			end)
			task.defer(function() if btn.Parent then clampInto(btn) end end)

			liveButtons[entry.id] = {
				entry = entry,
				frame = btn,
				destroy = function()
					disconnect()
					btn:Destroy()
				end,
				resetPos = function()
					entry.x, entry.y = nil, nil
					btn.Position = defaultCmdPos(entry)
				end,
			}
		end

		local EMPTY_LIST_OPT = "(nenhum botao criado)"
		refreshList = function()
			listMap = {}
			local opts = {}
			for _, e in ipairs(cfg.buttons) do
				local label = string.format("#%d  %s  >  %s%s", e.id, e.text, e.on, e.off and ("  /  " .. e.off) or "  (gatilho)")
				listMap[label] = e.id
				opts[#opts + 1] = label
			end
			if #opts == 0 then opts[1] = EMPTY_LIST_OPT end
			selectedLabel = nil
			pcall(function() listDD:Refresh(opts) end)
		end

		removeButton = function(id)
			local h = liveButtons[id]
			if h then
				h.destroy()
				liveButtons[id] = nil
			end
			for i = #cfg.buttons, 1, -1 do
				if cfg.buttons[i].id == id then table.remove(cfg.buttons, i) end
			end
			NexusUI.SaveConfig()
			refreshList()
		end

		local function refreshSuggest(q)
			local name = U.splitFirst(U.stripPrefix(q, prefix))
			suggestMap = {}
			local opts = {}
			for i, e in ipairs(U.search(getIndex(), name, 12)) do
				local key = e.text
				if suggestMap[key] then key = key .. " #" .. i end
				suggestMap[key] = e
				opts[#opts + 1] = key
			end
			if #opts == 0 then opts[1] = "(sem sugestoes)" end
			pcall(function() suggestDD:Refresh(opts) end)
		end

		local function createFromFields()
			local text = U.trim(fields.text)
			local on = U.stripPrefix(fields.on, prefix)
			local offRaw = U.stripPrefix(fields.off, prefix)
			if on == "" then
				notify("Atalhos", "Informe o comando que o botao vai ativar.")
				return
			end
			if not U.isChained(on) then
				local name = U.splitFirst(on)
				if not cmdExists(name) then
					notify("Atalhos", "Comando nao encontrado: " .. tostring(name))
					return
				end
			end
			local off = nil
			if offRaw == "-" then
				off = nil
			elseif offRaw ~= "" then
				if not U.isChained(offRaw) and not cmdExists((U.splitFirst(offRaw))) then
					notify("Atalhos", "Comando de desativar nao encontrado: " .. tostring((U.splitFirst(offRaw))))
					return
				end
				off = offRaw
			elseif not U.isChained(on) then
				off = U.makeOffLine(on, cmdExists, takesArgs)
			end
			if text == "" then text = (U.splitFirst(on)) end
			text = text:sub(1, 24)
			if #cfg.buttons >= 40 then
				notify("Atalhos", "Limite de 40 botoes atingido.")
				return
			end
			local entry = {id = cfg.nextId, text = text, on = on, off = off}
			cfg.nextId = cfg.nextId + 1
			cfg.buttons[#cfg.buttons + 1] = entry
			createCmdButton(entry)
			NexusUI.SaveConfig()
			refreshList()
			notify("Atalhos", off and ("Botao criado: " .. text .. "  (liga: " .. on .. " / desliga: " .. off .. ")")
				or ("Botao criado: " .. text .. "  (gatilho: " .. on .. ")"))
			pcall(function() fText:Set("") end)
			pcall(function() fOn:Set("") end)
			pcall(function() fOff:Set("") end)
		end

		----------------------------------------------------------------------
		-- ABA 2: Buscar
		----------------------------------------------------------------------
		local tSearch = mkTab("Buscar", "search")
		tSearch:CreateSection("Buscar comandos")
		local SEARCH_PH = "Nome, alias ou descricao (ex.: fly, teleport, esp)"
		local PLACEHOLDER_OPT = "(digite acima para buscar)"
		local NO_RESULT_OPT = "(nenhum resultado)"
		local resultMap, picked, argsText = {}, nil, ""
		local resultsDD, detailPara

		local function describe(e)
			local lines = {}
			lines[#lines + 1] = (e.desc ~= "" and e.desc or "Sem descricao.")
			if #e.names > 1 then
				lines[#lines + 1] = "Nomes: " .. table.concat(e.names, ", ")
			end
			if e.argsHint ~= "" then lines[#lines + 1] = "Argumentos: " .. e.argsHint end
			return table.concat(lines, "\n")
		end

		local function doSearch(text)
			local q = U.stripPrefix(text, prefix)
			local results = U.search(getIndex(), q, 40)
			resultMap = {}
			local opts = {}
			for i, e in ipairs(results) do
				local key = e.text
				if resultMap[key] then key = key .. " #" .. i end
				resultMap[key] = e
				opts[#opts + 1] = key
			end
			if #opts == 0 then opts[1] = (q == "" and PLACEHOLDER_OPT or NO_RESULT_OPT) end
			pcall(function() resultsDD:Refresh(opts) end)
			if resultMap[opts[1]] then
				pcall(function() resultsDD:Set({opts[1]}) end)
			else
				picked = nil
				pcall(function() detailPara:Set({Title = "Detalhes", Content = "Selecione um comando na lista."}) end)
			end
		end

		local searchInput = tSearch:CreateInput({
			Name = "Buscar",
			CurrentValue = "",
			PlaceholderText = SEARCH_PH,
			RemoveTextAfterFocusLost = false,
			Callback = function(text) doSearch(text or "") end,
		})
		resultsDD = tSearch:CreateDropdown({
			Name = "Resultados",
			Options = {PLACEHOLDER_OPT},
			CurrentOption = {PLACEHOLDER_OPT},
			MultipleOptions = false,
			Callback = function(opt)
				local e = resultMap[firstOption(opt)]
				if not e then return end
				picked = e
				pcall(function() detailPara:Set({Title = e.text, Content = describe(e)}) end)
			end,
		})
		detailPara = tSearch:CreateParagraph({Title = "Detalhes", Content = "Selecione um comando na lista."})
		tSearch:CreateInput({
			Name = "Argumentos",
			CurrentValue = "",
			PlaceholderText = "Opcional (ex.: 50, ou nome do jogador)",
			RemoveTextAfterFocusLost = false,
			Callback = function(text) argsText = U.trim(text or "") end,
		})
		local function pickedLine()
			if not picked then return nil end
			if argsText ~= "" then return picked.primary .. " " .. argsText end
			return picked.primary
		end
		tSearch:CreateButton({
			Name = "Executar comando selecionado",
			Callback = function()
				local line = pickedLine()
				if not line then
					notify("Buscar", "Selecione um comando na lista primeiro.")
					return
				end
				runLine(line)
			end,
		})
		tSearch:CreateButton({
			Name = "Criar botao flutuante com este comando",
			Callback = function()
				local line = pickedLine()
				if not line then
					notify("Buscar", "Selecione um comando na lista primeiro.")
					return
				end
				pcall(function() fOn:Set(line) end)
				if U.trim(fields.text) == "" then pcall(function() fText:Set(picked.primary) end) end
				notify("Buscar", "Comando enviado para a aba Atalhos. Revise e toque em Criar.")
			end,
		})

		----------------------------------------------------------------------
		-- ABA 3: Atalhos (botoes flutuantes de comando)
		----------------------------------------------------------------------
		local tKeys = mkTab("Atalhos", "mouse-pointer-click")
		tKeys:CreateSection("Criar botao flutuante")
		tKeys:CreateParagraph({
			Title = "Como funciona",
			Content = "O botao liga/desliga o comando: 1o toque executa, 2o toque desfaz. O comando de desligar e achado sozinho (fly > unfly). Deixe vazio para automatico, use - para nenhum (vira gatilho: executa a cada toque). Arraste o botao para onde quiser. O estado liga/desliga reflete so os toques no botao.",
		})
		fText = tKeys:CreateInput({
			Name = "Texto do botao",
			CurrentValue = "",
			PlaceholderText = "Ex.: Voar",
			RemoveTextAfterFocusLost = false,
			Callback = function(text) fields.text = text or "" end,
		})
		fOn = tKeys:CreateInput({
			Name = "Comando (ativar)",
			CurrentValue = "",
			PlaceholderText = "Ex.: fly 50",
			RemoveTextAfterFocusLost = false,
			Callback = function(text)
				fields.on = text or ""
				refreshSuggest(fields.on)
			end,
		})
		suggestDD = tKeys:CreateDropdown({
			Name = "Sugestoes de comando",
			Options = {"(digite o comando acima)"},
			CurrentOption = {"(digite o comando acima)"},
			MultipleOptions = false,
			Callback = function(opt)
				local e = suggestMap[firstOption(opt)]
				if not e then return end
				pcall(function() fOn:Set(e.primary) end)
			end,
		})
		fOff = tKeys:CreateInput({
			Name = "Comando (desativar)",
			CurrentValue = "",
			PlaceholderText = "Vazio = automatico  |  - = nenhum",
			RemoveTextAfterFocusLost = false,
			Callback = function(text) fields.off = text or "" end,
		})
		tKeys:CreateButton({Name = "Criar botao flutuante", Callback = createFromFields})

		tKeys:CreateSection("Meus botoes")
		tKeys:CreateToggle({
			Name = "Mostrar botoes flutuantes de comando",
			CurrentValue = cfg.buttonsVisible,
			Callback = function(v)
				cfg.buttonsVisible = v and true or false
				buttonsLayer.Visible = cfg.buttonsVisible
				NexusUI.SaveConfig()
			end,
		})
		listDD = tKeys:CreateDropdown({
			Name = "Botoes criados",
			Options = {EMPTY_LIST_OPT},
			CurrentOption = {EMPTY_LIST_OPT},
			MultipleOptions = false,
			Callback = function(opt) selectedLabel = firstOption(opt) end,
		})
		tKeys:CreateButton({
			Name = "Remover botao selecionado",
			Callback = function()
				local id = selectedLabel and listMap[selectedLabel]
				if id then
					removeButton(id)
				else
					notify("Atalhos", "Selecione um botao na lista primeiro.")
				end
			end,
		})
		tKeys:CreateButton({
			Name = "Remover todos os botoes",
			Callback = function()
				local ids = {}
				for _, e in ipairs(cfg.buttons) do ids[#ids + 1] = e.id end
				for _, id in ipairs(ids) do removeButton(id) end
			end,
		})

		----------------------------------------------------------------------
		-- botao flutuante do menu
		----------------------------------------------------------------------
		local menuBtn = mk("TextButton", {
			Name = randomString(), AutoButtonColor = false, Text = "",
			Size = UDim2.fromOffset(52, 52),
			Position = UDim2.fromOffset(cfg.menuButton.x or 24, cfg.menuButton.y or 140),
			BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 70,
			Visible = cfg.menuButton.visible,
		}, root)
		mk("UICorner", {CornerRadius = UDim.new(1, 0)}, menuBtn)
		mk("UIGradient", {Rotation = 45, Color = ON_SEQ}, menuBtn)
		mk("UIStroke", {Color = Color3.new(1, 1, 1), Thickness = 1.5, Transparency = 0.55, ApplyStrokeMode = Enum.ApplyStrokeMode.Border}, menuBtn)
		local menuScale = mk("UIScale", {Scale = 1}, menuBtn)
		local menuLabel = mk("TextLabel", {
			Name = "Label", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
			Font = Enum.Font.GothamBold, TextSize = 17, TextColor3 = Color3.new(1, 1, 1),
			Text = cfg.menuButton.text, ZIndex = 71,
		}, menuBtn)
		menuBtn.MouseEnter:Connect(function()
			TweenService:Create(menuScale, TweenInfo.new(0.12), {Scale = 1.08}):Play()
		end)
		menuBtn.MouseLeave:Connect(function()
			TweenService:Create(menuScale, TweenInfo.new(0.12), {Scale = 1}):Play()
		end)
		makeDraggable(menuBtn, menuBtn, function()
			setMenu(not menuVisible())
		end, function()
			cfg.menuButton.x, cfg.menuButton.y = menuBtn.Position.X.Offset, menuBtn.Position.Y.Offset
			NexusUI.SaveConfig()
		end)
		task.defer(function() if menuBtn.Parent then clampInto(menuBtn) end end)

		----------------------------------------------------------------------
		-- painel avancado: reaproveita os editores originais do IY
		-- (keybinds, aliases, waypoints, plugins) dentro de uma janela movel
		----------------------------------------------------------------------
		local adv = mk("Frame", {
			Name = randomString(), BackgroundColor3 = Color3.fromRGB(24, 26, 34), BorderSizePixel = 0,
			Size = UDim2.fromOffset(250, 201), Position = UDim2.new(0.5, -125, 0.5, -100),
			Visible = false, Active = true, ZIndex = 80,
		}, root)
		mk("UICorner", {CornerRadius = UDim.new(0, 10)}, adv)
		mk("UIStroke", {Color = OFF_STROKE, Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border}, adv)
		local advTitle = mk("TextLabel", {
			Name = "Title", BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 0),
			Size = UDim2.new(1, -40, 0, 26), Font = Enum.Font.GothamBold, TextSize = 13,
			TextColor3 = Color3.new(1, 1, 1), TextXAlignment = Enum.TextXAlignment.Left,
			Text = "Painel avancado do IY", ZIndex = 81, Active = true,
		}, adv)
		local advClose = mk("TextButton", {
			Name = "Close", BackgroundTransparency = 1, Position = UDim2.new(1, -28, 0, 0),
			Size = UDim2.fromOffset(28, 26), Font = Enum.Font.GothamBold, TextSize = 14,
			TextColor3 = Color3.fromRGB(200, 204, 220), Text = "X", ZIndex = 82,
		}, adv)
		local advBody = mk("Frame", {
			Name = "Body", BackgroundTransparency = 1, BorderSizePixel = 0, ClipsDescendants = true,
			Position = UDim2.fromOffset(0, 26), Size = UDim2.fromOffset(250, 175), ZIndex = 81,
		}, adv)
		advClose.MouseButton1Click:Connect(function() adv.Visible = false end)
		makeDraggable(advTitle, adv, nil, nil)

		local function showAdv()
			adv.Visible = true
			task.defer(function() clampInto(adv) end)
		end
		local function openSub(frame)
			showAdv()
			frame:TweenPosition(UDim2.new(0, 0, 0, 0), "InOut", "Quart", 0.3, true, nil)
			task.delay(0.3, function() SettingsHolder.Visible = false end)
		end

		----------------------------------------------------------------------
		-- ABA 4: Config
		----------------------------------------------------------------------
		local tCfg = mkTab("Config", "settings")
		tCfg:CreateSection("Interface")
		tCfg:CreateToggle({
			Name = "Mostrar botao flutuante do menu",
			CurrentValue = cfg.menuButton.visible,
			Callback = function(v)
				cfg.menuButton.visible = v and true or false
				menuBtn.Visible = cfg.menuButton.visible
				NexusUI.SaveConfig()
				if not cfg.menuButton.visible then
					notify("Config", "Botao oculto. Abra o menu com RightShift ou com a tecla de prefixo.")
				end
			end,
		})
		tCfg:CreateInput({
			Name = "Texto do botao do menu",
			CurrentValue = cfg.menuButton.text,
			PlaceholderText = "IY (ate 8 caracteres)",
			RemoveTextAfterFocusLost = false,
			Callback = function(text)
				text = U.trim(text or ""):sub(1, 8)
				if text == "" then return end
				cfg.menuButton.text = text
				menuLabel.Text = text
				NexusUI.SaveConfig()
			end,
		})
		tCfg:CreateToggle({
			Name = "Fechar o menu depois de executar um comando",
			CurrentValue = cfg.closeAfterRun,
			Callback = function(v)
				cfg.closeAfterRun = v and true or false
				NexusUI.SaveConfig()
			end,
		})
		tCfg:CreateButton({
			Name = "Resetar posicao dos botoes flutuantes",
			Callback = function()
				cfg.menuButton.x, cfg.menuButton.y = nil, nil
				menuBtn.Position = UDim2.fromOffset(24, 140)
				for _, h in pairs(liveButtons) do h.resetPos() end
				NexusUI.SaveConfig()
			end,
		})

		tCfg:CreateSection("Infinite Yield")
		tCfg:CreateInput({
			Name = "Prefixo",
			CurrentValue = tostring(prefix),
			PlaceholderText = "1 caractere",
			RemoveTextAfterFocusLost = false,
			Callback = function(text)
				text = U.trim(text or "")
				if text == "" then return end
				local ch = text:sub(1, 1)
				if ch ~= prefix then PrefixBox.Text = ch end
			end,
		})
		tCfg:CreateToggle({
			Name = "Registrar chat (chat logs)",
			CurrentValue = logsEnabled and true or false,
			Callback = function(v)
				logsEnabled = v and true or false
				pcall(function() Toggle.Text = v and "Enabled" or "Disabled" end)
				updatesaves()
			end,
		})
		tCfg:CreateToggle({
			Name = "Registrar entradas de jogadores (join logs)",
			CurrentValue = jLogsEnabled and true or false,
			Callback = function(v)
				jLogsEnabled = v and true or false
				pcall(function() Toggle_2.Text = v and "Enabled" or "Disabled" end)
				updatesaves()
			end,
		})
		tCfg:CreateButton({
			Name = "Abrir janela de logs",
			Callback = function() execCmd("logs", localPlayer, false) end,
		})

		tCfg:CreateSection("Editores do Infinite Yield")
		tCfg:CreateButton({Name = "Editar keybinds", Callback = function() openSub(KeybindsFrame) end})
		tCfg:CreateButton({Name = "Editar aliases", Callback = function() openSub(AliasesFrame) end})
		tCfg:CreateButton({Name = "Editar / ir para waypoints", Callback = function() openSub(PositionsFrame) end})
		tCfg:CreateButton({
			Name = "Gerenciar plugins",
			Callback = function()
				if writefileExploit() then
					openSub(PluginsFrame)
				else
					notify("Incompatible Exploit", "Your exploit is unable to use plugins (missing read/writefile)")
				end
			end,
		})
		tCfg:CreateButton({
			Name = "Editar event binds",
			Callback = function()
				eventEditor.Frame:TweenPosition(UDim2.new(0.5, -175, 0.5, -101), "InOut", "Quart", 0.5, true, nil)
			end,
		})
		tCfg:CreateButton({
			Name = "Editar tema (cores do IY)",
			Callback = function()
				local fired = false
				pcall(function()
					for _, c in ipairs(getconnections(ColorsButton.MouseButton1Click)) do
						c:Fire()
						fired = true
					end
				end)
				if not fired then
					showAdv()
					notify("Tema", "Toque em \"Edit Theme\" no painel avancado.")
				end
			end,
		})
		tCfg:CreateButton({Name = "Abrir painel avancado completo", Callback = showAdv})

		----------------------------------------------------------------------
		-- botoes salvos + ligacoes finais
		----------------------------------------------------------------------
		for _, entry in ipairs(cfg.buttons) do createCmdButton(entry) end
		refreshList()

		-- Enter no campo de comando e busca ao vivo (melhor esforco)
		task.spawn(function()
			task.wait(0.6)
			local runBox = findTextBox(RUN_PH)
			if runBox then
				nx.runBox = runBox
				runBox.FocusLost:Connect(function(enter)
					if enter then
						runLine(runBox.Text)
						pcall(function() runInput:Set("") end)
					end
				end)
			end
			local searchBox = findTextBox(SEARCH_PH)
			if searchBox then
				local ticket = 0
				searchBox:GetPropertyChangedSignal("Text"):Connect(function()
					ticket = ticket + 1
					local mine = ticket
					task.delay(0.2, function()
						if mine == ticket then doSearch(searchBox.Text) end
					end)
				end)
			end
		end)

		-- a tecla de prefixo abre o menu e foca o campo de comando
		NexusUI.OnPrefixKey = function()
			task.spawn(function()
				RunService.RenderStepped:Wait()
				if not menuVisible() then
					setMenu(true)
					task.wait(0.5)
				end
				if nx.runBox then pcall(function() nx.runBox:CaptureFocus() end) end
			end)
		end

		-- reposiciona botoes quando a tela muda de tamanho
		root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			clampInto(menuBtn)
			for _, h in pairs(liveButtons) do clampInto(h.frame) end
			clampInto(adv)
		end)

		-- por ultimo: tira os editores antigos do Holder e esconde a janela fixa
		Settings.Parent = advBody
		Settings.Position = UDim2.new(0, 0, 0, 0)
		Settings.Visible = true
		Holder.Visible = false
		pcall(function() NexusLegacyQuickCapture.Visible = false end)
	end)

	if not ok then
		warn("[KS NEXUS] Falha ao montar a UI nova, voltando para a classica:", err)
		pcall(function() Rayfield:Destroy() end)
		for _, inst in ipairs(built) do pcall(function() inst:Destroy() end) end
		pcall(function()
			Settings.Parent = Holder
			Settings.Position = UDim2.new(0, 0, 0, 220)
		end)
		notify = legacyNotify
		NexusUI.OnPrefixKey = nil
		return false
	end

	NexusUI.Active = true
	return true
end

function NexusUI.Boot()
	pcall(function() Holder.Visible = false end)
	task.spawn(function()
		local okInit, built = pcall(NexusUI.Init)
		if okInit and built then
			pcall(function() Logo:Destroy() end)
			pcall(function() Credits:Destroy() end)
			pcall(function() IntroBackground:Destroy() end)
			return
		end
		if not okInit then warn("[KS NEXUS] Erro no Init:", built) end
		pcall(function() Holder.Visible = true end)
		NexusUI.RunLegacyIntro()
	end)
end
