# Aba Mundo (F10): ports do VISE 0.4.0 para debug e A/B (amd-1.3.0-dev)

A aba Mundo (`LARP_WORLD_MENU=1`, desligada por padrão) nasceu do VISE 0.3.0. Esta rodada traz do VISE 0.4.0
o que ajuda a medir e a depurar: uma **cena de teste repetível** (mesmo lugar, hora e clima em cada passada),
**população** controlável (separa carga de CPU de carga de GPU), detalhes do clima e um **restaurar tudo**.
**Cache: NONE** (nada em `larp-shader/`, `shaders/` ou `shader_cache.rs`). Só build 1.0.2.1.

## Mudanças

Linhas novas na aba (todas são ações desta sessão; nada vai para o arquivo de configurações):

| Linha | O que faz | Natives (handlers lidos no disassembly em 2026-12-11) |
|-------|-----------|--------------------------------------------------------|
| Onde estou | A linha de status da aba mostra `at x y z, heading h, hh:mm:ss` enquanto a aba está aberta; escolher grava `world: at ...` no log | `GET_ENTITY_COORDS`, `GET_ENTITY_HEADING`, `GET_CLOCK_*`, `_IS_CLOCK_PAUSED` |
| Teleporte → marcador do mapa | Leva o jogador (e o veículo em uso), congelado, até o chão carregar; sonda o chão de 1500 m para baixo; desiste em ~5 s | `IS_WAYPOINT_ACTIVE`, `_GET_WAYPOINT_COORDS`, `REQUEST_COLLISION_AT_COORD`, `GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD`, `SET_ENTITY_COORDS_NO_OFFSET`, `FREEZE_ENTITY_POSITION`, `SET_VEHICLE_ON_GROUND_PROPERLY` |
| Salvar cena de teste 1–4 | Grava posição, direção, hora e o estado do clima (tipo anterior, próximo e mistura) em `world_scenes.ini`, ao lado do `settings.ini` | `GET_CURR_WEATHER_STATE` |
| Carregar cena de teste 1–4 | Volta para a cena com a hora e o clima dela, **relógio parado e clima congelado**; espera a colisão carregar | `SET_CURR_WEATHER_STATE`, `HAS_COLLISION_LOADED_AROUND_POSITION`, `SET_ENTITY_HEADING` |
| Trânsito e pessoas 0x / 0.5x / 2x / 3x | Mantido a cada tick; acima de 1x sobe o teto de veículos e guarda o valor antigo para devolver | `SET_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME`, `SET_PED_DENSITY_…`, `SET_SCENARIO_PED_DENSITY_…`, `_SET_VEHICLE_DENSITY_MULTIPLIER_CAP` |
| Vento / Poças / Ondas do mar | Mantêm o valor; padrão devolve o do jogo | `SET_WIND_SPEED`, `_SET_PUDDLE_LEVEL_OVERRIDE`, `_OVERRIDE_OCEAN_BEAUFORT_SCALE` |
| Efeitos | Relâmpago, secar tudo, limpar o modificador de pós-efeito (timecycle) | `FORCE_LIGHTNING_FLASH`, `_REMOVE_WETNESS`, `CLEAR_TIMECYCLE_MODIFIER` |
| Restaurar tudo | Desfaz só o que a aba ligou (clima, relógio, velocidade, população, vento, poças, ondas e os switches do jogador e do veículo) e põe as linhas da aba no padrão | — |

Ficaram de fora: `CLEAR_AREA` (as flags são um campo de bits ainda não lido), esconder minimapa (não está claro
o que `true` faz em `_SET_SHOW_MINIMAP_OVERRIDE`), a flag de saída do jogo (`game_watchdog` do perfil 0.4.0) e
o spawn por `vehicle_create`. Freecam, guarda-costas, cenários, POIs e UI kit não são debug.

Cada handler novo tem o hash conferido em tempo de execução (`native_at`), como os antigos: se a build não bater,
a linha não faz nada e o log diz qual native faltou.

## Teste A/B

Ligar com `LARP_WORLD_MENU=1` (no `redlarp.ps1`, responder `y` para a aba Mundo).

1. **Cena repetível.** Escolher um lugar pesado (centro, trânsito). `Salvar cena de teste → 1`. Andar para longe.
   `Carregar cena de teste → 1`. Conferir no `play.log` as linhas `world: saved scene1 = ...`,
   `world: loading scene1 = ...` e `world: teleport done at ... (the scene's height; N ticks)`.
2. **A/B de build ou flag.** Em cada build: carregar a cena 1, esperar 10 s parado, capturar 60 s com PresentMon.
   Repetir 3 vezes. Comparar com 3 capturas feitas do jeito antigo (andando até o lugar).
3. **CPU x GPU.** Na mesma cena: `Trânsito e pessoas → 0x`, capturar; `→ 3x`, capturar; `Restaurar tudo`.
4. **Teleporte.** Marcar um ponto longe no mapa, `Teleporte → marcador do mapa`. O jogador deve cair em pé no
   chão (log: `on the ground`). Testar a pé e dentro de um carro.
5. **Restaurar tudo.** Ligar clima congelado, relógio parado, 0.5x de velocidade, 0x de população, vento 30 m/s.
   `Restaurar tudo` → tudo volta e as linhas da aba voltam ao padrão (log: `world: restored: ...`).

## Resultado esperado

- Passo 2: a diferença entre as 3 capturas da mesma build cai (mesma hora, clima e ponto de vista); a diferença
  entre builds fica mais fácil de ver. Sem custo de frame quando nada está ligado (um load atômico por tick).
- Passo 3: com 0x o tempo de CPU por frame cai e o de GPU fica parecido; com 3x a CPU sobe. Se 0x não esvaziar
  as ruas, a chamada por tick está chegando depois de o jogo ler o multiplicador: anotar e reportar.
- Passo 4: chegar em até ~5 s. `no ground found` no log quer dizer que a colisão não carregou a tempo (o jogador
  fica na altura do marcador ou 50 m acima).
- Regressão possível: nenhum efeito com a aba desligada (`LARP_WORLD_MENU` fora). Com a aba ligada e nada
  escolhido, nada muda no frame.

**A confirmar no jogo:** se 0x/3x mudam mesmo a população (ordem da chamada no tick), a sonda de chão do
teleporte, o `bool` de `SET_CURR_WEATHER_STATE` (o VISE o chama de "congelar") e os pendentes antigos (cinto,
procurado 1–5).
