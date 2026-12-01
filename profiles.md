# Perfis de ajuste — Adreno 630 (verificados no seu vulkan.adreno.so, Mesa 27.0.0-devel)

Mude UMA variável por vez e compare o FPS no mesmo ponto do jogo.

## ⚠️ Correção importante
`TU_DEBUG=noconform` **não existe** neste build (a string não está no binário). O kit antigo
recomendava esse flag; ele não faz nada. Remova das suas configurações.

## Flags TU_DEBUG que existem de verdade
| Flag | Efeito | Quando testar |
|---|---|---|
| `sysmem` | Renderiza direto na RAM, sem tiles | Jogos pesados em 1080p/muitos passes pequenos (a GMEM do A630 é só 1 MB) |
| `gmem` | Força tiles | Resolução baixa, economiza banda |
| `forcebin` | Força binning | Se o driver escolhe sysmem e o FPS cai |
| `nolrz` / `nolrzfc` | Desliga LRZ | SÓ se houver geometria sumindo/artefato |
| `hiprio` | Submissão com prioridade alta | Teste; pode não mudar nada |
| `noubwc` | Desliga compressão UBWC | Só diagnóstico de cor quebrada (piora o desempenho) |
| `perf` | Avisos de desempenho no logcat | Diagnóstico |
| `flushall` / `syncdraw` | Debug, MUITO lento | Só p/ caçar travamentos |

## Autotuner (novo no Mesa 27 — escolhe GMEM x sysmem por render pass)
- `TU_AUTOTUNE_ALGO=prefer_sysmem` — tende a sysmem
- `TU_AUTOTUNE_ALGO=prefer_gmem` — tende a GMEM
- `TU_AUTOTUNE_FLAGS=big_gmem`

Ponto de partida para emulador pesado: **sem nada** (autotuner padrão) → depois
`TU_AUTOTUNE_ALGO=prefer_sysmem` → depois `TU_DEBUG=sysmem`. Fique com o que der o melhor FPS mínimo.

## Cache de shaders (reduz stutter)
```
MESA_SHADER_CACHE_DIR=/caminho/gravavel/no/emulador
MESA_SHADER_CACHE_MAX_SIZE=2G
```
(O diretório precisa ser gravável pelo app.)

## Por emulador
- **Winlator (DXVK/VKD3D):** `DXVK_ASYNC=1` (só em build com async), `DXVK_STATE_CACHE=1`; 720p ou menos nos jogos DX11 pesados.
- **Switch (Eden/Citron):** resolução 1x/0.75x, shader cache e async ligados, Accuracy Normal.
- **PS2 (NetherSX2):** Vulkan, upscale 1x–2x.
- **Vita3K / PPSSPP / Dolphin:** Vulkan + shader cache + compilação async (Dolphin: Ubershaders Hybrid).

## Limite real
O driver extrai o máximo do hardware, mas o Adreno 630 (2018) tem teto próprio de ALU/banda e o S9+
faz thermal throttling em sessões longas. Nenhum driver muda isso.
