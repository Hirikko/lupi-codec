local json = require("dkjson")
local Cores = require("cores")

local Validator = {}

function Validator.is_tiled_map(path)
  if not path then return false end
  local f = io.open(path, "r")
  if not f then return false end
  local content = f:read("*a")
  f:close()

  local is_likely_tiled = content:match('"tiledversion"') and content:match('"type"%s*:%s*"map"')
  if not is_likely_tiled then
    return false
  end

  local ok, data = pcall(json.decode, content)
  if not ok then return false end
  return data.tiledversion and data.type == "map"
end

local function raise_error(msg)
  error(msg)
end

function Validator.validate_map_attributes(map)
  if map.compressionlevel ~= -1 then
    raise_error("Ops! Apenas mapas sem compressao (csv) sao suportados")
  end

  if map.infinite then
    raise_error("Ops! Mapas infinitos nao sao suportados")
  end

  if map.orientation ~= "orthogonal" then
    raise_error("Ops! Apenas mapas com orientacao ortogonal sao suportados")
  end

  if map.renderorder ~= "right-down" then
    raise_error("Ops! Apenas mapas com render order right-down sao suportados")
  end

  if map.type ~= "map" then
    raise_error("Ops! Apenas mapas sao suportados")
  end
end

local SUPPORTED_LAYER_TYPES = {
  tilelayer = true
}

function Validator.filter_unsupported_layers(map)
  local supported_layers = {}
  local removed_layers = {}

  for _, layer in ipairs(map.layers or {}) do
    if SUPPORTED_LAYER_TYPES[layer.type] then
      table.insert(supported_layers, layer)
    else
      table.insert(removed_layers, layer)
    end
  end

  map.layers = supported_layers

  return removed_layers
end

function Validator.validate_layer_attributes(layer)
  if layer.type ~= "tilelayer" then
    raise_error("Ops! Apenas camadas de tile sao suportadas")
  end

  if layer.x ~= 0 or layer.y ~= 0 then
    raise_error("Ops! O mapa precisa comecar em x = 0 e y = 0")
  end
end

-- Prefixa a mensagem com o mapa e o tileset que falharam, para o erro
-- dizer QUAL arquivo esta fora do limite sem precisar testar por exclusao.
-- map_path e opcional: sem ele, as mensagens voltam ao formato antigo.
local function msg_tileset(map_path, tileset, texto)
    local partes = {}
    if map_path and map_path ~= "" then
        partes[#partes + 1] = "mapa " .. map_path
    end
    local ts = tileset or {}
    if ts.name and ts.name ~= "" then
        partes[#partes + 1] = "tileset '" .. ts.name .. "'"
    end
    if ts.image and ts.image ~= "" then
        partes[#partes + 1] = "imagem " .. ts.image
    end
    if #partes == 0 then return texto end
    return "[" .. table.concat(partes, " | ") .. "]\n" .. texto
end

local function validate_tileset_image(tileset, map_path)
    local largura  = tileset.imagewidth or 0
    local altura   = tileset.imageheight or 0
    local pixels   = largura * altura
    local limite   = 512 * 96
    if pixels > limite then
        raise_error(msg_tileset(map_path, tileset, string.format(
            "Ops! O tamanho da imagem do tileset excede o limite de 49 mil pixels\n"
            .. "  imagem: %dx%d = %d pixels (limite %d, excedeu em %d)",
            largura, altura, pixels, limite, pixels - limite)))
    end
    local filename = tileset.image:match("([^/]+)$") or tileset.image
    if not filename:match("%.png$") then
        raise_error(msg_tileset(map_path, tileset,
            "Ops! Apenas tilesets .png sao suportados"))
    end
    if not filename:match("^[%w_]+%.png$") or #filename > 32 then
        raise_error(msg_tileset(map_path, tileset,
            "Ops! O nome da imagem do tileset " .. filename
            .. " deve conter apenas letras, numeros\ne underline e ter menos de 32 caracteres"))
    end
end

local function validate_tileset_metrics(tileset, map_path)
    local is_square  = tileset.tileheight == tileset.tilewidth
    local has_margin = tileset.tileheight == tileset.margin
    if not is_square or not has_margin then
        raise_error(msg_tileset(map_path, tileset, string.format(
            "Ops! Apenas tilesets com tileheight, tilewidth e margin iguais sao suportados\n"
            .. "Os tiles precisam ser quadrados e com margem configurada\n"
            .. "  tilewidth=%s tileheight=%s margin=%s",
            tostring(tileset.tilewidth), tostring(tileset.tileheight),
            tostring(tileset.margin))))
    end
    if tileset.spacing ~= 0 then
        raise_error(msg_tileset(map_path, tileset, string.format(
            "Ops! Apenas tilesets com spacing igual a zero sao suportados (spacing=%s)",
            tostring(tileset.spacing))))
    end
end

function Validator.validate_tileset(tileset, map_path)
    validate_tileset_metrics(tileset, map_path)
    validate_tileset_image(tileset, map_path)
end

local RESERVED_LAYER_NAMES = {
  metadata = true,
  tilesets = true
}

function Validator.validate_reserved_layer_names(layers)
  for _, layer in ipairs(layers) do
    if RESERVED_LAYER_NAMES[layer.name] then
      raise_error(string.format(
        "Ops! O nome '%s' eh reservado e nao pode ser usado como nome de camada",
        layer.name
      ))
    end
  end
end

function Validator.validate_tileset_name(tileset, map_path)
    if not tileset.name or tileset.name == "" then
        raise_error(msg_tileset(map_path, tileset,
            "Ops! Cada tileset precisa ter um nome definido no Tiled"))
    end
end

-- =====================================================================
-- NORMALIZACAO DE NOMES DE TILESET  (hifen -> underline)
-- Roda ANTES da paleta e do manifest, sobre a copia em releases/<ts>/.
-- O /src original NAO e alterado.
-- Escopo: somente imagens de tileset declaradas em mapas Tiled.
-- =====================================================================
local LIMITE_NOME_TILESET = 24   -- caracteres do nome, SEM a extensao .png

local EXTENSOES_TEXTO = {
    lua = true, json = true, txt = true, md = true,
    yaml = true, yml = true, csv = true, tmx = true, tsx = true,
}

local function basename(caminho)
    return caminho:match("([^/]+)$") or caminho
end

local function dirname(caminho)
    return caminho:match("^(.*)/[^/]*$") or ""
end

local function juntar_caminho(base, rel)
    if base == "" then return rel end
    return base .. "/" .. rel
end

-- Resolve "." e "..". Retorna nil se escapar da raiz do release.
local function normalizar_caminho(caminho)
    local partes = {}
    for p in caminho:gmatch("[^/]+") do
        if p == ".." then
            if #partes == 0 then return nil end
            table.remove(partes)
        elseif p ~= "." then
            partes[#partes + 1] = p
        end
    end
    if #partes == 0 then return nil end
    return table.concat(partes, "/")
end

local function arquivo_existe(caminho)
    local f = io.open(caminho, "r")
    if f then f:close() return true end
    return false
end

local function ler_arquivo(caminho)
    local f = io.open(caminho, "r")
    if not f then return nil end
    local c = f:read("*a")
    f:close()
    return c
end

local function escrever_arquivo(caminho, conteudo)
    local f = io.open(caminho, "w")
    if not f then return false end
    f:write(conteudo)
    f:close()
    return true
end

local function escapar_padrao(s)
    return (s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"))
end

-- Divide preservando linhas vazias e CRLF: concat("\n") devolve o original.
local function dividir_linhas(texto)
    local linhas = {}
    local inicio = 1
    while true do
        local fim = texto:find("\n", inicio, true)
        if not fim then
            linhas[#linhas + 1] = texto:sub(inicio)
            break
        end
        linhas[#linhas + 1] = texto:sub(inicio, fim - 1)
        inicio = fim + 1
    end
    return linhas
end

local function aplicar_substituicoes(release_path, files, substituicoes, relatorio)
    for _, rel in ipairs(files) do
        local ext = rel:match("%.([%w]+)$")
        if ext and EXTENSOES_TEXTO[ext:lower()] then
            local abs = release_path .. "/" .. rel
            local conteudo = ler_arquivo(abs)
            if conteudo then
                local linhas = dividir_linhas(conteudo)
                local alterou = false
                for i, linha in ipairs(linhas) do
                    local nova = linha
                    for _, s in ipairs(substituicoes) do
                        nova = nova:gsub(escapar_padrao(s.antigo),
                                         (s.novo:gsub("%%", "%%%%")))
                    end
                    if nova ~= linha then
                        alterou = true
                        relatorio.referencias[#relatorio.referencias + 1] = {
                            arquivo = rel, linha = i, antes = linha, depois = nova,
                        }
                        linhas[i] = nova
                    end
                end
                if alterou and not escrever_arquivo(abs, table.concat(linhas, "\n")) then
                    relatorio.avisos[#relatorio.avisos + 1] =
                        "nao consegui gravar " .. rel .. " (referencias NAO corrigidas)"
                end
            end
        end
    end
end

local function imprimir_relatorio(relatorio)
    if #relatorio.renomeados == 0 and #relatorio.avisos == 0 then return end

    print(Cores.titulo("--- Normalizacao de nomes de tileset ---"))

    for _, r in ipairs(relatorio.renomeados) do
        print(Cores.amarelo(string.format(
            "Ops! O nome da imagem do tileset %s deve conter apenas letras, numeros",
            r.antigo)))
        print(Cores.amarelo("e underline e ter menos de 24 caracteres"))
        print(Cores.verde(string.format("  RENOMEADO: %s  ->  %s", r.de, r.para)))
    end

    for _, a in ipairs(relatorio.avisos) do
        print(Cores.vermelho("  AVISO: " .. a))
    end

    if #relatorio.referencias > 0 then
        local arquivos = {}
        for _, ref in ipairs(relatorio.referencias) do arquivos[ref.arquivo] = true end
        local n_arq = 0
        for _ in pairs(arquivos) do n_arq = n_arq + 1 end

        print(string.format("  Referencias corrigidas: %d linha(s) em %d arquivo(s)",
            #relatorio.referencias, n_arq))
        for _, ref in ipairs(relatorio.referencias) do
            print(string.format("    %s:%d", ref.arquivo, ref.linha))
            print("      - " .. ref.antes)
            print("      + " .. ref.depois)
        end
    end
    print(Cores.titulo("----------------------------------------"))
end

-- Retorna a lista de arquivos atualizada (com os PNGs renomeados).
function Validator.normalizar_nomes_tilesets(release_path, files)
    local relatorio = { renomeados = {}, referencias = {}, avisos = {} }
    local lista = {}
    local indice = {}
    local por_basename = {}

    -- 1) coleta tilesets com hifen a partir dos mapas Tiled
    for _, rel in ipairs(files) do
        if rel:match("%.json$") then
            local abs = release_path .. "/" .. rel
            if Validator.is_tiled_map(abs) then
                local ok, mapa = pcall(json.decode, ler_arquivo(abs) or "")
                if ok and type(mapa) == "table" and type(mapa.tilesets) == "table" then
                    for _, ts in ipairs(mapa.tilesets) do
                        local imagem = ts.image
                        if type(imagem) == "string" and imagem:match("%.png$") then
                            local nome = basename(imagem)
                            if nome:find("-", 1, true) then
                                local png_rel = normalizar_caminho(
                                    juntar_caminho(dirname(rel), imagem))
                                if not png_rel then
                                    relatorio.avisos[#relatorio.avisos + 1] = string.format(
                                        "%s: tileset '%s' aponta para fora do projeto; nao renomeei",
                                        rel, imagem)
                                else
                                    local c = indice[png_rel]
                                    if not c then
                                        c = {
                                            png_rel = png_rel,
                                            antigo  = nome,
                                            novo    = (nome:gsub("-", "_")),
                                        }
                                        indice[png_rel] = c
                                        lista[#lista + 1] = c
                                        por_basename[nome] = (por_basename[nome] or 0) + 1
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 2) valida e renomeia
    local substituicoes = {}
    local mapa_files = {}
    for _, c in ipairs(lista) do
        local stem = c.novo:match("^(.*)%.png$") or c.novo
        local novo_rel = juntar_caminho(dirname(c.png_rel), c.novo)
        local abs_de   = release_path .. "/" .. c.png_rel
        local abs_para = release_path .. "/" .. novo_rel

        local motivo
        if not c.novo:match("^[%w_]+%.png$") then
            motivo = string.format(
                "%s: trocar '-' por '_' nao resolve (restam caracteres invalidos em '%s'); NAO renomeei",
                c.png_rel, c.novo)
        elseif #stem > LIMITE_NOME_TILESET then
            motivo = string.format(
                "%s: mesmo apos a troca o nome '%s' tem %d caracteres (limite %d); NAO renomeei, renomeie manualmente",
                c.png_rel, stem, #stem, LIMITE_NOME_TILESET)
        elseif por_basename[c.antigo] > 1 then
            motivo = string.format(
                "%s: existem tilesets com o mesmo nome '%s' em pastas diferentes; NAO renomeei (ambiguo)",
                c.png_rel, c.antigo)
        elseif not arquivo_existe(abs_de) then
            motivo = string.format("%s: arquivo do tileset nao encontrado no release", c.png_rel)
        elseif arquivo_existe(abs_para) then
            motivo = string.format(
                "%s: destino '%s' JA EXISTE; NAO sobrescrevi", c.png_rel, c.novo)
        end

        if motivo then
            relatorio.avisos[#relatorio.avisos + 1] = motivo
        else
            local ok = os.rename(abs_de, abs_para)
            if not ok then
                relatorio.avisos[#relatorio.avisos + 1] =
                    string.format("%s: falha ao renomear no disco; NAO alterei referencias", c.png_rel)
            else
                relatorio.renomeados[#relatorio.renomeados + 1] = {
                    antigo = c.antigo, de = c.png_rel, para = novo_rel,
                }
                substituicoes[#substituicoes + 1] = { antigo = c.antigo, novo = c.novo }
                mapa_files[c.png_rel] = novo_rel
                c.stem_antigo = c.antigo:match("^(.*)%.png$") or c.antigo
                c.stem_novo   = stem
            end
        end
    end

    -- 3) nome completo primeiro, stem depois (evita dupla substituicao)
    for _, c in ipairs(lista) do
        if c.stem_antigo and c.stem_antigo ~= c.antigo then
            substituicoes[#substituicoes + 1] = {
                antigo = c.stem_antigo, novo = c.stem_novo,
            }
        end
    end

    -- 4) varre e corrige referencias
    if #substituicoes > 0 then
        aplicar_substituicoes(release_path, files, substituicoes, relatorio)
    end

    -- 5) atualiza a lista de arquivos para paleta/manifest
    local novos_files = {}
    for i, rel in ipairs(files) do
        novos_files[i] = mapa_files[rel] or rel
    end

    imprimir_relatorio(relatorio)
    return novos_files, relatorio
end

return Validator
