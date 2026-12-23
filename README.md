# lupi-codec

Processa uma pasta de jogo (sprites, mapas e scripts) e gera um release otimizado com manifesto, paleta de cores e arquivos convertidos para o formato do motor Lupi.

## Versões e Branches

Este repositório possui duas branches principais para suportar diferentes versões do firmware Lupi:

- **`lupi`** (padrão): Para firmware Lupi 0.6.8+ e 0.7.5+. Converte `.fur` → `.las`, e futuramente suportará `.bcol` e `.lfx`.
- **`legado`**: Para firmware Lupi < 0.6.8. Mantém arquivos `.fur` sem extensão no release.

Use a branch `lupi` para novos projetos.
A branch `legado` existe apenas para compatibilidade com jogos antigos.

### Qual branch usar?

- **Branch `lupi`**: Use para projetos novos ou que rodam em firmware Lupi 0.6.8+. O simulador e console Lupi esperam arquivos `.las`.
- **Branch `legado`**: Use apenas se você precisa manter compatibilidade com firmware Lupi antigo (< 0.6.8) que espera arquivos de áudio sem extensão.

## Requisitos

- Lua 5.3 ou superior
- ImageMagick (`magick` disponível no `PATH`)
- Ambiente Unix (Linux, macOS ou WSL)

> **Nota:** O script `run.lua` realiza uma checagem automática das dependências na inicialização. Se o ImageMagick não for encontrado, o codec exibe uma mensagem de erro clara e interrompe a execução antes de processar qualquer arquivo.

> **Nota:** O pipeline usa comandos Unix (`ls`, `test`, `stat`, `cp`, `mkdir -p`, `ln -sfn`, `mv -Tf`). Windows nativo não é suportado; use WSL.

## Uso

```bash
lua run.lua <pasta_entrada> <pasta_saida>
```

### Exemplo

```bash
lua run.lua ../meu-jogo /tmp/meu-jogo-release
```

## O que acontece

1. Checa as dependências (`magick`).
2. Lista e copia os arquivos do projeto para `<pasta_saida>/releases/<timestamp>/`.
3. **Normaliza nomes de imagens de tileset** (hífen → underline) e corrige as referências no release. Roda **antes** da paleta e do manifesto.
4. Extrai as cores dos PNGs e atualiza `master_palette.json`.
5. Gera a lista-fonte do `lupi_manifest.txt` (timestamp + caminho de cada arquivo).
6. Aplica os codecs arquivo por arquivo:
    - PNG → bitmap indexado (extrai cores, converte para BGR555, detecta tiles, limita a 256 cores, remove o PNG original do release).
    - Tiled JSON → script Lua (a cópia `.json` do release é removida).
    - `.fur` → convertido para `.las`, conteúdo binário preservado (branch `lupi`).
    - `.fur` → renomeado sem extensão, conteúdo binário preservado (branch `legado`).
    - `.lua` → mantido sem conversão.
    - Demais arquivos → ignorados.
7. Gera `palette.lua`.
8. Regrava o `lupi_manifest.txt` final com cursor, tamanho e metadados.
9. Atualiza o link simbólico `current`, apontando para o release gerado.

## Normalização de nomes de tileset

O motor Lupi não aceita hífen no nome da imagem de um tileset. Quando o codec encontra um caso assim (ex.: `tile-spzone.png`), em vez de apenas abortar ele:

1. Emite o alerta de nome inválido.
2. Renomeia o arquivo na cópia do release: `tile-spzone.png` → `tile_spzone.png`.
3. Varre os arquivos de texto do release e substitui **o nome completo** e **o nome sem extensão** (o mapa Lua gerado pelo codec usa o nome sem `.png`).
4. Imprime um relatório com arquivo, número da linha e o trecho antes/depois.

O nome completo é substituído antes do nome sem extensão, para não haver dupla aplicação.

### Escopo

- **Somente** imagens declaradas em `tilesets[].image` de mapas Tiled. PNGs de sprites com hífen (ex.: `cela-W34xH64.png`, `eggman-map-31x26.png`) **não são tocados**, porque o código do jogo referencia esses nomes.
- Extensões varridas na busca por referências: `lua`, `json`, `txt`, `md`, `yaml`, `yml`, `csv`, `tmx`, `tsx`.
- Finais de linha CRLF e a linha vazia final são preservados.

### Onde a alteração acontece

Apenas na **cópia** em `releases/<timestamp>/`. O projeto de origem (`/src`) **não é alterado**.

Consequência: o alerta reaparece a cada build. Para eliminá-lo de forma definitiva, renomeie o PNG e as referências no projeto de origem.

### Quando o codec NÃO renomeia

Nesses casos ele avisa com clareza e mantém o arquivo como está, em vez de sobrescrever algo:

| situação | aviso |
|---|---|
| o arquivo de destino já existe | `destino '...' JA EXISTE; NAO sobrescrevi` |
| trocar `-` por `_` não resolve (sobram caracteres inválidos) | `trocar '-' por '_' nao resolve ...` |
| o nome sem extensão passa de 24 caracteres | `... tem N caracteres (limite 24); NAO renomeei, renomeie manualmente` |
| o mesmo basename aparece em pastas diferentes | `... NAO renomeei (ambiguo)` |
| o arquivo do tileset não está no release | `arquivo do tileset nao encontrado no release` |
| o `image` aponta para fora do projeto (`../../..`) | `aponta para fora do projeto; nao renomeei` |

### Exemplo de saída

```text
--- Normalizacao de nomes de tileset ---
Ops! O nome da imagem do tileset tile-spzone.png deve conter apenas letras, numeros
e underline e ter menos de 24 caracteres
  RENOMEADO: fases/specialzone/tile-spzone.png  ->  fases/specialzone/tile_spzone.png
  Referencias corrigidas: 2 linha(s) em 1 arquivo(s)
    fases/specialzone/sp1.json:4201
      -          "image":"tile-spzone.png",
      +          "image":"tile_spzone.png",
    fases/specialzone/sp1.json:4205
      -          "name":"tile-spzone",
      +          "name":"tile_spzone",
----------------------------------------
```

## Saída colorida

O módulo `cores.lua` centraliza as cores ANSI do terminal:

| elemento | cor |
|---|---|
| título e separador do relatório | amarelo negrito |
| alerta `Ops! ...` | amarelo |
| `RENOMEADO:` | verde |
| `AVISO:` (conflito, nome longo, não renomeou) | vermelho |
| `Aviso: N camada(s) nao suportada(s) ...` | amarelo |

As linhas de diff (`-` / `+`) ficam sem cor, por serem conteúdo.

### Detecção de terminal e opt-out

As cores são desligadas automaticamente quando a saída não é um terminal (pipe ou redirecionamento), então logs ficam limpos.

```bash
# colorido (terminal)
lua run.lua jogo/ release

# sem cor por opção explícita
NO_COLOR=1 lua run.lua jogo/ release

# sem cor automático: stdout é um pipe
lua run.lua jogo/ release | cat

# forçando cor mesmo com pipe
FORCE_COLOR=1 lua run.lua jogo/ release | cat
```

Variáveis reconhecidas: `NO_COLOR` (desliga), `FORCE_COLOR` e `CLICOLOR_FORCE` (ligam à força), `TERM=dumb` (desliga). No Windows, só liga em terminais com suporte ANSI (`WT_SESSION`, `ANSICON`, `ConEmuANSI`).

## Áudio: Convertendo VGM para .fur

O formato `.fur` (Furnace Tracker) é o formato nativo de áudio do motor Lupi. Ele permite músicas e efeitos sonoros com controle de canais e volume.

Como o Furnace não importa VGM nativamente, a conversão deve ser feita **antes** de rodar o `lupi-codec`, usando a ferramenta externa `vgm2fur`.

### Como instalar

Você precisa ter o python e pipx instalado.

1. vá até [vgm2fur](https://github.com/std282/vgm2fur)
2. baixe o release `vgm2fur-0.4.1-py3-none-any.whl`
3. execute `pipx install vgm2fur-0.4.1-py3-none-any.whl`

**Nota sobre os chips**:
O vgm2fur suporta nativamente os chips do Master System (SN76489) e do Genesis (YM2612).
Se a música usar chips diferentes, pode ser necessário adaptar o código-fonte da ferramenta (que agora é mantida pela comunidade).

### Fluxo de trabalho

1. Obtenha o arquivo `.vgm` da música ou efeito sonoro.
2. Converta usando o `vgm2fur`:

```bash
vgm2fur input.vgm -o output.fur
```

3. Coloque o arquivo .fur gerado na pasta `src/audio` do seu projeto.
4. Rode o lupi-codec normalmente. Ele removerá a extensão .fur e empacotará o arquivo no release.

## Mapas do Tiled: tratamento de camadas

O codec aceita mapas do Tiled exportados em JSON (`.json`) e processa somente camadas do tipo **Tile Layer** (`tilelayer`).

Camadas de outros tipos — como **Object Layer** (`objectgroup`), **Image Layer** (`imagelayer`) e **Group Layer** (`group`) — são ignoradas durante a conversão. Elas são removidas apenas da estrutura JSON carregada em memória pelo codec; o arquivo JSON original do projeto não é alterado por esse filtro.

Quando um mapa contém camadas suportadas e não suportadas, o processamento continua usando apenas as camadas `tilelayer`, em vez de interromper a conversão por causa das camadas incompatíveis. O codec também informa no terminal quais camadas foram ignoradas.

**Importante:**
- O suporte continua limitado a camadas `tilelayer`; camadas de grupo não são abertas nem achatadas para processar suas camadas filhas.
- As camadas ignoradas não são convertidas para Lua e não aparecem no mapa gerado.
- As demais validações do mapa e dos tilesets continuam sendo aplicadas normalmente.
- O filtro não modifica o arquivo-fonte JSON. Como parte do pipeline, o codec exclui a cópia `.json` presente no release depois de gerar o `.lua`; mantenha o arquivo original do projeto como fonte.

### Vantagens

- **Menos interrupções:** uma camada incompatível não impede a conversão das camadas de tiles que são suportadas.
- **Fluxo de trabalho mais simples:** não é necessário editar e exportar novamente o mapa apenas para remover camadas que o codec não utiliza.
- **Comportamento previsível:** somente camadas `tilelayer` participam da geração do mapa Lua.
- **Diagnóstico claro:** o terminal lista as camadas ignoradas, facilitando identificar o que não entrou no resultado.

## Validações do Tiled

Estas são as restrições verificadas antes de gerar o mapa Lua. Qualquer uma delas interrompe o build com uma mensagem iniciada por `Ops!`.

**Mapa**
- `compressionlevel == -1` — sem compressão (dados em array/CSV)
- `infinite == false` — mapas infinitos não suportados
- `orientation == "orthogonal"`
- `renderorder == "right-down"`
- `type == "map"`

**Camadas**
- somente `tilelayer`
- `x == 0` e `y == 0` — o mapa precisa começar na origem
- nomes reservados, proibidos como nome de camada: `metadata`, `tilesets`

**Tilesets**
- `name` obrigatório
- `tilewidth == tileheight == margin` — tiles quadrados e com margem configurada
- `spacing == 0`
- imagem em `.png`
- nome do arquivo apenas com letras, números e underline
- `imagewidth * imageheight <= 49152` (equivalente a 512×96, o "limite de 49 mil pixels")

As mensagens de erro de tileset identificam o mapa, o nome do tileset e a imagem, junto dos valores medidos, para não ser preciso descobrir o arquivo por tentativa e erro.

> **Atenção:** a mensagem de nome fala em "menos de 24 caracteres", mas o validador aceita até 32 caracteres **incluindo** `.png`. O normalizador usa 24 caracteres **sem** a extensão. Ver *Limitações conhecidas*.

## Tratamento da Paleta e Limite de 256 Cores (`PixelIndexer`)

Para garantir a estabilidade do enquadramento de imagens em diferentes sistemas e ambientes (como CachyOS, WSL Ubuntu, etc.), o codificador aplica travas de segurança na alocação de cores:

### O Problema Resolvido

O formato de imagem utiliza exatamente **1 byte por pixel** para referenciar a paleta de cores (intervalo de `0` a `255`, mapeado via `string.char(index - 1)`).
Em imagens com muitas cores únicas ou variações causadas pela ordem de hash do interpretador Lua em diferentes compilações/sistemas, a criação de cores podia ultrapassar 256 entradas (gerando o erro `bad argument #1 to 'char' (value out of range)`).

### Correções Aplicadas

1. **`pixel_indexer.lua` (Fallback Inteligente)**:
   - Quando a paleta atinge o limite máximo de **256 cores**, o codec não joga mais as cores excedentes em um índice fixo.
   - Foi implementado um mecanismo de **busca por distância de cor (Euclidean RGB)**. Se uma cor excedente precisar ser mapeada, o codec varre a paleta atual e escolhe a cor matematicamente mais próxima (usando a função `color_dist_sq`).
   - Isso evita artefatos visuais (como um outline preto virar verde) e mantém a integridade estética dos sprites.

2. **`image_encoder.lua` (Validação Defensiva)**:
   - Mantida a validação na função `encode_pixel_at` para interceptar e diagnosticar imediatamente qualquer índice fora do intervalo permitido (`0` a `255`) antes de realizar a conversão com `string.char`.

## Estrutura de saída

```text
<pasta_saida>/
  current/ -> releases/<timestamp>/
  master_palette.json
  releases/
    <timestamp>/
      lupi_manifest.txt
      palette.lua
      ... (arquivos processados)
```

## Arquivos principais

- `run.lua` — orquestra o processamento e a geração do release.
- `manifest.lua` — gera e salva o manifesto.
- `pipeline.lua` — aplica os codecs aos arquivos do release.
- `codecs.lua` — seleciona o codec de acordo com o arquivo.
- `cores.lua` — saída colorida ANSI com detecção de terminal e opt-out por ambiente.
- `fur_codec.lua` — processa arquivos `.fur` (converte para `.las` ou remove extensão).
- `image_codec.lua` — converte PNGs para bitmap indexado.
- `image_reader.lua` — lê os pixels RGBA via ImageMagick e valida antes de codificar.
- `image_validator.lua` — checa dimensões e contagem de cores via `magick identify`.
- `pixel_indexer.lua` — gerencia o índice de pixels e aplica o limite de 256 cores.
- `image_encoder.lua` — codifica os dados brutos de imagem e valida intervalos de bytes.
- `tiled_codec.lua` — converte mapas Tiled JSON para Lua e filtra camadas não suportadas.
- `tiled_validator.lua` — valida mapas, camadas e tilesets, e normaliza nomes de imagens de tileset.
- `tiled_processor.lua` — processa tilesets e dados de camada, converte GID do Tiled para ID do Lupi.
- `tiled_generator.lua` — gera o script Lua do mapa.
- `pass_through_codec.lua` — mantém arquivos Lua sem conversão.
- `ignore_codec.lua` — identifica arquivos que devem ser ignorados.
- `colors_manager.lua` — gerencia a paleta de cores.
- `bit.lua` — biblioteca local de operações bitwise (usada pelo `tiled_processor`).
- `dkjson.lua` — biblioteca JSON escrita em Lua.

## Limitações conhecidas

- **Timestamp do release:** o diretório usa `os.time()`. Dois builds no mesmo segundo escrevem na mesma pasta.
- **Um erro aborta tudo:** uma falha de validação em qualquer mapa interrompe o build inteiro; ainda não há coleta de erros por arquivo.
- **Somente Unix:** os comandos de shell usados não têm equivalente nativo no Windows.
- **Mensagem desatualizada:** o relatório de cores descartadas no `pipeline.lua` ainda diz "mapeadas para o índice 256", mas o `pixel_indexer` já usa a cor mais próxima.

## Roadmap

A branch `lupi` terá suporte futuro para:

- **`.bcol e lfx`**: Formato de efeitos sonoros.

Esses formatos fazem parte da evolução do firmware Lupi 0.7.5+ e serão implementados conforme a especificação oficial.

## Observações

- O processamento é feito em uma cópia dentro do diretório de release; não edite o mapa-fonte para contornar o filtro de camadas.
- O filtro de camadas não substitui as validações de compatibilidade restantes do codec.
- A normalização de nomes também não altera o projeto de origem. Para eliminar o alerta de forma definitiva, renomeie o PNG e as referências no `/src`.
