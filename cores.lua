-- cores.lua
-- Saida colorida ANSI com deteccao de terminal.
-- Respeita NO_COLOR (https://no-color.org) e FORCE_COLOR / CLICOLOR_FORCE.
local Cores = {}

local CODIGOS = {
    reset    = "\27[0m",
    negrito  = "\27[1m",
    vermelho = "\27[31m",
    verde    = "\27[32m",
    amarelo  = "\27[33m",
}

local function env(nome)
    local v = os.getenv(nome)
    if v == nil or v == "" then return nil end
    return v
end

local function detectar_suporte()
    -- opt-out explicito tem prioridade
    if env("NO_COLOR") then return false end

    -- opt-in explicito
    local forcado = env("FORCE_COLOR") or env("CLICOLOR_FORCE")
    if forcado and forcado ~= "0" then return true end

    if env("TERM") == "dumb" then return false end

    local sep = package.config:sub(1, 1)
    if sep == "\\" then
        -- Windows: só terminais que sabemos suportar ANSI
        if env("WT_SESSION") or env("ANSICON") or env("ConEmuANSI") == "ON" then
            return true
        end
        return false
    end

    -- Unix: o stdout do processo e um terminal?
    -- os.execute herda o fd 1, entao "test -t 1" responde pelo processo pai.
    local ok, resultado = pcall(os.execute, "test -t 1")
    if not ok then return false end
    -- Lua 5.2+/5.4 devolve true; LuaJIT/5.1 devolve 0
    return resultado == true or resultado == 0
end

Cores.ativo = detectar_suporte()

local function envolver(texto, codigo)
    if not Cores.ativo then return texto end
    return codigo .. texto .. CODIGOS.reset
end

function Cores.amarelo(texto)  return envolver(texto, CODIGOS.amarelo) end
function Cores.vermelho(texto) return envolver(texto, CODIGOS.vermelho) end
function Cores.verde(texto)    return envolver(texto, CODIGOS.verde) end
function Cores.titulo(texto)   return envolver(texto, CODIGOS.negrito .. CODIGOS.amarelo) end

return Cores
