# Controles

Os valores padrão estão em `Settings.DEFAULT_BINDINGS`, em
`src/autoload/settings.gd`. Quase todos podem ser remapeados em
**Configurações → Controles**. Os remapeamentos ficam em
`user://settings.cfg`.

## Movimento e ação

| Ação | Tecla padrão | Observação |
|---|---|---|
| Andar | W A S D | Cada tecla anda ao longo das ruas; duas teclas juntas andam reto pela tela (veja abaixo) |
| Correr | Shift (segurar) | Gasta fôlego e faz barulho |
| Agachar / furtividade | Ctrl | Mais lento e silencioso; os zumbis veem e ouvem menos |
| Interagir | E | Age sobre o que está sob o cursor; abre um menu quando há mais de uma opção |
| Atacar | Botão esquerdo do mouse | Na direção do cursor. Armas brancas atacam enquanto o botão fica pressionado; armas de fogo dão um tiro por clique, menos a submetralhadora e o fuzil de assalto, que disparam em sequência enquanto o botão fica pressionado |
| Mirar | Botão direito do mouse (segurar) | Mostra o cone de mira das armas de fogo |
| Empurrar | Espaço | Empurra zumbis e dá tempo para fugir |
| Esquivar | Q | |
| Recarregar | R | Também gira a peça no modo de construção |
| Lanterna | F | Precisa de lanterna com pilha |
| Zoom | Roda do mouse, ou `=` e `-` | |
| Hotbar | 1 a 9 | Usa ou empunha o item do slot |

**Teclas de movimento.** O padrão é "Seguindo as ruas", porque a cidade é
vista em diagonal:
- D anda ao longo da rua, descendo para a direita da tela; A volta por ela.
- W sobe pela outra rua, para a direita da tela; S desce por ela.
- Duas teclas juntas andam reto pela tela: W+D para a direita, W+A para
  cima, S+A para a esquerda e S+D para baixo.

Para W subir a tela e D ir para a direita, escolha **Configurações →
Controles → Movimento → Pela tela**. O analógico do controle sempre aponta
pela tela.

## Janelas

| Janela | Tecla padrão |
|---|---|
| Inventário | I ou Tab |
| Saúde | H |
| Mapa | M |
| Construção | C |
| Crafting | B |
| Habilidades | K |
| Diário (Memórias e estatísticas) | J |
| Catálogo de itens | L |
| Pausa / fechar janela | Esc |

## Atalhos fixos

| Ação | Tecla |
|---|---|
| Salvamento rápido | F5 |
| Captura de tela | F12 |

## Inventário

- **Arrastar e soltar** move itens entre o inventário, a mochila, os slots de
  equipamento, os contêineres e o chão.
- **Ctrl ou Shift ao soltar** move uma unidade só de uma pilha.
- **Botão direito em um item** abre as ações: comer, beber, usar, ler,
  vestir, equipar, separar, largar, ver no catálogo e outras.

## Catálogo (L)

- Digite na busca para filtrar por nome; Enter abre o primeiro resultado.
  Enquanto você digita, o personagem não anda.
- Clique num ingrediente, numa ferramenta ou num uso para abrir a página
  dele. "Voltar" refaz o caminho.
- "Fixar na tela" mostra a receita abaixo do relógio, com o que falta.
  Clique no painel para abrir o catálogo; o botão direito solta o objetivo.

## Escadas, andares e porões

- Prédios com andares parecem mais altos vistos da rua. Dentro deles há uma
  escada. Chegue perto dela e aperte **E** (A no controle): "Subir para o
  1º andar", "Descer para o térreo", "Descer para o porão".
- O andar em que você está aparece abaixo do clima, no canto da tela. No
  mapa (M), você aparece sobre o prédio.
- Prédios que podem ter andares: casas, prédios de apartamentos, escritórios,
  hospitais, clínicas, escolas, bombeiros e delegacias. No centro da cidade
  há edifícios comerciais e residenciais de 3 a 6 andares.
- Podem ter porão: casas, apartamentos, escritórios, hospitais, delegacias,
  igrejas, bares, restaurantes, supermercados e lojas de ferragens. Porões
  não têm janelas.

## Sobreviventes (zonas seguras)

- Chegue perto de um sobrevivente e aperte **E** (A no controle) para
  conversar. A janela fecha sozinha se você se afastar.
- **Troca:** clique esquerdo num item adiciona uma unidade; clique direito
  adiciona a pilha toda. Clique num item escolhido, embaixo, para devolver.
  "Trocar" só fica ativo quando a troca é justa. Não há troco: se você der
  mais pontos do que precisa, o resto fica com o sobrevivente.
- **Missão:** "Aceitar" começa a contar. "Entregar" fica ativo quando a
  missão está cumprida. "Desistir" cancela sem perder nada.

## Mapa (M)

| Ação | Botão |
|---|---|
| Zoom | Roda do mouse |
| Mover o mapa | Arrastar com o botão esquerdo |
| Centralizar em você | Botão direito ou clique duplo |

O mapa acompanha você enquanto anda com ele aberto. Ao arrastar, ele para de
acompanhar; o botão direito volta a centralizar e a acompanhar. As duas zonas
seguras sempre aparecem (com seta e distância quando estão fora da tela), e
as bases militares aparecem depois que você passa por elas. A base perto da
cidade inicial já vem marcada.

## Modo de construção

| Ação | Botão |
|---|---|
| Posicionar | Botão esquerdo |
| Cancelar | Botão direito |
| Girar | R |

## Coleta na natureza

Pare perto de uma árvore, pedra, pedregulho, toco ou arbusto e aperte **E**.
O menu mostra o que dá para fazer com o que você carrega:

| Alvo | Opção | Precisa de |
|---|---|---|
| Árvore | Derrubar (toras e galhos) | Um machado: machado, machado de bombeiro, machadinha ou machado de pedra |
| Árvore ou arbusto | Quebrar galhos | Nada (uma vez por dia em cada um) |
| Toco | Cortar em lenha | Um machado |
| Pedra | Quebrar com a picareta, ou catar pedras | Picareta para quebrar; nada para catar |
| Pedregulho | Quebrar com a picareta | Picareta: picareta, picareta de pedra ou machado de bombeiro |

O trabalho corre sozinho e acelera o relógio enquanto dura. Para interromper,
ande.

## Base própria

- Escolha uma peça na janela de **Construção (C)**, clique em
  **Posicionar** e clique no lugar. Paredes, portas e janelas ficam no lado
  do quadrado mais perto do cursor.
- Um **telhado** cobre um quadrado. Ele precisa encostar numa parede, porta,
  janela ou cerca, ou num telhado seu a até 3 quadrados de uma parede. Se não
  der, a mensagem diz isso.
- **Desmontar:** com martelo ou pé de cabra, aperte **E** numa parede,
  porta, janela ou telhado que você construiu e escolha **Desmontar**. Metade
  do material volta para o chão.

## Dentro de um veículo

| Ação | Tecla |
|---|---|
| Ligar o motor | R ou qualquer tecla de direção (com chave, ou ligação direta) |
| Dirigir | W A S D (veja abaixo) |
| Frear forte | Shift |
| Buzina | Espaço |
| Faróis | F |
| Sair do veículo | E |

- **Direção "Para onde você aponta (fácil)", o padrão:** aperte a direção
  para onde quer ir, com as mesmas teclas de andar (no padrão, D segue a rua
  e W+D vai para a direita da tela), ou aponte o analógico esquerdo. O carro vira para lá e acelera. Apertar para o
  lado oposto freia e, parado, dá ré. Quanto mais o analógico é empurrado,
  mais rápido o carro vai.
- **Direção "Clássica":** W acelera, S freia e dá ré, A e D viram o volante,
  como nas versões até a 0.5.1. Escolha em **Configurações → Controles →
  Direção do carro**.
- A câmera olha um pouco à frente do carro, para você ver o que vem.
- Encostar numa parede, num carro ou numa cerca não para o carro na hora: se
  a batida é de raspão, ele desliza ao longo dela. Batidas fortes amassam o
  carro e machucam o motorista.
- No controle: A entra e sai, o analógico esquerdo dirige, LB / L1 freia
  forte.

## Controle (Xbox / PlayStation)

O controle funciona ao ser conectado, sem configurar nada. O jogo troca
sozinho entre teclado e controle: qualquer botão ou analógico liga o modo
controle, e uma tecla ou um movimento do mouse volta para o teclado. As
dicas na tela (por exemplo "[A / Xis] Vasculhar") mostram o botão do
aparelho em uso. Os botões estão em `Settings.PAD_BINDINGS`, em
`src/autoload/settings.gd`, e aparecem em **Configurações → Controles** e
em **Pausa → Controles**.

| Ação | Botão |
|---|---|
| Andar | Analógico esquerdo |
| Direção da mira | Analógico direito |
| Mirar | LT / L2 (segurar) |
| Atacar | RT / R2 |
| Correr | LB / L1 (segurar) |
| Esquivar | RB / R1 |
| Interagir | A / Xis |
| Empurrar | B / Bola |
| Recarregar (gira a peça na construção) | X / Quadrado |
| Inventário | Y / Triângulo |
| Lanterna | Direcional para cima |
| Mapa | Direcional para baixo |
| Arma anterior / próxima da hotbar | Direcional para a esquerda / direita |
| Agachar (liga e desliga) | L3 (apertar o analógico esquerdo) |
| Trocar o zoom | R3 (apertar o analógico direito) |
| Menu de janelas (saúde, construção, fabricação, habilidades, diário, catálogo, salvamento rápido) | Back / Share |
| Pausa | Start / Options |

- **Mira:** o analógico direito aponta para onde você quer, de 2 a 7 blocos
  de distância, conforme o quanto ele é empurrado. Solto, a mira fica à
  frente do personagem.
- **Assistência de mira:** com o analógico direito solto, mirar ou atacar
  vira para o zumbi mais perto que estiver à frente (até 8 blocos, num cone
  de 35°). Pode ser desligada em Configurações → Controles.
- **Interagir:** age sobre o que está a um bloco à frente, ou na direção do
  analógico direito.
- **Hotbar:** o direcional para os lados só passa por armas brancas e de
  fogo. Comida e remédios nunca são usados por engano.
- **Menus e janelas:** com uma janela, um menu ou a pausa abertos, o
  analógico esquerdo move o cursor do mouse e o personagem fica parado. A
  clica, X faz o clique direito (opções de um item), B volta (como Esc) e o
  analógico direito rola a lista. Assim todas as telas funcionam com o
  controle. A velocidade do cursor fica em Configurações → Controles.
- **Construção:** a peça fica à frente do personagem ou onde o analógico
  direito aponta. RT confirma, LT cancela e X gira a peça.

## Acessibilidade

- **Modo para daltônicos** (Configurações → Jogo → Acessibilidade):
  Protanopia, Deuteranopia ou Tritanopia. É um filtro sobre a tela inteira,
  em menus, jogo e interface:
  - Na protanopia e na deuteranopia, a diferença entre vermelho e verde passa
    para o azul. Os verdes puxam para o azul-esverdeado e os vermelhos ficam
    quentes.
  - Na tritanopia, a diferença entre azul e verde passa para o verde.
  - Cinzas e branco não mudam.

  As contas e os testes estão em `src/systems/color_vision.gd`, e o shader em
  `src/shaders/canvas_fx_colorblind.gdshader`.

## Limitações

- O controle foi testado com eventos de controle simulados dentro do Godot,
  mas não com um controle de verdade. Veja
  [roadmap-limitations.md](roadmap-limitations.md).
- Os botões do controle ainda não podem ser trocados.
