# Modo HD (sprites 64x64) no TVP Ravenor Client — pbOT 8.00

Resumo da conversa sobre como o modo HD funciona no client, o que foi alterado
e como gerar as sprites HD.

## 1. Como o modo HD funciona

- O client carrega o `Tibia.spr` normal (32x32) **e**, se existirem, os arquivos
  `Tibia*.cwm` da mesma pasta (`data/things/800/`, caminho fixo em
  `src/client/spritemanager.h`, `PATH_SPRITES`).
- O `.cwm` é um pacote de PNGs, um por sprite, com o mesmo ID do `.spr`.
- Com o HD ligado, `spriteSize()` passa a 64 e `getOffsetFactor()` a 2
  (64/32). Todo o desenho (mapa, criaturas, deslocamentos, luz, barras de
  vida) usa esses valores em vez de 32 fixo.
- O servidor não muda nada: ele não sabe se o client está em HD.

### Formato do `.cwm`

```
v1: u8 1 | u16 size | u32 N | N x (u32 offset, u32 tamanho, u16 len + "id.png") | PNGs
v2: u8 2 | u16 size | u32 assinatura_do_spr | u32 qtd_sprites_do_spr | (resto igual ao v1)
```

O v2 permite ao client conferir se o `.cwm` foi gerado para o mesmo `Tibia.spr`.

### Onde ativa

- No jogo: **Opções › Gráficos › "Enable HD Graphics"** (`hdmodeBox` em
  `modules/client_options/graphics.otui`). A troca vale na hora.
- O padrão é ligado (`hdmodeBox = true` em `options.lua`). Para começar
  desligado, troque para `false`.
- Sem `.cwm` na pasta, a opção não tem efeito.
- Por Lua: `g_sprites.setHDMode(true/false)`, `g_sprites.isHdMod()`,
  `g_sprites.isHDAvailable()`, `g_sprites.getHDError()`,
  `g_sprites.getHDMissingCount()`.

### Memória

O client guarda o `.cwm` **inteiro na RAM** do jogador (`m_cachedData`), mesmo
com o HD desligado. Com ~225 mil sprites isso dá algumas centenas de MB por
jogador. Isso é no PC do jogador, não no servidor.

Ainda não foi feito (opcional): ler os PNGs do disco sob demanda, como o
`.spr` já faz. Isso reduziria a RAM para poucos MB.

## 2. Tratamento das imagens

Baseado no tópico da OTLand
"how-to-use-upscaled-sprites-64x64-or-bigger-in-otcv8":

1. Exportar as sprites do `.spr`. O magenta (255,0,255) vira transparente.
2. Montar os objetos grandes (2x2, 3x3...) inteiros antes de ampliar, usando o
   `.dat`, senão aparecem emendas entre os pedaços.
3. Colocar margem ao redor antes de ampliar e cortar depois.
4. Ampliar 2x. O **xBRZ** é o recomendado para pixel art.
5. Máscaras de outfit (camada amarelo/vermelho/verde/azul) ficam só com as 4
   cores puras e alinhadas com a base.
6. Limpar o alpha das bordas e espalhar a cor para os pixels transparentes.
   Sem isso aparecem contornos escuros com filtro linear.
7. Recortar de volta em pedaços de 64x64 com o ID original e empacotar no
   `.cwm`.

## 3. Pipeline — `Tool/hd_pipeline.py`

Requer Python 3 com `numpy` e `Pillow`. Para o modo xBRZ, compile a DLL uma vez:

```
Tool\xbrz_dll\build.bat
```

Isso gera `Tool/xbrz_dll/xbrz.dll` a partir do código em `Tool/xBRZ_1.9`
(precisa do Visual Studio 2022). O xBRZ é GPL-3, mas só roda na ferramenta e
não entra no client.

### Gerar tudo

```
python Tool/hd_pipeline.py upscale --things data/things/800 --out hd/png64 --mode xbrz
python Tool/hd_pipeline.py pack --png hd/png64 --out data/things/800 --things data/things/800 --force
python Tool/hd_pipeline.py verify --things data/things/800
```

- `upscale`: lê o `.spr` e o `.dat`, monta os objetos, amplia e salva um PNG
  por sprite.
  - Modos: `xbrz` (recomendado), `scale2x`, `nearest` (só para teste),
    `external` (Real-ESRGAN etc., ex.:
    `--external "realesrgan-ncnn-vulkan.exe -i {input} -o {output} -s {scale} -f png"`).
  - `--only item:100-500` gera só uma faixa; `--resume` pula os PNGs que já
    existem.
- `pack`: gera os `Tibia*.cwm` (v2, com assinatura quando recebe `--things`).
- `verify`: lista sprites faltando, tamanhos errados, duplicadas, arquivos v1
  e assinatura diferente do `.spr`.
- `unpack` / `export`: desmontar um `.cwm` / exportar sprites.

Ao mudar o `.spr` ou o `.dat`, rode `upscale --resume`, depois `pack --force`
e `verify`. Se uma sprite mudou mas manteve o ID, apague o PNG dela antes.
Para trocar o algoritmo, rode **sem** `--resume`.

Os `.cwm` ficam fora do git (`.gitignore`), assim como o `Tibia.spr`, por causa
do tamanho.

## 4. Alterações no client (C++)

Objetivo: chegar no resultado do `rudger/TFC-772-96x`, sem serrilhado nem
pontinhos pretos no mapa.

| Arquivo | Mudança |
|---|---|
| `src/client/spritemanager.cpp/.h` | `.cwm` v1 e v2; validação (tamanho, assinatura, sprites faltando) com fallback para 32px; erro em `.cwm` não fecha mais o client; `setHDMode` aguarda o carregamento; sprite HD inválida cai para a 32px ampliada |
| `src/client/luafunctions_client.cpp` | bindings `isHdMod`, `isHDAvailable`, `getHDError`, `getHDMissingCount` |
| `src/client/tile.cpp` | luz de itens translúcidos usa `getOffsetFactor()` |
| `src/framework/graphics/texture.*`, `framebuffer.h` | `generateMipmaps()` / `removeMipmaps()` |
| `src/framework/core/graphicalapplication.*` | framebuffer do mapa com mipmaps e filtro suave quando o HD está ligado (redução sem serrilhado) |
| `src/framework/graphics/drawqueue.cpp` | não usa atlas quando o desenho é escalado (evita vazamento entre sprites) |
| `src/framework/graphics/image.cpp` | `blit` preserva a cor dos pixels transparentes (sem bordas pretas) |

Com o HD ligado, o filtro suave do mapa é forçado, e a opção "antialiasing"
não tem efeito.

## 5. Problemas encontrados e correções

- **"Unable to load Tibia.spr and/or Tibia.cwm!"**: executável antigo abrindo
  `.cwm` v2. Use os executáveis novos (`otclient_gl.exe` / `otclient_dx.exe`
  recompilados).
- **Pontinhos pretos em grade no chão**: o scale2x com margem transparente
  arredondava os cantos dos pisos opacos. Corrigido com margem que repete a
  borda do próprio piso.
- **Serrilhado**: em parte era a redução do mapa (corrigido com mipmaps), e em
  parte o próprio scale2x. O xBRZ deixa diagonais e curvas mais suaves.
- **SyntaxError `unicodeescape`** no `hd_pipeline.py`: um `\x` no texto de
  ajuda. Corrigido com barras normais.
- Build: `small` é macro do Windows, e o luabinder não aceita métodos
  `const`.

## 6. Pendências

- Testar em jogo: mapa com zoom, inventário, outfits com cores, andar, luz à
  noite, ligar e desligar o HD com o jogo aberto.
- Testar o `otclient_dx.exe` (compilou sem erros, mas ainda não foi aberto).
- Opcional: ler o `.cwm` do disco sob demanda para reduzir a RAM.
- Opcional: sprites 96x96 (3x), como no TFC-772-96x.
