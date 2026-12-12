# Changelog: DEAD CITY – ÚLTIMO SOBREVIVENTE

Versão no formato `MAIOR.MENOR.CORREÇÃO`. A versão do jogo fica em
`project.godot` (`config/version`) e em `export_presets.cfg`.

## [0.9.1] - 2026-12-12

### Alterado
- **W/A/S/D andam reto pela tela** (padrão): W sobe, S desce, A vai para a
  esquerda e D para a direita, como uma seta, andando ou dirigindo. Quem
  tinha a 0.9.0 passa para esse modo automaticamente. "Seguir as ruas"
  continua como opção em Configurações → Controles.

### Adicionado
- **Modo História: conversar com os personagens.** Chegue perto de qualquer
  personagem com nome e aperte **E → Conversar**. As conversas mudam conforme
  o capítulo e o momento da história (133 conversas e 114 falas soltas, do
  prólogo ao capítulo 7). Conversar de novo traz outra fala.
- **Modo História: mais falas nas cenas** (103 novas): apresentações,
  despedidas e momentos que antes passavam sem diálogo.
- **Modo História: mapa mais cheio.** Os terrenos vazios viraram bairros,
  ruas e sítios; em volta dos prédios importantes há casas, lojas, pátios e
  árvores. Os sítios têm casa, celeiro, galpão, poço, pomar, horta e pasto
  com feno; a subestação tem fileiras de transformadores e postes; na frente
  do hospital há o acampamento de triagem dos primeiros dias.

### Corrigido
- **Modo História: as falas não apareciam.** A caixa de diálogo, as escolhas
  e os títulos de capítulo eram desenhados fora da tela (a camada da história
  tinha tamanho zero). Agora tudo aparece, com o nome de quem fala.
- **Modo História:** conversar durante uma pausa da cena não esperava mais a
  pausa acabar; a dica "(E) …" não aparece por cima das falas e das telas
  de fim; a escolha do capítulo 1 não é mais atribuída à Marta.
- **Modo História:** quatro falas e objetivos tratavam o jogador como
  homem ("o moço da moto", "sem ser visto"); agora servem para qualquer
  personagem.
- **Piloto na moto:** o personagem ficava em pé ao lado da moto. Agora ele
  senta no banco, com as pernas nas pedaleiras e as mãos no guidão, vira
  junto com a moto e é desenhado por cima dela nas 8 direções.

## [0.9.0] - 2026-12-12

### Adicionado
- **Modo História "Quatorze Dias"** (menu principal → Modo História). Um prólogo e sete
  capítulos num mapa próprio, o Vale do Turvo (12 × 12 setores, feito à mão,
  diferente do mundo aberto): o vazamento da Química Ribeirão Velho, a Febre
  Cinza, a quarentena de 14 dias e a cura.
  - Capítulos: Prólogo (Entrega nº 004417), 1 Febre Cinza, 2 Quatorze Dias,
    3 Água Turva, 4 Prédio 7, 5 A Voz da Aurora, 6 Não Abra o Galpão e
    7 A Última Entrega.
  - **Dois finais**, decididos pelas ações ao longo da história: "Bom dia,
    Santa Aurora" (a cura é espalhada pela cidade antes do prazo) e "Cinzas"
    (não há fórmula, ninguém para preparar a dose, nenhum jeito de espalhar,
    ou o prazo acaba).
  - Decisões que contam: guardar ou entregar o envelope (prólogo), ajudar a
    Célia ou ficar com a Marta (cap. 1), proteger o Tonho na ponte e a Marta
    na enfermaria (cap. 2), atender a Subestação e a Estação de Água a tempo
    (cap. 3), pegar a cópia do POP no subsolo (cap. 4), proteger a rádio
    durante a transmissão (cap. 5) e quantos tambores de TR-7 você carrega
    (cap. 6).
  - Objetivo e marcador na tela, falas com nome, escolhas, contagem
    regressiva, cartões de capítulo, tela de morte (volta ao último ponto de
    controle) e de fim de capítulo, os dois finais com epílogo e créditos.
  - Diário com as abas **Pistas** e **Plano da cura**.
  - O mapa (M) não mostra zonas seguras, bases nem bairros do mundo aberto
    durante a história.
  - O validador de dados confere os roteiros: textos, lugares, pessoas,
    veículos, itens, pistas, sons e saltos entre passos.
- **Bairros brasileiros, só em algumas regiões do mapa.** Cada mapa tem de 34
  a 46 bairros de 3×3 setores, sempre em áreas de cidade; menos de 1% do mapa
  muda, e o resto continua como era. O primeiro, o Morro da Aurora, fica logo
  ao sul da cidade inicial. O mapa (M) mostra cada bairro pelo nome, e o canto
  da tela diz onde você está. Cada bairro tem três faixas:
  - **Favela:** casas de tijolo baiano e reboco colorido coladas umas nas
    outras, becos estreitos, lajes com escada, varal e isopor, caixas d'água,
    postes com fiação, pichações em português e motos paradas nos becos.
  - **Metrô de superfície:** trilhos que atravessam o bairro, estação com
    plataforma, cobertura, bilheteria e placas, e um trem parado.
  - **Comércio, feira e carnaval,** em ordem sorteada: a rua de padarias e
    botecos, com toldo, placa, mesas de plástico e engradados; a feira livre,
    com barracas de lona listrada, frutas, verduras, pastel e caldo de cana; e
    a rua do bloco de carnaval, com grades, enfeites, barracas de fantasia,
    banheiros químicos, confete no chão e o trio elétrico.
- **Duas praias:** a Praia da Aurora, no litoral oeste, e a Praia do Farol, no
  leste. Têm mar, areia, guarda-sóis, posto de salva-vidas, quiosques,
  coqueiros, calçadão com desenho de ondas e carros estacionados na avenida.
- **Trio elétrico:** um caminhão de 12 m em cada rua de carnaval. "Ligar o
  som" toca a música do trio a partir do caminhão e atrai os zumbis de longe
  (60 tiles) até o som desligar sozinho. Precisa de bateria. Dá para dirigir,
  mas é lento.
- **Zumbis de carnaval:** a rua do bloco tem mais zumbis, e a maioria está
  fantasiada (passista, rei momo, pirata, palhaço, malandro, abadá). As 24
  peças de fantasia podem ser achadas nas barracas e vestidas.
- **Carros e motos brasileiros:** carro popular e perua, em 3 cores cada, e 4
  motos (vermelha, preta, azul e a de entrega, com baú). Aparecem só nas ruas
  dos bairros e da orla. A moto tem som de motor e de partida próprios; quem
  bate num zumbi em velocidade cai, e um zumbi pode agarrar o piloto parado.
- **Comida e objetos brasileiros:** 36 itens e 11 receitas.
  - Comida e bebida: pão francês, coxinha, pão de queijo, pastel, esfiha,
    feijoada, farofa, açaí, brigadeiro, paçoca, torresmo, mandioca, guaraná,
    caldo de cana, caipirinha, café coado e suco de maracujá, entre outros.
    O café tira o sono, e o suco de maracujá acalma.
  - Botijão de gás: posto no chão, explode com um tiro ou com fogo por perto,
    e um botijão estoura os vizinhos.
  - Rojão: aceso e arremessado, estoura longe e atrai os zumbis, sem ferir.
  - Apito e pandeiro fazem barulho; o pandeiro também melhora o humor.
  - Rede de dormir: pendurada, vira cama e ponto de renascimento.
  - Filtro de barro (limpa água), coco (aberto com faca ou outra lâmina, dá
    água e polpa) e estilingue (atira pedras sem fazer barulho).
  - Ficam nas barracas, padarias, botecos, quiosques e lajes. Alguns básicos
    também aparecem em cozinhas e mercados comuns.
- **Coqueiros:** derrubar um coqueiro com machado dá toras e de 1 a 3 cocos.
- **Orelhões que tocam:** passando perto, às vezes um orelhão toca, cada um no
  máximo uma vez por dia. O toque atrai zumbis. Dá para atender pelo menu (E)
  e ouvir um recado.
- **Música e sons:** 5 músicas originais (samba, forró, bossa, axé e uma de
  tensão para as perseguições) tocam nos bairros e nas praias, conforme o
  lugar e a hora. Há ondas na praia e sons do trio, da moto, do orelhão, do
  rojão, do apito e do pandeiro. Tudo é feito por código, sem gravações.
- **Rádio em português:** o rádio portátil pega uma transmissão por dia do
  surto, que cita o bairro e a praia mais próximos. Nos primeiros dias ainda
  toca a vinheta da rádio local.

### Mudado
- **As teclas de movimento seguem as ruas.** A cidade é vista em diagonal, e
  antes W subia a tela e D ia para a direita, o que cortava as ruas na
  diagonal. Agora D anda ao longo da rua (descendo para a direita da tela) e
  W sobe pela outra rua; duas teclas juntas andam reto pela tela (W+D para a
  direita, W+A para cima, S+A para a esquerda, S+D para baixo). Vale para
  andar e para dirigir na direção fácil. O modo antigo continua em
  Configurações → Controles → Movimento → "Pela tela". O analógico do
  controle não mudou.

### Corrigido
- Modo História, capítulo 6: o tambor (18 kg) caía no chão quando o personagem
  já carregava alguma coisa, e não dava para levá-lo à caminhonete. Itens da
  história agora vão sempre para o personagem; o peso extra só deixa mais lento.
- Modo História, capítulo 7: o trio elétrico não achava o caminho no mapa, e o
  final bom nunca acontecia.
- **Subir e descer escadas ficava em silêncio:** o jogo pedia um som de passo
  que não existe. Um teste novo confere se todo som citado no código existe.

### Limitações conhecidas
- **Saves antigos:** os setores que você já visitou continuam como eram. Se
  você já tinha passado pela área de um bairro, ele pode aparecer pela metade.
  Testado com saves da 0.8.0: carregam com os mesmos itens, roupas, posição e
  hora, os setores novos vêm brasileiros e os já visitados não mudam.
- **Caixas d'água:** ficam num suporte ao lado das casas, e não em cima da
  laje como no desenho de referência.
- **Orelhão:** o "já tocou hoje" não é salvo. Depois de carregar o jogo, um
  orelhão pode tocar de novo no mesmo dia.
- **Sons e músicas:** foram conferidos por medição (volume, picos e emendas
  dos loops), mas ninguém os ouviu ainda.

## [0.8.0] - 2026-12-11

Lojas de roupas abandonadas com as peças dos desenhos do jogador.

### Adicionado
- **Lojas de roupas com estoque novo.** Cada loja tem araras de roupas,
  sapateiras de tênis e botas e balcões de vidro com acessórios (móveis
  novos). Toda roupa, tênis ou acessório encontrado ali vem com o visual de
  uma das peças desenhadas (por exemplo "Moletom Sina World", "Tênis cano
  alto", "Corta-vento Niko") e com o nome dela, em cores sorteadas.
  Guarda-roupas e cômodas de casas e armários de escola também têm 60% de
  chance de guardar uma peça desenhada.
- **Acessórios como itens:** chapéu, bandana de cabeça, capuz, balaclava,
  óculos, máscara, brincos, cachecol, corrente, colete e cinto, cada um
  podendo vir em qualquer modelo desenhado do seu tipo (34 modelos ao
  todo). O cachecol, a máscara e o colete esquentam um pouco; o colete e o
  cachecol protegem um pouco contra arranhões.
- **Corpo com os ferimentos no canto inferior direito da tela.** Cada
  parte do corpo fica vermelha quando está ferida (mais forte quanto mais
  grave), pulsa e mostra uma gota enquanto sangra sem curativo, e fica
  esverdeada com pontinhos quando infecciona. Mostra onde está cada
  tratamento: atadura (limpa ou suja), faixa de pano, curativo adesivo,
  pontos e tala na fratura. Ao lado, uma linha por parte ferida (por exemplo
  "Braço esq.: Mordida · Atadura"). Passar o mouse sobre uma parte mostra o
  que ela tem; clicar abre a janela de Saúde nela. O lado direito do
  personagem fica à esquerda na tela ("D" e "E" embaixo).
- **Curativo adesivo:** item novo, achado em banheiros, farmácias,
  hospitais, mercados e armários de escola. Cobre arranhões, cacos de vidro e
  cortes pequenos; é pequeno demais para mordidas e cortes fundos.
- **Cor livre do calçado na criação do personagem:** em Roupas, o calçado
  tem "Cor" (18 cores) e "Cor da sola" (8 cores). Trocar de modelo mantém
  as cores escolhidas.
- **Sete espaços novos de equipamento:** olhos, rosto, orelhas, pescoço,
  colar, colete e cinto. A janela de inventário mostra os 16 espaços em
  duas fileiras.

### Alterado
- **Janelas como no PC.** Arraste o título para mover; arraste uma borda ou
  o canto de baixo à direita (três risquinhas) para aumentar ou diminuir.
  O jogo lembra onde cada janela ficou e o tamanho dela, mesmo depois de
  fechar o jogo. Clique duplo no título volta ao padrão. Listas e o mapa
  crescem e encolhem junto; uma janela não fica menor que o próprio conteúdo
  nem sai da tela.
- **Janelas sem sobra vazia.** Saúde, Inventário, Habilidades, Diário,
  Fabricação, Construir, Catálogo, a troca com sobreviventes e as
  Configurações terminam logo abaixo do conteúdo, em vez de deixar uma faixa
  vazia embaixo. Listas longas continuam com rolagem e um tamanho máximo.
  As Configurações mudam de altura conforme a aba aberta.
- **Mais lojas de roupas:** cerca de 70% a mais nos centros, bairros
  urbanos e comerciais e também nos subúrbios (numa área de 41 × 41
  setores ao redor do início: 306 → 520 lojas).
- Peças iguais com visuais diferentes não se empilham.
- **Só três calçados:** Tênis, Tênis cano alto e Botina. Os outros 17
  modelos (sapato social, chinelo, galocha, coturno, os tênis de marca…)
  foram tirados. As cores deles passaram para os três que ficaram.
  Coturno, galocha, bota de trilha e chinelo deixaram de aparecer no mapa
  (lojas, armários, bases e fazendas agora dão botina ou tênis).
- Saves antigos: quem vestia um calçado removido passa a vestir o que o
  substituiu (coturno → botina, chinelo → tênis…), com as mesmas cores.
  Um coturno, galocha, bota de trilha ou chinelo que já estava no
  inventário continua lá e funciona, mas não aparece mais no catálogo.

### Limitações conhecidas
- O ícone do item é o do tipo (todo cachecol usa o mesmo ícone), não o do
  modelo; o nome e o visual no corpo são os do modelo.
- A cidade inicial não ganhou loja de roupas, para não mudar a cidade dos
  saves existentes. A mais próxima fica a poucos setores dela.
- Contêineres já abertos num save antigo não mudam; lojas ainda não
  visitadas já vêm com o estoque novo.

## [0.7.0] - 2026-12-11

Criação de personagem com sexo, roupas e acessórios.

### Adicionado
- **Sexo masculino ou feminino** na criação. O corpo feminino tem a mesma
  altura e cabeça, ombros mais estreitos, quadril mais largo e busto. As
  armas ficam na mão certa nos dois corpos.
- **Criação em abas:**
  - **Corpo:** sexo, 8 tons de pele, 38 cabelos (degradês, crespos,
    cacheados, dreads, trança nagô, moicanos, coque, rabo de cavalo e
    outros), 18 barbas e bigodes, 12 cores de cabelo e de barba e a cor da
    roupa íntima.
  - **Roupas:** 50 peças com várias cores cada: camisetas (lisa, estampada,
    listrada, de time, polo, regata, cropped), manga longa, camisa social,
    xadrez, moletom, suéter, uniformes, camuflado; jaquetas (aberta,
    fechada, jeans, college, acolchoada, camuflada), colete acolchoado,
    casaco longo, sobretudo, jaleco, capa de chuva e casaco de bombeiro;
    calças (jeans, social, cargo, camuflada, moletom, uniforme, hospitalar,
    legging), bermuda, shorts; tênis, tênis cano alto, sapato, bota,
    botina, coturno, galocha, chinelo; três tipos de luva.
  - **Acessórios:** bonés, gorro, chapéus (bucket, aba larga, palha),
    capuz, bandana, balaclava, capacetes (tático, bombeiro, obra), óculos de
    grau, escuros, esportivos, táticos e de proteção, bandana no rosto,
    máscara contra poeira, respirador, protetor facial, cachecóis, shemagh,
    bandana tubular, corrente, plaquinhas militares, coletes (leve, tático,
    à prova de balas, de carga, refletivo), bandoleira, cinto tático,
    brincos, piercing, tatuagens no braço e no antebraço, emblema no ombro,
    braçadeira, munhequeira e pulseira.
  - **Estilos:** 10 combinações prontas (Urbano, Casual, Esportivo,
    Streetwear, Militar, Sobrevivente, Motoqueiro, Inverno, Operário,
    Proteção) e o uniforme de cada profissão, todos para os dois corpos.
- **As roupas escolhidas viram as roupas iniciais** do personagem e mantêm
  o visual escolhido. Peças com proteção forte (casaco de bombeiro,
  coturno) começam gastas, para a proteção continuar sendo algo a achar.
  Os acessórios são só visuais; um capacete ou colete achado aparece por
  cima deles e, ao tirar, o acessório volta.
- **Roupas achadas no mundo aparecem como são:** capacete parece capacete,
  colete parece colete, máscara de gás aparece no rosto.
- **Zumbis e sobreviventes** usam os dois corpos e as roupas novas
  (policiais com colete, operários com capacete e colete refletivo,
  bombeiros, soldados camuflados, médicos de jaleco).

### Alterado
- As folhas dos personagens guardam onde fica cada ponto em volta e ao
  longo de cada parte do corpo, e o shader pinta as roupas por cima com
  estampas (xadrez, camuflado, listras, faixas refletivas, frente aberta,
  listra lateral, sola, punho, bolso, estampa no peito).
- Cabelos, chapéus e acessórios têm várias cores por peça (aba, lente,
  metal) em vez de uma cor só. O cabelo acima da faixa de um chapéu some.
- Os nomes sorteados combinam com o sexo escolhido.
- Visuais salvos antes da 0.7 são convertidos ao carregar.

## [0.6.0] - 2026-12-11

Gráficos em alta resolução, menos pixelados.

### Alterado
- **Tudo é desenhado com o dobro de detalhe:** pisos, paredes, telhados,
  móveis, carros, personagens, armas e efeitos. Cada imagem tem 2 pontos de
  textura por pixel do jogo (eram 1) e o mundo é mostrado com filtro suave e
  mipmaps, em vez de pixels duros ampliados. A interface e os ícones dos
  itens continuam como estavam.
- **Personagens:** sombreamento contínuo (sem degraus de cor), contorno
  fino e rosto, roupas e cabelo mais nítidos. As cores das roupas são
  trocadas por um shader que agora mistura os pontos vizinhos depois de
  trocar a cor, então as bordas ficam lisas e sem franjas coloridas.
- **Efeitos** (sangue, rastros, fumaça, fogo, luzes, sombras, respingos)
  com bordas suaves e formas mais redondas.
- **Dentro de casa, as paredes da frente viram um rodapé baixo** com o topo
  claro, em vez de placas transparentes por cima dos cômodos. Vale para
  todas as paredes da frente do prédio na tela (antes só as mais próximas;
  uma parede mais afastada continuava inteira, tapando um cômodo).
- **Atrás de móveis altos, árvores, telhados e muros, só um círculo suave em
  volta do personagem fica transparente.** O resto do objeto continua
  normal. Antes o objeto inteiro virava um "fantasma" translúcido.
- Um móvel que só encosta nos pés do personagem não fica mais transparente:
  o círculo abre quando algo esconde pelo menos 20% do corpo.
- Os pisos ganharam uma margem que continua o desenho, para não aparecerem
  linhas entre os ladrilhos com o filtro suave.
- Os valores novos ficam em `assets/data/balance.json`, seção `render`
  (altura do rodapé, alcance do corte, tamanho do círculo).

### Desempenho
- Memória de textura medida no jogo: cerca de 129 MB. As folhas dos
  personagens foram empacotadas (cada quadro recortado no desenho, com 12%
  dos pontos de antes) e as 5 maiores imagens do cenário usam compressão
  BPTC. Sem isso, a alta resolução ocupava 587 MB.

### Limitações conhecidas
- Não testado num Windows de verdade nem em placas de vídeo antigas. A
  compressão BPTC precisa de uma placa compatível com OpenGL 4.2 ou
  DirectX 11. Numa placa sem ela, as imagens devem ser descompactadas ao
  carregar, usando mais memória (não testado).
- Com a câmera bem afastada, o corpo dos personagens pode cintilar um pouco:
  o shader de cores lê a imagem em tamanho cheio, sem mipmaps.
- Quando o objeto que esconde o personagem é o alvo da tecla E (com o
  brilho dourado), ele fica inteiro translúcido, como antes, em vez de abrir
  o círculo.
- A aparência foi avaliada por capturas de tela, não por uma pessoa jogando.

## [0.5.3] - 2026-12-11

Movimento mais fluido e personagens menos "robóticos".

### Alterado
- **O personagem acelera e freia aos poucos.** Antes ele ia de parado para a
  velocidade máxima num único quadro e parava seco. Agora chega à velocidade
  em cerca de 0,2 s e, ao soltar a tecla, desliza um pouco antes de parar.
- **O corpo vira em vez de girar na hora.** Ao mudar de direção, o personagem
  passa pelas direções do meio (meia-volta em 0,25 s). Mirando e atacando,
  ele continua virando para o mouse na hora, para não atrapalhar a mira.
- **Animações novas:**
  - parado, o personagem respira e muda o peso do corpo (antes era uma
    imagem só);
  - a caminhada tem 8 quadros (eram 6) e um passo inteiro; antes o passo
    era encolhido para caber no desenho, e as pernas pareciam arrastar
    andando para baixo na tela;
  - correr tem animação própria: corpo inclinado, cotovelos dobrados e os
    dois pés fora do chão entre os passos (antes era a caminhada acelerada);
  - andar agachado tem 6 quadros (eram 4); o zumbi arrastando a perna tem 8
    (eram 6).
- **Os pés acompanham o chão:** cada animação toca na velocidade em que o
  personagem realmente anda (machucado, carregando peso, começando a andar),
  sem os pés deslizarem. Trocar entre andar, correr e agachar continua o
  passo em vez de recomeçar.
- O som dos passos toca no quadro em que o pé encosta no chão (antes era um
  relógio separado da animação).
- A câmera olha um pouco à frente para onde você anda.
- **Zumbis:** cada um anda no seu próprio ritmo (antes uma multidão pisava
  junto, como num desfile), viram o corpo aos poucos, param e balançam
  quando não estão andando, e os zumbis corredores correm de verdade, em vez
  de arrastar a perna depressa.
- **Sobreviventes** das zonas seguras viram aos poucos para olhar você e não
  respiram todos juntos.
- Os valores do movimento ficam em `assets/data/balance.json` (seções
  `player`, `zombie` e `npc`).

### Corrigido
- Andando contra um carro parado (ou um sobrevivente), o personagem ficava
  preso com a animação de caminhada tocando no lugar. Agora os pés param.

### Limitações conhecidas
- A sensação do movimento foi testada por scripts e por imagens paradas, não
  por uma pessoa jogando. Os valores podem precisar de ajuste.
- Mirando ou recarregando enquanto anda, as pernas continuam paradas no
  desenho (o corpo é um desenho só, sem separar braços e pernas).
- Correr dá cerca de 5 passos por segundo, um ritmo rápido: o passo não pode
  ser mais longo sem aumentar o tamanho do desenho do personagem.

## [0.5.2] - 2026-12-10

Colisões e desenho corrigidos, e uma direção de carro nova, mais fácil.

### Corrigido
- Móveis grandes (cama, sofá, mesa) apareciam através das paredes da casa,
  vistos de fora. Agora o móvel é desenhado em faixas, e a parede da frente
  sempre cobre o que está atrás dela.
- Dava para vasculhar e usar coisas do outro lado de uma parede, por exemplo
  uma escrivaninha dentro da casa estando na rua. Agora paredes, janelas e
  portas fechadas bloqueiam o alcance. Portas e janelas continuam podendo ser
  usadas dos dois lados.
- Carros entravam uns nos outros (a frente de uma caminhonete dentro de uma
  van). Agora cada carro tem uma caixa de colisão virada para onde ele
  aponta, e os carros batem de verdade.
- O carro travava ao encostar numa parede ou cerca. Numa batida de raspão,
  ele agora desliza ao longo dela; de frente, para.
- Segurar uma tecla de direção cancelava a partida do motor. Agora liga.
- Zumbis podiam ficar dentro do carro que você dirige.

### Alterado
- **Direção nova, "Para onde você aponta (fácil)", agora o padrão:** aperte
  a direção da tela (W para cima, D para a direita, W+D na diagonal) ou
  aponte o analógico, e o carro vira para lá e acelera. Para o lado oposto,
  freia e depois dá ré. A direção antiga continua como **"Clássica"** em
  Configurações → Controles → Direção do carro.
- Curvas suaves: o volante gira aos poucos, a curva é mais fechada devagar e
  mais aberta rápido, e o carro não gira parado. Com o analógico pela metade,
  o carro anda pela metade da velocidade.
- O carro tem 32 desenhos de direção (eram 16) e gira sem pulos.
- A câmera olha um pouco à frente do carro.
- O objeto que a tecla E vai usar ganha um brilho dourado que pulsa de leve,
  para ficar claro qual é (por exemplo, a lixeira ao lado de um banco).
- Os valores da direção ficam em `assets/data/balance.json` (seção
  `vehicle`).

### Limitações conhecidas
- Postes, placas e outros objetos finos ainda bloqueiam a passagem um pouco
  antes de você encostar neles (a caixa de colisão é de 0,84 bloco).
- A sensação de dirigir foi testada por scripts, não por uma pessoa jogando.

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
