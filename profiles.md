# Perfis para Adreno 630 (S9+)

Tudo aqui foi conferido contra o binário (`bash tools/inspect-driver.sh vulkan.adreno.so`).
O flag `TU_DEBUG=noconform` que constava na versão anterior **não existe** neste driver
(era ignorado); foi removido.

## Qual zip usar
| Zip | O que faz | Quando |
|---|---|---|
| `...-base.zip` | Mesa + otimizações de compilação | padrão, menos calor |
| `...-perf.zip` | base + pede ao kernel (KGSL) a GPU no clock máximo, sem root | jogos limitados pela GPU, ou stutter de clock |

Sem root, a `perf` é o jeito de manter o clock da GPU alto. Com root, o `tune-s9.sh` faz isso
(e também fixa o cluster grande da CPU). Não precisa usar os dois juntos.
A `perf` pode ser desligada sem recompilar com `TU_S9_PWR=0`, se o emulador permitir variáveis.

## Variáveis (só se o emulador deixar definir ambiente: Winlator, GameHub, Termux)
| Variável | Efeito |
|---|---|
| `TU_AUTOTUNE_ALGO=prefer_gmem` ou `prefer_sysmem` | escolhe renderizar em tiles ou direto |
| `TU_AUTOTUNE_FLAGS=big_gmem` | usado junto com `prefer_gmem` |
| `MESA_SHADER_CACHE_MAX_SIZE=2G` | cache de shader maior (menos recompilação) |
| `TU_DEBUG=gmem` / `sysmem` / `forcebin` | força o modo de renderização, pra comparar |
| `TU_DEBUG=noubwc`, `nolrz` | só pra consertar gráfico quebrado; custam desempenho |
| `TU_DEBUG=flushall`, `syncdraw` | só diagnóstico; derrubam o FPS |

## Xbox 360 (X360 Mobile, aX360e, XenDroid e similares)
Cena: Dante's Inferno com FPS baixo no S9+.

1. Instale primeiro o zip `-perf` e teste com e sem `TU_S9_PWR=0` (se tiver variáveis) ou compare com o `-base`.
2. No emulador: resolução interna 1x (nativa), compilação assíncrona de shader/pipeline ligada,
   cache de shader ligado. Deixe o jogo rodar 2 a 3 minutos na mesma cena antes de medir:
   as primeiras passadas compilam shaders e parecem mais lentas do que são.
3. Celular frio, sem carregar, economia de bateria desligada. O S9+ derrete clock rápido.
4. Compare sempre a mesma cena: FPS médio e a pior queda.

### Expectativa honesta
Os desenvolvedores dos emuladores de Xbox 360 pra Android indicam como mínimo uma GPU
Adreno 600+ com 6 GB de RAM, e recomendam algo como Snapdragon 8 Gen 1 / 8 Gen 2 para
rodar bem. O Snapdragon 845 está bem abaixo disso, e emular Xbox 360 pesa muito também
na CPU. Um driver melhor ajuda quando a GPU é o gargalo (clock estável, menos stutter);
não transforma o 845 num 8 Gen 2. Se o FPS não mexer com a `perf`, o gargalo é a CPU.

## Outros emuladores
- Winlator: instale o zip em Configurações > Drivers. `MESA_SHADER_CACHE_MAX_SIZE=2G`.
  DXVK async + `DXVK_ASYNC=1` `DXVK_STATE_CACHE=1`. Resolução 720p ou menos.
- Switch (Eden / forks): driver em Configurações > GPU. Accuracy Normal, resolução 1x ou 0.75x,
  shader cache e async shaders ligados.
- PS2 (NetherSX2): Vulkan, upscale 1x a 2x.
- Dolphin: Ubershaders em "Hybrid" para evitar stutter de compilação.
