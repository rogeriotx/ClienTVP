# game_tasks — Ancestral Tasks

Módulo do cliente para o sistema de tasks do servidor pbOT (opcode estendido **92**).

- Cliente: `modules/game_tasks/tasks.lua`, `tasks.otui`, `tasks_tracker.otui`
- Servidor: `X:/data/scripts/customs/tasks/tasks.lua`
- Botões: `modules/game_sidemenu` (`getTasksButton`, `getTasksTrackerButton`), com fallback no topmenu

## Fluxo de dados

1. `onGameStart` → `create()` monta a janela e o tracker e envia `{action = "refresh"}`.
2. O servidor responde em `ExtendedEvent` com `sendTasksData()` + `sendTaskUpdate()` de cada slot ativo.
3. Ao recarregar o módulo com o jogo aberto, o `init()` chama `create()`, que pede os dados de novo.

O servidor **não envia nada no `onLogin`**. A reconexão (relogar com o personagem ainda
online) passa por `ProtocolGame::connect()` (`X:/src/protocolgame.cpp`), que não roda o
`onLogin`. Por isso quem pede é sempre o cliente. Mandar no login também duplicava a lista.

## Mensagens (JSON)

| Direção | action | data |
|---|---|---|
| S→C | `config` | `{kills = {Min, Max}, bonus, range, points, exp, gold}` |
| S→C | `tasks` | lista `{name, lvl, mobs, outfits, rewards}` (índice = taskId) |
| S→C | `active` | lista `{taskId, slot, kills, required}` (completa: substitui o tracker) |
| S→C | `update` | `{taskId, status, kills?, required?}`: 1 em progresso, 2 abandonada/coletada, 3 concluída |
| S→C | `points` | número |
| S→C | `ranking` | `{rank}` |
| S→C | `open` / `close` | abre/fecha a janela |
| C→S | `refresh` | — |
| C→S | `start` | `{taskId, kills}` |
| C→S | `cancel` | taskId |
| C→S | `collect` | `{taskId}` |

JSON acima de 8191 bytes chega em pedaços com prefixo `S` (início), `P` (meio) e `E` (fim).

Ao concluir, o servidor zera os storages de kills: em `active`, `required = 0` significa
"concluída, aguardando coleta".

## Regras do cliente

- `tasks` e `active` sempre **reconstroem do zero** (nunca só adicionam widgets).
- O estado de conclusão (`isCompleted`) vem apenas de `active`/`update`.
- A busca usa o id do widget (taskId) e procura no nome da task e nos nomes dos monstros.

## Correções de 2026-12-02

Cliente (commit `fa663b6`):
- Lista e tracker repetidos (login + refresh).
- Pedido de dados no `onGameStart` no lugar do refresh por `onPositionChange`.
- `update` status 3 sem widget no tracker dava erro (`setBarPercent(nil)`).
- Barra `0/0` (NaN) em task concluída.
- `rank` nil com 0 pontos de ranking.
- Botões do sidemenu fora de sincronia (Close/Esc, estado inicial do tracker).
- Erros quando os dados ainda não tinham chegado (Start, abrir janela, bônus).

Servidor (`tasks.lua`, backup `tasks.lua.bak-antes-fixclient`):
- `onLogin` não envia mais os dados.
- `taskProcessKill` ignora kills de task já concluída (o aviso de conclusão não se repete a cada kill).
- Faixa "Rookie" começa em 0 pontos.
- `startNewTask` usa o mínimo quando `kills` não vem no pedido.

O cliente antigo (old_pbOT_Client) não envia `refresh` e deixa de receber as tasks.
