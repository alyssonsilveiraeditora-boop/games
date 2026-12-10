# Arquitetura

Godot 4.7.2, GDScript com tipagem estática, renderizador `gl_compatibility`
(OpenGL 3.3 / GLES3), escolhido para rodar em PCs de entrada.

## Pastas

| Pasta | Conteúdo |
|---|---|
| `src/autoload/` | Serviços globais (singletons do Godot) |
| `src/scenes/` | Cenas de tela: boot, menu, novo jogo, criação de personagem, jogo, morte, créditos |
| `src/systems/` | Regras do jogo, sem desenho: saúde, sobrevivência, combate, loot, crafting… |
| `src/world/` | Dados do mapa, geração da cidade, renderização, física de grade, navegação, luz |
| `src/entities/` | Jogador, zumbis e os nós que os desenham |
| `src/ui/` | HUD, janelas do jogo, menu de pausa, painéis de menu e tema visual |
| `src/shaders/` | Escuridão e visão, clima, paleta dos personagens, vegetação, névoa do menu |
| `assets/data/` | Todo o conteúdo e o balanceamento em JSON (veja [data-schema.md](data-schema.md)) |
| `assets/i18n/` | Tabelas de texto PT-BR e EN |
| `assets/sprites/`, `assets/audio/` | Arte e som gerados pelos scripts em `tools/asset-pipeline/` |
| `tests/` | Testes unitários, de integração e ferramentas de captura de tela |
| `tools/build/` | Script de export Windows |

## Autoloads (`project.godot`)

| Nome | Papel |
|---|---|
| `Events` | Barramento de sinais entre sistemas e interface (`memory_found`, …) |
| `Data` | Lê todos os JSON uma vez. Fornece consultas (`Data.item`, `Data.bal("caminho.chave", padrão)`) e tradução (`Data.t(chave)`) |
| `Settings` | Vídeo, áudio, idioma, escala da interface e teclas. Salva em `user://settings.cfg` |
| `Platform` | Conquistas, estatísticas e nuvem atrás de uma API única. Backend LOCAL. Veja [steam-integration.md](steam-integration.md) |
| `Audio` | Efeitos, ambiente em camadas e música, por nome lógico (`Audio.play("door_open")`) |
| `SaveManager` | Slots de save com escrita atômica e backup. Também guarda os recordes |
| `Router` | Troca de cenas e os dados passados de uma cena para a seguinte |
| `Pad` | Controle: sabe se o jogador está no controle ou no teclado, lê o analógico direito e, com um menu aberto, move o cursor do mouse e transforma A, X e B em clique, clique direito e Esc. A cena diz se está num menu com `pad_ui_mode()` |
| `Access` | Acessibilidade: filtro de tela inteira para daltônicos (`canvas_fx_colorblind.gdshader`), na camada 127, acima de tudo |

## Fluxo de cenas

```text
boot → main_menu → new_game (modo e opções) → character_creation → game → death_screen
                 ↘ carregar save ──────────────────────────────────↗
```

## A cena de jogo (`src/scenes/game.gd`)

`game.gd` cria e liga os sistemas e roda o laço principal. Cada sistema
recebe a referência ao jogo (`setup(game)`) em vez de usar um singleton, para
poder ser testado isoladamente.

| Variável | Classe | Responsabilidade |
|---|---|---|
| `world` | `WorldData` | Estado persistente do mapa: chão, bordas, objetos, prédios, itens no chão, fogo, exploração |
| `renderer` | `WorldRenderer` | Desenha o mapa em pedaços de 16×16 em volta do jogador. Paredes e telhados à frente ficam transparentes |
| `physics` / `nav` | `GridPhysics` / `NavGrid` | Colisão em grade e caminhos A* para os zumbis |
| `clock` / `weather` | `GameClock` / `Weather` | Calendário, estações, dia e noite; chuva, tempestade, neblina e temperatura |
| `survivor` / `player` | `Survivor` / `Player` | Estado do personagem (necessidades, saúde, habilidades, inventário) e controle |
| `zombies` | `ZombieManager` | Simulação e percepção dos zumbis, hordas e migração |
| `loot` | `LootSystem` | Gera o loot dos contêineres na primeira vez que são abertos, por semente, com escassez crescente |
| `interactions` | `Interactions` | Menus de contexto e ações com tempo: comer, ler, tratar ferimentos, abrir portas, pescar… |
| `director` | `EventDirector` | Eventos aleatórios: alarmes, tiros, gritos, helicóptero, incêndios, hordas |
| `vehicles` | `VehicleSystem` | Direção, combustível, bateria, pneus, chaves e ligação direta |
| `fires` | `FireSystem` | Fogo por tile: queima, se espalha, é apagado e vira cinza |
| `npcs` | `NpcSystem` | Sobreviventes das zonas seguras: onde ficam, estoque, troca e missões |
| `hud` / `windows` | `HUD` / `GameWindows` | HUD e janelas: inventário, saúde, habilidades, crafting, construção, mapa, diário, catálogo |

Sistemas sem estado próprio são classes estáticas: `Crafting`, `BuildSystem`,
`Gathering`, `Farming`, `Fishing`, `Combat`, `Items`, `Catalog`.

- **`Gathering`** (`src/systems/gathering.gd`): corte de árvores, tocos,
  pedras, pedregulhos e galhos. As funções que mudam o mundo
  (`harvest_tree`, `clear_stump`, `mine`, `pick_branches`) são puras e
  recebem o `WorldData` e o RNG, então os testes não precisam da cena. As
  ações com tempo, barulho, desgaste e experiência ficam em `chop`,
  `mine_action` e afins. Os números vêm de `balance.json` → `gather`.
  Arbustos também são revistados atrás de comida (`forage`), com a tabela
  `forage_forest` em mata e praça e `forage_field` no resto.
- **`Catalog`** (`src/systems/catalog.gd`): busca de itens, `sources(id)`
  (receitas, colheita, métodos e lugares com a chance de cada um) e
  `uses(id)` (receitas e construções em que o item entra, sementes, armas e
  munição). Tudo sai dos dados mais `assets/data/catalog.json`. A janela
  fica em `GameWindows` (`_build_catalog`), e o objetivo fixado
  (`Survivor.pinned`) aparece no HUD.
- **Sobreviventes** (`NpcSystem`, `src/systems/npc_system.gd`): a lista
  (`roster(seed)`) é feita uma vez, com um sobrevivente por papel em cada
  zona segura, e vai no save. Cada um ganha um lugar livre quando o setor
  dele é carregado (perto do prédio ou do objeto do papel, num tile sem
  parede nem objeto na frente) e é desenhado por `NpcNode` até 18 tiles do
  jogador. A conta das trocas é estática em `Trade` e a das missões em
  `NpcMissions`, ambas testadas sem a cena. A janela é `NpcPanel`
  (`src/ui/npc_panel.gd`), dentro de `GameWindows`; ela só guarda o que o
  jogador escolheu e pede tudo ao `NpcSystem`. Os números ficam em
  `assets/data/npcs.json`.
- **Base própria** (`BuildSystem`): `place_roof` põe o telhado no tile e o liga
  a um prédio do tipo `player_base` (`BuildSystem.BASE_TYPE`), criado com
  `WorldData.add_building`. Telhados vizinhos entram no mesmo prédio, e um
  telhado que liga duas bases as funde. Como o tile passa a ter prédio e
  telhado, o resto do jogo já o trata como interior: chuva, temperatura,
  telhado escondido e mensagem de entrada. `ZombieManager` e `EventDirector`
  ignoram esse tipo de prédio. `roof_supported` exige uma parede a até
  `build.roof_span` tiles, seguindo telhados seus. Paredes construídas usam
  materiais com o sufixo `_built` (`log_built`, `plank_built`…), que o
  renderizador desenha com a arte do material sem o sufixo; portas e janelas
  construídas guardam `built` e `bid`. É isso que permite desmontar só o que o
  jogador fez (`is_built_edge`, `dismantle_edge`, `dismantle_roof`).

## Mapa

- Cada tile tem 1×1 m. O mundo tem 16 384×16 384 tiles (`WorldData.SIZE`),
  dividido em 256×256 **setores** de 64×64 tiles.
- **Setores carregados** ficam em `WorldData.sectors` (arrays por tile:
  piso, paredes, telhado, prédio, zona, sólido). Um tile fora deles conta
  como sólido. Os outros setores gerados ficam em `WorldData.cold`, cada um
  como um registro comprimido com zstd (cerca de 8 KB).
- **Cidade inicial:** os 3×3 setores do centro vêm de `WorldGen` (traçado
  fixo, interiores conforme a semente) e são carimbados no mundo por
  `WorldData.stamp`, que dá ids globais a móveis, prédios e carros.
- **Resto do mundo:** `SectorGen.generate_sector(setor, semente)` é uma
  função pura, então roda numa thread do `WorkerThreadPool`. O bairro vem de
  ruído (centro, urbano, subúrbio, industrial, hospital, rural, fazenda, mata,
  lago) e as ruas ficam nas divisas, decididas por `road_between`, que dá o
  mesmo resultado dos dois lados. Os 3 anéis de setores da borda são litoral.
- **Distritos especiais** (também funções puras de setor e semente):
  - `military`: `SectorGen.is_military`. Um setor fixo perto da cidade
    (`MILITARY_NEAR_TOWN`) e, nos setores de uma grade a cada 8
    (`MILITARY_GRID`), uma chance de 30% fora das cidades. Gerado por
    `MilitaryBaseGen`. `military_sites(semente)` lista todos para o mapa sem
    gerar nada.
  - `safezone`: dois blocos fixos de 2×2 setores (`SAFE_ZONE_BLOCKS`), um em
    cada ponta, na rodovia da divisa y = 128. Cada setor gera o seu quarto do
    bloco em `SafeZoneGen` (pela posição dentro do bloco), então o bloco se
    monta certo mesmo com setores gerados em momentos diferentes. Há rua em
    volta do bloco e nenhuma por dentro. `ZombieManager` não cria zumbis
    nesses setores, nem na população inicial nem na reposição.
- **Chão por bairro** (`GroundStyle`): cada distrito tem uma paleta de pisos
  para calçada, praça, quintal, acostamento e gramado. A escolha é feita por
  setor e por lote, com o RNG do setor, então bairros vizinhos variam e o
  setor continua determinístico.
- **Preenchimento** (`LotFiller`): depois de cada prédio de lote, as sobras do
  lote recebem um prédio extra (quando cabe) ou um "pátio": estacionamento,
  praça, obra, feira, acampamento, barreira militar, ruínas ou ferro-velho,
  às vezes com um esconderijo de armas. No campo e na mata, `wild_sites`
  espalha acampamentos, carros batidos, cargas lançadas, torres de caça e
  pedreiras abandonadas (com pedregulhos para minerar).
  Usa o mesmo RNG do setor, então o setor continua determinístico.
- **Streaming** (`SectorStreamer`): mantém 3×3 setores carregados em volta do
  jogador, gera os do anel seguinte em segundo plano e descarrega os que
  ficaram longe por 10 s (no máximo 20 carregados). Cada quadro faz no máximo
  uma etapa pesada: preparar um setor, inserir um setor, descarregar um setor
  ou comprimir um registro. A navegação (`NavGrid`) liga e remove os tiles de
  um setor aos poucos, com cerca de 4 ms por quadro
  (`world.nav_budget_usec`).
- Ao descarregar, os zumbis do setor vão junto no registro. Ao carregar de
  novo, plantações avançam pelo tempo que passou (`Farming.catch_up`).
- Paredes, portas e janelas ficam nas **bordas** dos tiles, não nos tiles.
  Por isso uma casa pode ter paredes finas e cômodos de 2 tiles.
- **Andares e porões** (`Levels`, `PocketGen`, `Stairs`, dados em
  `levels.json`):
  - Ao gerar um prédio, `BuildingGen._add_levels` sorteia quantos andares
    ele tem e se tem porão, com um RNG próprio (o resto do setor não muda).
    Escolhe o lugar da escada (2×3 tiles, longe de móveis e paredes) e abre
    esse espaço.
  - Cada andar e cada porão é um setor separado, um "bolso", ao sul do
    mapa (linhas de setor 260 em diante). `WorldData.pocket_for(prédio,
    andar)` reserva um bolso na primeira subida, e a lista vai no save.
  - O `SectorStreamer` gera o bolso com `PocketGen` (o prédio do mesmo
    tamanho, no meio de um setor de "vazio") e depois o trata como qualquer
    setor: descarrega, guarda frio e salva.
  - A escada é um móvel (`stairs_up` / `stairs_down`). `Stairs.travel` leva
    o jogador ao patamar do outro andar. A escada de cada andar fica no
    mesmo lugar, então a planta bate.
  - O mapa mostra a posição do prédio quando você está num andar
    (`game.map_pos()`), e os bolsos não entram no mapa explorado.
  - Vistos da rua, prédios com andares têm as paredes de fora repetidas
    por andar (até `visual_max_storeys`) e o telhado mais alto. Essas
    paredes somem com o telhado quando você entra.
- O loot não existe até o contêiner ser aberto (`LootSystem.ensure`). Ele é
  sorteado pelo id do móvel, então prédios de mesma planta têm loot
  diferente, e o save fica pequeno.

## Dados e balanceamento

- O conteúdo fica em JSON: itens, receitas, loot, profissões, traços, modos,
  construções, conquistas e memórias.
- Os números de jogo ficam em `assets/data/balance.json` e são lidos com
  `Data.bal("secao.chave", padrao)`. O valor padrão no código é igual ao do
  JSON, então o jogo continua rodando se faltar uma chave.

## Textos e idiomas

- Toda string exibida passa por `Data.t("chave")`.
- As tabelas `assets/i18n/*.json` são lidas em ordem alfabética. Uma chave
  repetida vale como estiver no último arquivo lido.
- Formato: `"chave": {"en": "...", "pt_BR": "..."}`. Parâmetros usam `{0}`,
  `{1}`.
- O idioma padrão segue o idioma do sistema operacional e pode ser trocado nas
  configurações.

## Saves

- Cada save fica em `user://saves/<slot>/`:
  - `meta.json` é pequeno e aparece no menu.
  - `world.sav` é um Variant comprimido com zstd. Leva os dados globais, os
    setores frios e uma cópia dos setores carregados (formato de mundo
    versão 2; saves da 0.1.0 são recusados).
- A escrita vai primeiro para um arquivo temporário. A versão anterior fica
  como `world.bak`.
- Com morte permanente, o slot é apagado e a partida vai para
  `user://records.json`.
- No Windows, `user://` é `%APPDATA%\DeadCity\`.

## Testes

Veja [build.md](build.md). O projeto usa um executor próprio
(`tests/run_tests.gd`) no lugar do gdUnit4, que não está instalado.

Para conferir se um save de uma versão anterior abre:
`godot --headless --path . -s res://tests/tools/compat_load.gd -- --slot=<slot>`.
Ele carrega o slot, anda até setores novos, sobe a escada de um prédio novo
e salva de novo como `<slot>_new`.
