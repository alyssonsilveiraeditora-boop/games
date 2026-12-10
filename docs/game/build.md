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
