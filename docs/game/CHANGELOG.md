# Changelog: DEAD CITY – ÚLTIMO SOBREVIVENTE

Versão no formato `MAIOR.MENOR.CORREÇÃO`. A versão do jogo fica em
`project.godot` (`config/version`) e em `export_presets.cfg`.

## [0.5.1] - 2026-12-10

Zumbis menos atentos: eles percebiam o jogador fácil demais.

### Alterado
- Visão dos zumbis: 10 tiles de dia (era 15) e 5 à noite (era 6).
- Um zumbi que olha para você leva cerca de 2 segundos para perceber você a
  meia distância (antes, cerca de 0,6 s). De lado, percebe bem mais devagar;
  de costas, não vê. Bem colado continua percebendo na hora.
- Quase percebendo, o zumbi para e se vira para olhar antes de perseguir: dá
  tempo de recuar ou se agachar.
- Passos andando fazem barulho num raio de 3 tiles (era 4).
- Quando um zumbi persegue você, os vizinhos vão junto com 35% de chance
  (era 60%).
- Todos os valores ficam em `assets/data/balance.json` (seção `zombie`).

## [0.5.0] - 2026-12-10

Catálogo de itens, controle de videogame e modo para daltônicos,
sobreviventes com troca e missões nas zonas seguras, andares e porões, a
opção de renascer depois de morrer e a correção de 44 bugs encontrados numa
caça a bugs pelo jogo inteiro.

### Adicionado

- **Catálogo de itens (tecla L):** lista os 301 itens do jogo desde o
  começo, com busca por nome (sem ligar para acentos ou maiúsculas) e filtro
  por categoria. A página de cada item mostra:
  - **Como conseguir:**
    - as receitas que fazem o item, com os ingredientes e as ferramentas
      verdes quando você tem e vermelhos quando falta;
    - a colheita, quando o item vem de uma planta;
    - a coleta na natureza, a pesca e as armadilhas;
    - os lugares onde ele aparece (casas, farmácias, bases militares e
      outros 32 tipos), do mais provável ao menos provável, marcados como
      comum, ocasional ou raro.
  - **Para que serve:** as receitas e as construções em que ele entra como
    ingrediente ou ferramenta, o que uma semente planta, a munição de cada
    arma e as armas de cada munição.

  Clicar num ingrediente ou num uso abre a página dele, e o botão "Voltar"
  refaz o caminho. "Fabricar" e "Construir" abrem a receita na janela certa.
  No inventário, o botão direito num item tem a ação "Ver no catálogo".
- **Objetivo fixado:** "Fixar na tela", numa receita do catálogo, mostra
  abaixo do relógio o que ainda falta juntar para fazê-la. Clique no painel
  para abrir o catálogo; o botão direito solta o objetivo. O objetivo fica
  salvo no jogo.
- **Controle de Xbox e PlayStation:** funciona ao conectar, sem configurar
  nada.
  - O analógico esquerdo anda e o direito aponta a mira. LT mira, RT ataca,
    A interage, B empurra, X recarrega e Y abre o inventário.
  - O direcional liga a lanterna, abre o mapa e troca a arma da hotbar. O
    botão Back abre um menu com as outras janelas.
  - Assistência de mira, que pode ser desligada.
  - Nos menus e janelas, o analógico move o cursor e A clica. Assim todas as
    telas funcionam com o controle.
  - As dicas na tela e a ajuda de controles da pausa mostram os botões do
    controle quando ele está em uso.
- **Modo para daltônicos:** Protanopia, Deuteranopia ou Tritanopia, em
  Configurações → Jogo. Um filtro na tela inteira ajusta as cores para
  separar melhor vermelho e verde (ou azul e verde, na tritanopia). Cinzas e
  branco não mudam.
- **Sobreviventes nas zonas seguras:** cada uma das duas zonas tem cinco
  pessoas, cada uma no seu canto: comerciante (feira), médica ou médico
  (abrigo), intendente (depósito), agricultora ou agricultor (acampamento) e
  comandante (mastro da bandeira). Nomes e aparência vêm da semente do mundo.
  - **Troca:** escolha o que dar e o que levar. Cada item vale pontos
    conforme o valor, o desgaste e o frescor. Eles pagam 60% do que cobram.
    O estoque muda a cada 3 dias.
  - **Missões:** trazer itens, matar zumbis ou visitar um tipo de prédio
    (hospital, delegacia, celeiro...). A recompensa vem do estoque do papel.
    Depois de entregar, a pessoa leva 12 horas para ter outra missão.
  - Trocas e missões cumpridas aparecem no diário (Estatísticas) e ficam no
    save.
- **Andares e porões:** casas, prédios de apartamentos, escritórios,
  hospitais, escolas, delegacias e outros podem ter andares de cima e porão.
  - Uma escada leva de um andar ao outro ("Subir para o 1º andar", "Descer
    para o porão"). Cada andar tem cômodos, móveis e loot próprios, e os
    porões são de concreto, sem janelas.
  - No centro da cidade há prédios novos e altos: o edifício comercial e o
    edifício residencial, com 3 a 6 andares.
  - Vistos da rua, prédios com andares aparecem mais altos, com janelas em
    cada andar.
  - O andar atual aparece no canto da tela, e no mapa você fica sobre o
    prédio.
  - Saves da versão anterior abrem normalmente. Os prédios que você já viu
    continuam como eram, e os andares aparecem nos prédios das áreas ainda
    não visitadas.
- **Procurar comida em arbustos:** frutinhas silvestres, cogumelos, ervas,
  minhocas, pedras e galhos. Arbustos de mata e de praça usam a tabela da
  mata, e os outros usam a do campo. Cada arbusto pode ser revistado uma vez
  a cada 48 horas de jogo.
- **Regra de morte escolhida no Novo Jogo (todos os modos):** morte
  permanente (como antes), ou renascer mantendo tudo, renascer com os itens
  deixados onde morreu (marcados no mapa) ou renascer perdendo tudo.
- **Ponto de renascimento:** a última cama em que você dormiu (camas,
  beliche, cama de hospital, cama construída, catre ou saco de dormir; o
  sofá não conta). Sem cama, ou se ela for destruída, você volta ao ponto
  inicial. Funciona também em camas de andares de cima.
- Tela "Você morreu" com Renascer e Renascer e sair para o menu. A cama
  aparece no mapa; o lugar da morte aparece como uma caveira, que some
  assim que você passa por lá. Ao renascer: saúde cheia, sem
  ferimentos nem infecção, fome e sede em 20; habilidades mantidas.
- Teste `tests/integration/respawn_run.gd` (39 checagens).

### Corrigido

- **44 bugs da caça a bugs de 2026-12-10** (lista em
  `production/qa/bug-hunt-2026-12-10.md`), entre eles: fogueira e bancada
  impossíveis de construir, mochila duplicada ao vestir do chão, comer sem
  gastar o item, necessidades que não mudavam ao correr ou dormir, chuva
  eterna, bônus de XP multiplicado a cada carregamento, escadas que queimavam,
  tela de morte vazia e menu de pausa travado no controle.
- Novo teste de regressão `tests/integration/bugfix_run.gd` (49 checagens).
- Itens antes sem uso agora servem para algo (cigarros, kit de costura,
  troca de pilhas, fitas, mapa da cidade, marcador, corda, despertador e
  fazedor de barulho).
- Frutinhas silvestres, cogumelos (comestível e venenoso), ervas silvestres
  e minhocas não apareciam em lugar nenhum. As tabelas de coleta existiam
  nos dados, mas o jogo nunca as usava. O catálogo encontrou o problema, e
  agora esses itens vêm de "Procurar comida".
- Interagir com um móvel sem ação, como uma mesa, na frente de outro que
  tem ação, como uma bancada, não fazia nada. Agora o jogo pula o que não
  tem ação, tanto na dica da tela quanto ao interagir.

### Conhecido

- O `.exe` não foi rodado num Windows de verdade; o pacote do jogo foi
  testado no Linux, sem janela.
- O controle foi testado só com sinais simulados dentro do Godot.
- A regra de morte é escolhida ao criar a partida. Saves antigos continuam
  com morte permanente.
- Nos modos "itens ficam onde morreu" e "perder tudo", você renasce também
  sem roupa.
- Zumbis não sobem nem descem escadas, e barulho e fogo não passam de um
  andar para outro.
- Ninguém atira no jogador, então o ferimento de bala não acontece.

## [0.4.0] - 2026-12-08

Chão diferente em cada bairro, coleta na natureza com machado e picareta, e
uma base própria construída onde você quiser.

### Adicionado

- **Chão variado por área:** 53 pisos novos. Entre eles:
  - concreto liso e manchado, e calçada escovada com juntas a cada 2 a 4 placas;
  - bloquete cinza e vermelho, tijolo trançado e paralelepípedo de granito;
  - mosaico de pedra em ondas e em xadrez, lajotas claras e escuras, sextavado e terracota;
  - gramado aparado, barro vermelho e laje de pedra.

  Cada bairro tem a sua paleta para calçada, praça, quintal, acostamento e
  gramado: centro, área urbana, subúrbio, distrito industrial, hospital, base
  militar, zona segura, cidade pequena e campo. A paleta é sorteada por setor e
  por lote, então bairros vizinhos não ficam iguais. O concreto e a calçada
  não desenham mais uma junta escura em cada tile, e não aparecem riscos
  entre os tiles com zoom.
- **Coleta na natureza:**
  - **Árvores:** derrube com qualquer machado (machado, machado de bombeiro,
    machadinha ou machado de pedra). Rende de 1 a 4 toras, conforme a árvore,
    mais galhos, e deixa um toco que pode ser cortado em lenha.
  - **Pedras:** quebre uma pedra com picareta (3 a 5 pedras) ou cate com a mão
    (1 a 2). Os pedregulhos grandes, de 2×2, só saem com picareta e rendem
    várias vezes antes de acabar.
  - **Galhos:** quebre galhos de árvores e arbustos com a mão, uma vez por
    dia em cada um.
  - Cada trabalho leva tempo de jogo, e o relógio corre mais rápido enquanto
    ele dura. Também cansa, faz barulho, gasta a ferramenta e dá experiência.
    Ferramentas de pedra e a machadinha são mais lentas.
  - **Itens e receitas novos:** picareta de sucata, e picareta de pedra feita à
    mão com galho, pedras e barbante. O machado de bombeiro também serve de
    picareta. Com machado dá para lavrar uma tora em 2 tábuas.
  - **Onde achar:** pedregulhos e pedras nas matas e no campo, e pedreiras
    abandonadas no campo e na mata, com um caixote de ferramentas.
- **Base própria em qualquer lugar:**
  - **Peças novas:**
    - parede de toras (3 toras, machado) e parede de pedra (8 pedras, martelo);
    - janela (tábuas, pregos e lona) e porta reforçada (tábuas, chapas de metal e parafusos);
    - piso de pedra (3 pedras, em 3 variações);
    - telhado de tábuas e telhado de zinco.
  - Portas e janelas pegam o material da parede ao lado: uma porta numa
    parede de pedra fica com batente de pedra.
  - **Telhado:** cada peça cobre um quadrado. Ela precisa encostar numa
    parede, porta, janela ou cerca, ou num telhado seu que esteja a até 3
    quadrados de uma parede.
  - **Debaixo do seu telhado é dentro de casa:**
    - não molha, e a temperatura fica mais amena (entre o ar de fora e uns
      16 °C, ou 19 °C com luz);
    - à noite a ansiedade não sobe como lá fora, e cai quando não há zumbis
      por perto;
    - o telhado some quando você entra, e aparece "Você entrou: Sua base";
    - telhados vizinhos viram uma base só;
    - zumbis não nascem dentro dela, e alarmes e eventos de prédio não a escolhem.
  - **Desmontar:** as paredes, portas, janelas e telhados que você construiu
    saem pelo menu (E), com martelo ou pé de cabra, e devolvem metade do
    material.
- **Testes:** 37 testes automáticos novos (agora são 124) e 9 verificações
  novas no teste de fumaça (agora são 44).

### Alterado

- **Saves da 0.3.0 abrem na 0.4.0.** Isso foi testado: um save criado pela
  0.3.0 abriu na 0.4.0 com o mundo, a posição, as paredes e os baús
  construídos, os itens no chão e o inventário. Depois disso, um telhado novo
  foi posto ao lado da parede antiga, o jogo salvou e recarregou com ele. Os
  pisos novos e os pedregulhos só aparecem nas áreas ainda não visitadas.
- A janela de construção não mostra mais "Resistência: 0" para pisos e
  telhados.

### Corrigido

- **Trabalhos demorados agora passam o tempo de jogo certo.** Fabricar,
  construir, pescar, ler e coletar deveriam acelerar o relógio enquanto
  duram, mas a aceleração nunca era aplicada. Por isso, um trabalho de 50
  minutos avançava só 5 minutos no relógio.

### Conhecido

- Zumbis não quebram paredes, nem as suas; quebram só portas, janelas e
  cercas.
- A janela construída usa lona porque não há item de vidro.
- O mapa (M) não tem um marcador para a sua base.
- Um objeto encostado na parede pode ser usado do lado de fora, porque o
  alcance de interação não considera paredes.
- Paredes de tábuas e de toras pegam fogo; as de pedra, não.
- Paredes que você construiu antes da 0.4.0 continuam de pé, mas não podem
  ser desmontadas.

## [0.3.0] - 2026-12-08

Terrenos preenchidos, armas novas, bases militares e duas zonas seguras.

### Adicionado

- **Mapa aberto não para o jogo:** dá para andar com o mapa (M) aberto, e ele
  acompanha você. Arrastar desliga o acompanhamento; o botão direito religa.
- **Sem terreno vazio nas cidades:** as sobras de cada lote recebem uma loja
  ou casa extra quando cabe, ou um pátio: estacionamento, praça com árvores,
  obra com andaime e betoneira, feira de rua, acampamento de sobreviventes,
  barreira militar abandonada, ruínas ou ferro-velho. No centro, o maior
  quadrado vazio caiu de 26×26 tiles (mediana) para 9×9.
- **Pontos de interesse no campo e na mata:** acampamentos, carros batidos,
  cargas lançadas de avião, torres de caça, postos de bloqueio e ruínas.
- **Armas para achar e para fabricar:**
  - Novas: submetralhadora 9 mm e fuzil de assalto 5,56 (automáticos:
    segure o botão), besta silenciosa com virotes, espingarda de cano e taco
    com pregos.
  - Lojas de armas nas cidades (balcão com armas, prateleiras de munição,
    depósito nos fundos).
  - Esconderijos de armas escondidos em pátios e no campo.
  - Espingarda de cano, besta, virotes e taco com pregos podem ser
    fabricados.
- **Bases militares:** cerca de arame com torres de vigia nos cantos e portão
  com sacos de areia; dois alojamentos, posto de comando e arsenal com salas
  trancadas; pátio de formatura com bandeira, ninhos de sacos de areia e
  veículos militares (jipe e caminhão); barracas, depósito de caixotes e
  caixa-d'água. A maioria dos zumbis usa farda. Uma base fica sempre a uns
  500 m a nordeste da cidade inicial; as outras ficam espalhadas pelo mapa
  (cerca de 140 por mundo).
- **Duas zonas seguras,** uma em cada ponta do mapa (a cerca de 8 km da
  cidade), no fim da rodovia principal. Cada uma tem 128×128 tiles cercados
  por muro de concreto e um portão de metal de 6 tiles, além de:
  - dois abrigos e um depósito de suprimentos com os melhores itens do jogo:
    fuzis, munição, remédios, comida, equipamento, ferramentas e materiais;
  - veículos de tanque cheio, destrancados e com a chave na ignição, e
    bombas de combustível;
  - barracas com catres, hortas, poço, caixa-d'água, banheiros químicos,
    gerador, áreas de descanso, torres de vigia e postes acesos.
  Nenhum zumbi nasce lá dentro. Ao entrar, aparece uma mensagem.
- **Marcadores no mapa:** as zonas seguras sempre aparecem, com seta e
  distância quando estão fora da tela. As bases militares aparecem depois que
  você passa por elas (a base perto da cidade já vem marcada).
- **27 objetos novos** (torre de vigia, mastro, antena de rádio, barracas,
  catre, caixotes militares, gabiões, barreiras de concreto, banca de jornal,
  barraca de feira, andaime e outros), **2 veículos** e **6 tipos de
  prédio**: loja de armas, alojamento militar, posto de comando, arsenal,
  abrigo e depósito de suprimentos.
- **27 tabelas de loot novas** e 18 testes automáticos novos.

### Alterado

- **Saves da 0.2.0 abrem na 0.3.0.** O que já foi explorado fica como estava;
  as novidades aparecem nas áreas ainda não visitadas.

### Conhecido

- Num save da 0.2.0 em que você já passou pelo local da base perto da
  cidade, a base não existe, mas o mapa ainda marca o lugar.
- As zonas seguras não têm sobreviventes nem comércio. Zumbis que vêm de fora
  podem entrar se o portão ficar aberto.

## [0.2.0] - 2026-12-08

Mapa sem fim aparente e muitos prédios novos.

### Adicionado

- **Mapa de 16 384 × 16 384 tiles** (cerca de 16 km de lado, 268 km²). A
  cidade inicial continua no centro; em volta, o mundo é gerado por setores de
  64 × 64 tiles conforme você anda. Do centro até a borda são uns 35 minutos
  correndo sem parar.
- **Bairros variados:** centro, área urbana, subúrbio, distrito industrial,
  hospital, zona rural, fazendas, matas e lagos, ligados por ruas e estradas.
- **Litoral na borda do mundo:** mar, praia e mato, no lugar de uma parede
  invisível.
- **9 tipos de prédio novos:** hospital abandonado (grande, com sangue,
  corpos, portas abertas e almoxarifado trancado), padaria, loja de ferragens,
  loja de roupas, bar, igreja, corpo de bombeiros, prédio de escritórios e
  motel. São 21 tipos no total, incluindo supermercado, farmácia, clínica,
  delegacia, escola, posto e oficina.
- **Estruturas repetidas com loot diferente:** cada móvel recebe um id único
  no mundo e o loot é sorteado por esse id. Dois supermercados iguais nunca
  têm o mesmo conteúdo.
- **29 tabelas de loot novas** para os prédios novos.
- **Mensagem ao entrar num prédio** ("Você entrou: Padaria").
- **Mapa (tecla M):** arrastar move, roda dá zoom de 0,25× a 8×, clique
  direito centraliza em você, com escala de 100 m.

### Alterado

- **Saves da 0.1.0 não abrem na 0.2.0.** O formato do mundo mudou (versão 2).
- Os zumbis são criados por setor quando ele carrega, em maior número nas
  áreas urbanas e nos hospitais.
- Setores longe do jogador são descarregados e guardados comprimidos (cerca de
  8 KB cada). Ao voltar, tudo está como você deixou: itens no chão, portas,
  corpos, carros e zumbis.
- A navegação dos zumbis, a compressão e a remoção de setores são feitas aos
  poucos, ao longo de vários quadros, para evitar travadas.

### Corrigido

- Carros gerados podiam nascer um dentro do outro. Há um teste de regressão.
- Árvores podiam nascer na frente da porta de escolas, igrejas e bombeiros.
- A decadência do mundo (`EventDirector._decay`) passava os argumentos de
  `refresh_edge` na ordem errada.

### Conhecido

- Atravessar setores muito rápido de carro ainda causa travadas curtas. Medido
  num servidor sem placa de vídeo: quadro típico de 7 ms, pior quadro de cerca
  de 48 ms a 15 tiles/s.
- O save cresce conforme você explora (cerca de 8 KB por setor visitado).

## [0.1.0] - 2026-12-07

Primeira versão jogável.

### Adicionado

- **Cidade e exploração**
  - Santa Aurora, 192×192 tiles, com 28 prédios: casas, supermercado,
    farmácia, clínica, delegacia, escola, oficina, posto, restaurante,
    armazéns, apartamentos e celeiro.
  - Fazenda, mata, rio e lago.
  - Paredes e telhados ficam transparentes quando o jogador está atrás ou
    dentro do prédio.
- **Zumbis**
  - Cerca de 520 por partida.
  - Usam visão e audição, andam em hordas e migram.
  - Batem em portas, alguns rastejam, e a velocidade depende do modo.
- **Combate**: corpo a corpo e armas de fogo, munição, recarga, ruído,
  empurrão, esquiva e coquetel molotov.
- **Inventário**: arrastar e soltar, peso, contêineres, durabilidade, hotbar,
  roupas e mochila, e itens no chão. O loot muda conforme o tipo do prédio e
  fica mais escasso com o tempo.
- **Sobrevivência**
  - Fome, sede, cansaço, sono, tédio, estresse, temperatura e molhado.
  - A comida estraga.
  - Luz e água caem nas primeiras semanas.
- **Saúde**: dano por parte do corpo, seis tipos de ferimento, infecção e
  tratamentos.
- **Atividades**
  - Construção (16 peças), crafting (68 receitas), agricultura, pesca e
    cozinha.
  - Gerador, coleta de chuva e armadilhas.
- **Veículos**: combustível, bateria, pneus, chave, ligação direta, buzina,
  faróis e barulho.
- **Fogo**: espalha por madeira, é apagado por chuva e água, e deixa cinzas.
  Também aparece como evento aleatório.
- **Personagem**: 10 profissões e 48 traços. As habilidades sobem com a prática
  e com livros.
- **Ambiente e eventos**
  - Calendário com estações (hemisfério sul), clima, e ciclo dia/noite.
  - Eventos aleatórios: alarmes, tiros, gritos, helicóptero, incêndios e
    hordas.
- **Modos**: Sobrevivente, Apocalipse, Construtor e Sandbox. Morte permanente
  e recordes.
- **Memórias da Cidade**: 14 arcos, com 71 fragmentos e recompensas por arco
  completo.
- **Menus**: principal, novo jogo, criação de personagem, configurações
  (vídeo, áudio, controles, idioma), carregar, conquistas, créditos, pausa e
  tela de morte.
- **Plataforma**: 17 conquistas locais, saves locais com backup e idiomas PT-BR
  e EN.
- **Export**: preset Windows x86_64 com ícone e script de build.
- **Testes**: verificação de sintaxe, 51 testes unitários e 28 verificações de
  integração.

### Corrigido durante o desenvolvimento

- Carregar um save deixava o mapa vazio, porque o resultado de
  `WorldData.from_dict` era descartado.
- Fogueiras acesas não iluminavam.
- Fragmentos de memória marcados como "escritório" nunca apareciam. Agora
  mesas e arquivos contam como escritório. Há um teste de regressão.

### Conhecido

Veja [roadmap-limitations.md](roadmap-limitations.md). Os principais pontos:

- O `.exe` não foi executado no Windows.
- A Steam não está integrada.
