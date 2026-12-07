local opcodeCallbacks = {}
local extendedCallbacks = {}
local extendedJSONCallbacks = {}
local extendedJSONData = {}
local maxPacketSize = 65000

function ProtocolGame:onOpcode(opcode, msg)
  for i, callback in pairs(opcodeCallbacks) do
    if i == opcode then
      callback(self, msg)
      return true
    end
  end
  return false
end

-- O servidor (data/lib/core/player.lua) divide mensagens acima de 8192 bytes em partes:
-- "S" + inicio, "P" + meio, "E" + fim. Aqui as partes sao juntadas antes de chegar a qualquer
-- modulo, entao todos recebem a mensagem inteira. So conta como inicio um "S" seguido de JSON,
-- e "P"/"E" so se ja houver uma mensagem em partes nesse opcode (nao engole texto comum).
local chunkedData = {}

local function joinChunks(opcode, buffer)
  local status = buffer:sub(1, 1)
  if status == "S" then
    local first = buffer:sub(2, 2)
    if first == "{" or first == "[" then
      chunkedData[opcode] = buffer:sub(2)
      return nil
    end
  elseif (status == "P" or status == "E") and chunkedData[opcode] then
    chunkedData[opcode] = chunkedData[opcode] .. buffer:sub(2)
    if status == "P" then
      return nil
    end
    local full = chunkedData[opcode]
    chunkedData[opcode] = nil
    return full
  end
  return buffer
end

function ProtocolGame:onExtendedOpcode(opcode, buffer)
  buffer = joinChunks(opcode, buffer)
  if not buffer then
    return
  end

  local callback = extendedCallbacks[opcode]
  if callback then
    callback(self, opcode, buffer)
  end
  
  callback = extendedJSONCallbacks[opcode]
  if callback then
    local status = buffer:sub(1,1) -- O - just one message, S - start, P - part, E - end
    local data = buffer:sub(2)
    local full
    if status == "S" then
      extendedJSONData[opcode] = data
      return
    elseif status == "P" or status == "E" then
      -- parte sem inicio (perdeu o S): descarta
      if not extendedJSONData[opcode] then return end
      extendedJSONData[opcode] = extendedJSONData[opcode] .. data
      if status == "P" then return end
      full = extendedJSONData[opcode]
      extendedJSONData[opcode] = nil
    else
      -- mensagem unica: nao mexe numa mensagem em partes que ainda esta chegando no mesmo opcode
      full = buffer
    end
    local json_status, json_data = pcall(function() return json.decode(full) end)
    if not json_status then
      error("Invalid data in extended JSON opcode (" .. tostring(json_status) .. "): " .. tostring(json_data))
      return
    end
    callback(self, opcode, json_data)
  end
end

function ProtocolGame.registerOpcode(opcode, callback)
  if opcodeCallbacks[opcode] then
    error('opcode ' .. opcode .. ' already registered will be overriden')
  end

  opcodeCallbacks[opcode] = callback
end

function ProtocolGame.unregisterOpcode(opcode)
  opcodeCallbacks[opcode] = nil
end

function ProtocolGame.registerExtendedOpcode(opcode, callback)
  if not callback or type(callback) ~= 'function' then
    error('Invalid callback.')
  end

  if opcode < 0 or opcode > 255 then
    error('Invalid opcode. Range: 0-255')
  end

  if extendedCallbacks[opcode] then
    error('Opcode is already taken.')
  end

  extendedCallbacks[opcode] = callback
end

function ProtocolGame.unregisterExtendedOpcode(opcode)
  if opcode < 0 or opcode > 255 then
    error('Invalid opcode. Range: 0-255')
  end

  if not extendedCallbacks[opcode] then
    error('Opcode is not registered.')
  end

  extendedCallbacks[opcode] = nil
end

function ProtocolGame.registerExtendedJSONOpcode(opcode, callback)
  if not callback or type(callback) ~= 'function' then
    error('Invalid callback.')
  end

  if opcode < 0 or opcode > 255 then
    error('Invalid opcode. Range: 0-255')
  end

  if extendedJSONCallbacks[opcode] then
    error('Opcode is already taken.')
  end

  extendedJSONCallbacks[opcode] = callback
end

function ProtocolGame.unregisterExtendedJSONOpcode(opcode)
  if opcode < 0 or opcode > 255 then
    error('Invalid opcode. Range: 0-255')
  end

  if not extendedJSONCallbacks[opcode] then
    error('Opcode is not registered.')
  end

  extendedJSONCallbacks[opcode] = nil
end

function ProtocolGame:sendExtendedJSONOpcode(opcode, data)
  if opcode < 0 or opcode > 255 then
    error('Invalid opcode. Range: 0-255')
  end

  if type(data) ~= "table" then
    error('Invalid data type, should be table')
  end
  
  local buffer = json.encode(data)  
  local s = {}
  for i=1, #buffer, maxPacketSize do
     s[#s+1] = buffer:sub(i,i+maxPacketSize - 1)
  end
  if #s == 1 then
    self:sendExtendedOpcode(opcode, s[1])
    return
  end
  self:sendExtendedOpcode(opcode, "S" .. s[1])
  for i=2,#s - 1 do
    self:sendExtendedOpcode(opcode, "P" .. s[i])
  end
  self:sendExtendedOpcode(opcode, "E" .. s[#s])
end
