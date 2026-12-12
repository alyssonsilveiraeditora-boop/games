# Build e testes

Requisitos: Godot **4.7.2** (standard) no `PATH` como `godot`. Para exportar
também são necessários os **export templates 4.7.2**: no editor, *Editor →
Manage Export Templates → Download*.

## Testes

Rode da raiz do repositório.

### 1. Verificação de sintaxe

Carrega todos os scripts e falha se algum não compilar.

```bash
godot --headless --path . -s res://tests/tools/parse_check.gd
```

Se você criou um `class_name` novo, atualize antes o cache de classes:

```bash
godot --headless --path . --import
```

### 2. Testes unitários

Os testes ficam em `tests/unit/<sistema>/*_test.gd`. O executor próprio
(`tests/run_tests.gd`) descobre as suítes sozinho e sai com código 1 se algum
teste falhar ou uma suíte não compilar.

```bash
godot --headless --path . -s res://tests/run_tests.gd
```

Em 0.5.0: 27 suítes e 195 testes (em 0.4.0 eram 18 suítes e 124 testes). Cobrem inventário, itens e validade,
habilidades, ferimentos, necessidades, calendário, loot (incluindo loot
diferente em prédios repetidos), posição das memórias, save e descarga de
setores, geração de setores (ruas, bairros, litoral, carros), a navegação
montada aos poucos, o preenchimento dos terrenos (sem áreas vazias grandes
nas cidades), bases militares, zonas seguras, as armas novas (tiro
automático, onde achar, receitas), os pisos por bairro, a coleta na natureza
(árvores, tocos, pedras, pedregulhos, galhos, desgaste e lentidão das
ferramentas) e a base própria (apoio do telhado, união de bases, interior,
desmontar, portas e janelas no material da parede, save).

### 3. Teste de integração (smoke)

Sobe o jogo de verdade, sem janela. Depois roda 75 verificações: movimento,
relógio, inventário, saque de contêiner, comer, combate, fogo, pesca, viagem
por vários setores (geração, descarga e item que persiste), derrubar uma
árvore (e o relógio acelerado durante o trabalho), construir parede de toras e
telhado, ficar dentro da base, salvar e carregar. Ao final apaga o save que
criou.

```bash
godot --headless --path . -s res://tests/integration/smoke_run.gd
```

Dois testes de integração cobrem a 0.5.0: `bugfix_run.gd` (49 verificações,
uma por bug da caça a bugs de 2026-12-10) e `respawn_run.gd` (39
verificações da regra de morte e do renascimento). Os dois guardam e
devolvem os recordes e as configurações e apagam os saves que criam.

```bash
timeout 900 godot --headless --path . -s res://tests/integration/bugfix_run.gd
timeout 900 godot --headless --path . -s res://tests/integration/respawn_run.gd
```

Mais três cobrem as versões seguintes, com o mesmo cuidado com os arquivos
do usuário: `drive_run.gd` (0.5.2: colisões, alcance através de paredes,
carros e a direção nova), `move_run.gd` (0.5.3: aceleração, viradas,
animações e ritmo dos pés) e `look_run.gd` (0.6.0: arte em alta resolução,
filtro suave, folhas de personagem empacotadas, paredes da frente cortadas
dentro de casa e o círculo transparente em volta do personagem).

```bash
timeout 900 godot --headless --path . -s res://tests/integration/drive_run.gd
timeout 900 godot --headless --path . -s res://tests/integration/move_run.gd
timeout 900 godot --headless --path . -s res://tests/integration/look_run.gd
```

`wardrobe_run.gd` (0.7: criação de personagem e roupas) e
`window_layout_run.gd` (0.8: mover e redimensionar janelas com cliques e
arrastos de mouse reais, posição e tamanho lembrados) também guardam e
restauram os arquivos do usuário.

```bash
timeout 900 godot --headless --path . -s res://tests/integration/wardrobe_run.gd
timeout 900 godot --headless --path . -s res://tests/integration/window_layout_run.gd
```

`br_drive_run.gd` (0.9: veículos brasileiros) pilota uma moto e dirige um
popular, verifica o piloto derrubado ao bater num zumbi em velocidade, o
zumbi que agarra o piloto parado, o trio elétrico (desenhado em faixas,
alcançável nos seus 12 m, o som que atrai os zumbis e desliga sozinho,
lento para dirigir) e um jogo salvo e carregado com os veículos novos.
Também guarda e restaura os arquivos do usuário.

```bash
timeout 900 godot --headless --path . -s res://tests/integration/br_drive_run.gd
```

`br_items_run.gd` (0.9: itens brasileiros) usa cada item novo pelo menu:
botijão que explode com tiro e com fogo, rojão, apito, pandeiro, rede (dormir,
ponto de renascimento, salvar e carregar), filtro de barro, coco, estilingue
e a comida nova. O mesmo `br_drive_run.gd` também confere o orelhão que toca
e o som do trio depois de carregar o jogo.

```bash
timeout 900 godot --headless --path . -s res://tests/integration/br_items_run.gd
```

Para rodar vários testes ao mesmo tempo, dê a cada um a sua própria pasta de
dados, senão um mexe nos saves e nas configurações do outro:

```bash
XDG_DATA_HOME=/tmp/teste_smoke timeout 900 godot --headless --path . -s res://tests/integration/smoke_run.gd
```

Um `SCRIPT ERROR` no meio de um teste interrompe só a função onde aconteceu,
e o teste pode terminar dizendo que passou. Procure essa linha na saída.

### Regerar a arte

A arte é gerada por scripts em `tools/asset-pipeline/` e fica em alta
resolução (2 pontos por pixel, veja `docs/game/asset-contract.md`, seção 0).

```bash
python3 tools/asset-pipeline/gen_env.py
python3 tools/asset-pipeline/gen_characters.py
godot --headless --path . --import
```

`gen_characters.py` leva cerca de 5 minutos e `gen_env.py --only fx` gera só
os efeitos. A primeira importação depois de mudar as imagens grandes do
cenário leva cerca de 1 minuto (compressão BPTC). Para conferir as imagens:

```bash
cd tools/asset-pipeline && python3 -c "import env_checks as c; c.run_all(('floors','walls','roofs','props','vehicles','fx'))"
python3 tools/asset-pipeline/preview_characters.py /tmp/personagens.png --extra /tmp/personagens_extra.png
```

### Regerar o áudio

Os sons também são sintetizados (numpy, sem amostras). `gen_audio.py` gera os
sons originais; `gen_audio_br.py` gera as músicas, efeitos e o ambiente das
regiões brasileiras (v0.9) e acrescenta seus ids ao `assets/audio/audio.json`.

```bash
python3 tools/asset-pipeline/gen_audio_br.py                  # tudo (~3 min), audio.json e conferência
python3 tools/asset-pipeline/gen_audio_br.py --only br_samba rojao
python3 tools/asset-pipeline/gen_audio_br.py --verify --png production/qa/evidence
godot --headless --path . --import
```

`--verify` mede o que já existe: loudness integrada (LUFS), pico verdadeiro,
DC e, nos loops, o salto no ponto de emenda. As músicas são masterizadas na
loudness média das músicas existentes com pico verdadeiro abaixo de -6 dBTP.
Rodar `gen_audio.py` inteiro reescreve o `audio.json`, mas mantém os ids do
`gen_audio_br.py`.

### 4. Capturas de tela

Exigem renderização real. Em servidor sem monitor, use `xvfb-run`. As capturas
de evidência ficam em `production/qa/evidence/`.

```bash
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3 -s res://tests/tools/shot_game.gd -- --out=/caminho/absoluto --hour=11 --windows=inventory,loot,health
```

Outras opções do script: `--goto=hospital` (entra no prédio mais próximo
desse tipo), `--at=x,y` (vai até o tile), `--zoom=0..4` e `--explore=N`
(revela N setores em volta da cidade no mapa), `--give=item,item` (o
primeiro vai para a mão), `--gather=tree|rock|boulder|stump|bush` (faz o
trabalho no mais próximo e captura menu, trabalho e resultado) e
`--base=log|stone` (constrói uma cabana com as peças da base própria e
captura de fora, de dentro e a janela de construção). `--hour` conta horas
depois do início, às 7h: `--hour=5` dá meio-dia.

Fotos das regiões brasileiras (0.9): `br_region_shots.gd` visita o primeiro
bairro e a Praia da Aurora na semente fixa, põe o personagem num ponto que a
câmera vê e salva `v090_regiao_<região>_<wide|close>.png`.

```bash
xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --rendering-driver opengl3 -s res://tests/tools/br_region_shots.gd -- --only=favela
```

Sem `--only`, tira as fotos de todas: comercio, carnaval, feira, metro, favela
e orla. Há também `br_vehicle_shots.gd` (veículos), `br_items_shots.gd`
(itens em uso), `carnaval_lineup.gd` (fantasias), `shot_br_shops.gd` (objetos
das lojas e da praia) e `br_ascii.gd`, que imprime um setor em texto.

## Export para Windows

```bash
bash tools/build/export_windows.sh release
```

O script gera dois arquivos:

- `build/windows/DeadCity.exe`: executável único, com os dados embutidos.
  Tem cerca de 120 MB.
- `build/pck/DeadCity.pck`: o mesmo pacote de dados, separado, para teste.

Use `debug` no lugar de `release` para um build com console. A pasta `build/`
não vai para o git.

O preset fica em `export_presets.cfg` ("Windows Desktop", x86_64, ícone
`assets/sprites/ui/icon.ico`, versão 0.4.0.0). O campo de empresa está vazio:
preencha antes de publicar.

### Verificar o pacote sem Windows

O `.pck` roda com o Godot do Linux. Isso confirma que todos os dados e scripts
foram exportados:

```bash
godot --headless --main-pack build/pck/DeadCity.pck --quit-after 300
```

**Isto não substitui rodar o `.exe` no Windows.** Esse teste ainda não foi
feito. Veja [roadmap-limitations.md](roadmap-limitations.md).

## Trailer

O trailer é montado com cenas reais do jogo, gravadas pelo Movie Maker do
Godot. Cada cena é encenada por `tools/trailer/trailer_director.gd`. A
ordem, a duração e os textos dos cortes ficam em `tools/trailer/edit.json`.
A trilha é sintetizada por `tools/trailer/make_music.py`. Precisa de
`xvfb-run`, `ffmpeg` e Python com `numpy` e `Pillow`. As fontes Inter têm
caminho fixo em `edit.json`: em outra máquina, troque esses caminhos.

```bash
bash tools/trailer/record.sh /tmp/trailer-raw
```

```bash
python3 tools/trailer/build_trailer.py --raw /tmp/trailer-raw --out build/trailer/DeadCity-trailer.mp4
```

A gravação roda a cerca de um quarto da velocidade real e leva vários
minutos. A montagem leva menos de 2 minutos. Para regravar só algumas cenas,
passe os nomes delas depois da pasta (por exemplo, `... /tmp/trailer-raw guns siege`).

## Antes de publicar uma versão

1. Rode todos os conjuntos de testes (unidade, smoke, bugfix e respawn).
   Todos devem passar.
2. Mude a versão em `project.godot` (`config/version`), em `project.yaml`
   e em `export_presets.cfg` (`file_version` e `product_version`).
3. Atualize o [CHANGELOG.md](CHANGELOG.md).
4. Exporte e **rode o `.exe` em um Windows real**: menu, novo jogo, salvar,
   carregar, morte e a troca de resolução e de tela cheia.
