-- fur_codec.lua
-- Normaliza o audio do Lupi para a extensao .las (firmware 0.7.5+).
-- Aceita tres formas de entrada e sempre sai como .las, sem tocar nos bytes:
--   1) nome.fur   (fonte original)
--   2) nome       (sem extensao, formato dos releases antigos)
--   3) nome.las   (ja convertido; apenas confirmado no manifesto)
-- O binario NUNCA eh reescrito: usamos os.rename (mesmo filesystem).

local FurCodec = {}

-- Diretorios que podem conter audio SEM extensao (releases legados).
-- .fur e .las sao reconhecidos em qualquer lugar do projeto.
local AUDIO_DIRS = {
    "audio/",
    "music/",
}

local function tem_extensao(base)
    return base:find(".", 1, true) ~= nil
end

local function eh_dir_de_audio(filename)
    for _, prefixo in ipairs(AUDIO_DIRS) do
        if filename:sub(1, #prefixo) == prefixo then
            return true
        end
    end
    return false
end

-- Usado pelo codecs.lua para decidir o dispatch.
function FurCodec.eh_audio(filename)
    if filename:match("%.fur$") or filename:match("%.las$") then
        return true
    end
    local base = filename:match("([^/]+)$") or filename
    if tem_extensao(base) then
        return false          -- tem outra extensao: nao eh audio legado
    end
    return eh_dir_de_audio(filename)
end

local function base_sem_extensao(filename)
    if filename:match("%.fur$") or filename:match("%.las$") then
        return filename:sub(1, -5)   -- remove os 4 caracteres ".fur"/".las"
    end
    return filename
end

function FurCodec.process(filepath, relative_path, _context)
    local novo_path = base_sem_extensao(relative_path) .. ".las"

    -- Caso 3: ja esta no formato alvo. Nao mexe no binario, so confirma.
    if novo_path == relative_path then
        return {
            { type = "KEEP", path = relative_path,
              metadata = { type = "audio", format = "las" } },
        }
    end

    -- filepath = <release_dir>/ + relative_path  ->  recupera o <release_dir>/
    local release_dir  = filepath:sub(1, #filepath - #relative_path)
    local novo_filepath = release_dir .. novo_path

    -- Casos 1 e 2: renomeia .fur (ou sem extensao) para .las, bytes intactos.
    local ok, err = os.rename(filepath, novo_filepath)
    if not ok then
        print("Erro ao renomear audio " .. relative_path ..
              " -> " .. novo_path .. ": " .. tostring(err))
        return nil
    end

    -- DELETE deixa explicito que o caminho antigo sai do manifesto.
    -- O arquivo ja nao existe no disco (foi movido); os.remove falha em silencio.
    return {
        { type = "DELETE", path = relative_path },
        { type = "KEEP",   path = novo_path,
          metadata = { type = "audio", format = "las" } },
    }
end

return FurCodec
